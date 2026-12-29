<?php
declare(strict_types=1);

namespace App\Core;

/**
 * HTML 白名单过滤：用于公告、更新日志、使用说明等富文本。
 */
final class Sanitizer
{
    /** 允许的标签 => 允许的标签专属属性 */
    private const ALLOWED = [
        'p' => [], 'br' => [], 'hr' => [], 'div' => ['align'], 'span' => [], 'center' => [],
        'strong' => [], 'b' => [], 'em' => [], 'i' => [], 'u' => [], 's' => [], 'del' => [], 'sub' => [], 'sup' => [],
        'h1' => [], 'h2' => [], 'h3' => [], 'h4' => [], 'h5' => [], 'h6' => [],
        'ul' => [], 'ol' => ['start'], 'li' => [], 'blockquote' => [],
        'a' => ['href', 'target', 'rel'], 'img' => ['src', 'alt', 'width', 'height'],
        'pre' => [], 'code' => [], 'font' => ['color', 'size'],
        'table' => [], 'thead' => [], 'tbody' => [], 'tr' => [], 'th' => ['colspan', 'rowspan', 'align'], 'td' => ['colspan', 'rowspan', 'align'],
    ];

    /** 连同内容一起丢弃的标签 */
    private const DROP = [
        'script', 'style', 'iframe', 'frame', 'frameset', 'object', 'embed', 'applet', 'form', 'input', 'button',
        'textarea', 'select', 'option', 'svg', 'math', 'meta', 'link', 'base', 'noscript', 'template', 'audio', 'video', 'source',
    ];

    private const GLOBAL_ATTRS = ['style', 'title', 'class'];

    private const STYLE_PROPS = ['color', 'background-color', 'text-align', 'font-weight', 'font-size', 'border-radius', 'padding', 'margin', 'line-height'];

    public static function html(?string $html): string
    {
        $html = trim((string) $html);
        if ($html === '') {
            return '';
        }
        $doc = new \DOMDocument('1.0', 'UTF-8');
        $previous = libxml_use_internal_errors(true);
        $doc->loadHTML(
            '<?xml encoding="UTF-8"><div id="__xy_root__">' . $html . '</div>',
            LIBXML_HTML_NOIMPLIED | LIBXML_HTML_NODEFDTD
        );
        libxml_clear_errors();
        libxml_use_internal_errors($previous);

        $root = $doc->getElementById('__xy_root__') ?? $doc->documentElement;
        if (!$root) {
            return '';
        }
        self::cleanChildren($root);

        $out = '';
        foreach ($root->childNodes as $child) {
            $out .= $doc->saveHTML($child);
        }
        return trim($out);
    }

    private static function cleanChildren(\DOMNode $node): void
    {
        $child = $node->firstChild;
        while ($child !== null) {
            $next = $child->nextSibling;
            if ($child instanceof \DOMElement) {
                $tag = strtolower($child->tagName);
                if (in_array($tag, self::DROP, true)) {
                    $node->removeChild($child);
                } elseif (!isset(self::ALLOWED[$tag])) {
                    // 未知标签：保留子节点，去掉标签本身
                    self::cleanChildren($child);
                    while ($child->firstChild !== null) {
                        $node->insertBefore($child->firstChild, $child);
                    }
                    $node->removeChild($child);
                } else {
                    self::cleanAttributes($child, $tag);
                    self::cleanChildren($child);
                }
            } elseif ($child instanceof \DOMComment || $child instanceof \DOMProcessingInstruction) {
                $node->removeChild($child);
            }
            $child = $next;
        }
    }

    private static function cleanAttributes(\DOMElement $el, string $tag): void
    {
        $allowed = array_merge(self::GLOBAL_ATTRS, self::ALLOWED[$tag] ?? []);
        $names = [];
        foreach ($el->attributes as $attr) {
            $names[] = $attr->name;
        }
        foreach ($names as $name) {
            $lower = strtolower($name);
            if (!in_array($lower, $allowed, true)) {
                $el->removeAttribute($name);
                continue;
            }
            $value = $el->getAttribute($name);
            if ($lower === 'href') {
                if (!self::safeUrl($value, ['http', 'https', 'mailto', 'tel'], true)) {
                    $el->removeAttribute($name);
                }
            } elseif ($lower === 'src') {
                if (!self::safeUrl($value, ['http', 'https'], true)) {
                    $el->removeAttribute($name);
                }
            } elseif ($lower === 'style') {
                $clean = self::cleanStyle($value);
                if ($clean === '') {
                    $el->removeAttribute($name);
                } else {
                    $el->setAttribute($name, $clean);
                }
            } elseif ($lower === 'target') {
                if (!in_array($value, ['_blank', '_self'], true)) {
                    $el->removeAttribute($name);
                }
            }
        }
        if ($tag === 'a' && $el->getAttribute('target') === '_blank') {
            $el->setAttribute('rel', 'noopener noreferrer');
        }
        if ($tag === 'img') {
            $el->setAttribute('loading', 'lazy');
        }
    }

    /** @param string[] $schemes */
    private static function safeUrl(string $url, array $schemes, bool $allowRelative = false): bool
    {
        $url = trim(html_entity_decode($url, ENT_QUOTES | ENT_HTML5, 'UTF-8'));
        if ($url === '') {
            return false;
        }
        // 去掉控制字符，防止 java\tscript: 之类绕过
        $url = preg_replace('/[\x00-\x20\x7f]+/', '', $url) ?? '';
        if ($allowRelative && (str_starts_with($url, '/') || str_starts_with($url, '#'))) {
            return !str_starts_with($url, '//');
        }
        $parts = parse_url($url);
        if ($parts === false || empty($parts['scheme'])) {
            return false;
        }
        return in_array(strtolower((string) $parts['scheme']), $schemes, true);
    }

    private static function cleanStyle(string $style): string
    {
        $kept = [];
        foreach (explode(';', $style) as $declaration) {
            $pos = strpos($declaration, ':');
            if ($pos === false) {
                continue;
            }
            $prop = strtolower(trim(substr($declaration, 0, $pos)));
            $value = trim(substr($declaration, $pos + 1));
            if (!in_array($prop, self::STYLE_PROPS, true)) {
                continue;
            }
            if ($value === '' || strlen($value) > 80) {
                continue;
            }
            if (!preg_match('/^[#(),.%\-\w\s]+$/', $value) || stripos($value, 'url') !== false || stripos($value, 'expression') !== false) {
                continue;
            }
            $kept[] = $prop . ': ' . $value;
        }
        return implode('; ', $kept);
    }
}
