<?php
declare(strict_types=1);

namespace App\Core;

/**
 * 轻量 Markdown 转 HTML（仅覆盖更新日志/使用说明常用语法），输出会再经过 Sanitizer 白名单过滤。
 */
final class Markdown
{
    public static function toHtml(string $markdown): string
    {
        $text = str_replace(["\r\n", "\r"], "\n", trim($markdown));
        if ($text === '') {
            return '';
        }
        $lines = explode("\n", $text);
        $html = '';
        $paragraph = [];
        $listType = null;
        $inCode = false;
        $codeBuffer = [];

        $flushParagraph = static function () use (&$paragraph, &$html): void {
            if ($paragraph !== []) {
                $html .= '<p>' . implode('<br>', array_map([self::class, 'inline'], $paragraph)) . '</p>';
                $paragraph = [];
            }
        };
        $closeList = static function () use (&$listType, &$html): void {
            if ($listType !== null) {
                $html .= '</' . $listType . '>';
                $listType = null;
            }
        };

        foreach ($lines as $line) {
            if (preg_match('/^```/', $line)) {
                if (!$inCode) {
                    $flushParagraph();
                    $closeList();
                    $inCode = true;
                    $codeBuffer = [];
                } else {
                    $html .= '<pre><code>' . htmlspecialchars(implode("\n", $codeBuffer), ENT_QUOTES, 'UTF-8') . '</code></pre>';
                    $inCode = false;
                }
                continue;
            }
            if ($inCode) {
                $codeBuffer[] = $line;
                continue;
            }
            $trim = trim($line);
            if ($trim === '') {
                $flushParagraph();
                $closeList();
                continue;
            }
            if (preg_match('/^(#{1,6})\s+(.+)$/', $trim, $m)) {
                $flushParagraph();
                $closeList();
                $level = strlen($m[1]);
                $html .= "<h{$level}>" . self::inline($m[2]) . "</h{$level}>";
                continue;
            }
            if (preg_match('/^(-{3,}|\*{3,})$/', $trim)) {
                $flushParagraph();
                $closeList();
                $html .= '<hr>';
                continue;
            }
            if (preg_match('/^>\s?(.*)$/', $trim, $m)) {
                $flushParagraph();
                $closeList();
                $html .= '<blockquote>' . self::inline($m[1]) . '</blockquote>';
                continue;
            }
            if (preg_match('/^[-*+]\s+(.+)$/', $trim, $m)) {
                $flushParagraph();
                if ($listType !== 'ul') {
                    $closeList();
                    $html .= '<ul>';
                    $listType = 'ul';
                }
                $html .= '<li>' . self::inline($m[1]) . '</li>';
                continue;
            }
            if (preg_match('/^\d+[.)]\s+(.+)$/', $trim, $m)) {
                $flushParagraph();
                if ($listType !== 'ol') {
                    $closeList();
                    $html .= '<ol>';
                    $listType = 'ol';
                }
                $html .= '<li>' . self::inline($m[1]) . '</li>';
                continue;
            }
            $closeList();
            $paragraph[] = $trim;
        }
        if ($inCode) {
            $html .= '<pre><code>' . htmlspecialchars(implode("\n", $codeBuffer), ENT_QUOTES, 'UTF-8') . '</code></pre>';
        }
        $flushParagraph();
        $closeList();
        return $html;
    }

    public static function inline(string $text): string
    {
        $escaped = htmlspecialchars($text, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
        $escaped = preg_replace('/`([^`]+)`/', '<code>$1</code>', $escaped) ?? $escaped;
        $escaped = preg_replace('/\*\*([^*]+)\*\*/', '<strong>$1</strong>', $escaped) ?? $escaped;
        $escaped = preg_replace('/(?<!\*)\*([^*]+)\*(?!\*)/', '<em>$1</em>', $escaped) ?? $escaped;
        $escaped = preg_replace_callback('/!\[([^\]]*)\]\(([^)\s]+)\)/', static function (array $m): string {
            $url = html_entity_decode($m[2], ENT_QUOTES, 'UTF-8');
            return valid_url($url) ? '<img src="' . e($url) . '" alt="' . $m[1] . '">' : $m[0];
        }, $escaped) ?? $escaped;
        $escaped = preg_replace_callback('/\[([^\]]+)\]\(([^)\s]+)\)/', static function (array $m): string {
            $url = html_entity_decode($m[2], ENT_QUOTES, 'UTF-8');
            return valid_url($url) ? '<a href="' . e($url) . '" target="_blank" rel="noopener">' . $m[1] . '</a>' : $m[1];
        }, $escaped) ?? $escaped;
        return $escaped;
    }
}
