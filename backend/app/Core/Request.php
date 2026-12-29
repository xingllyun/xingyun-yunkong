<?php
declare(strict_types=1);

namespace App\Core;

final class Request
{
    private static ?array $bodyCache = null;

    public static function method(): string
    {
        return strtoupper($_SERVER['REQUEST_METHOD'] ?? 'GET');
    }

    public static function path(): string
    {
        $path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
        return '/' . trim($path, '/');
    }

    /** @return array<string,mixed> */
    public static function body(): array
    {
        if (self::$bodyCache !== null) {
            return self::$bodyCache;
        }
        $contentType = strtolower((string) ($_SERVER['CONTENT_TYPE'] ?? ''));
        if (str_contains($contentType, 'application/json')) {
            $raw = file_get_contents('php://input');
            $decoded = json_decode((string) $raw, true);
            self::$bodyCache = is_array($decoded) ? $decoded : [];
            return self::$bodyCache;
        }
        if (str_contains($contentType, 'multipart/form-data') || str_contains($contentType, 'application/x-www-form-urlencoded')) {
            self::$bodyCache = $_POST;
            return self::$bodyCache;
        }
        $raw = file_get_contents('php://input');
        $decoded = json_decode((string) $raw, true);
        self::$bodyCache = is_array($decoded) ? $decoded : $_POST;
        return self::$bodyCache;
    }

    public static function input(string $key, mixed $default = null): mixed
    {
        $body = self::body();
        if (array_key_exists($key, $body)) {
            return $body[$key];
        }
        if (array_key_exists($key, $_POST)) {
            return $_POST[$key];
        }
        if (array_key_exists($key, $_GET)) {
            return $_GET[$key];
        }
        return $default;
    }

    public static function query(string $key, mixed $default = null): mixed
    {
        return $_GET[$key] ?? $default;
    }

    public static function str(string $key, string $default = '', int $maxLength = 0): string
    {
        $value = self::input($key, $default);
        if (is_array($value)) {
            return $default;
        }
        $value = trim((string) $value);
        if ($maxLength > 0 && mb_strlen($value) > $maxLength) {
            $value = mb_substr($value, 0, $maxLength);
        }
        return $value;
    }

    public static function int(string $key, int $default = 0): int
    {
        $value = self::input($key, $default);
        return is_numeric($value) ? (int) $value : $default;
    }

    public static function bool(string $key, bool $default = false): bool
    {
        $value = self::input($key, $default);
        if (is_bool($value)) {
            return $value;
        }
        if (is_numeric($value)) {
            return ((int) $value) !== 0;
        }
        return in_array(strtolower((string) $value), ['1', 'true', 'on', 'yes'], true);
    }

    public static function header(string $name): ?string
    {
        $serverKey = 'HTTP_' . strtoupper(str_replace('-', '_', $name));
        if (isset($_SERVER[$serverKey])) {
            return (string) $_SERVER[$serverKey];
        }
        if ($name === 'Authorization' && isset($_SERVER['REDIRECT_HTTP_AUTHORIZATION'])) {
            return (string) $_SERVER['REDIRECT_HTTP_AUTHORIZATION'];
        }
        if (function_exists('apache_request_headers')) {
            $headers = apache_request_headers();
            foreach ($headers as $k => $v) {
                if (strcasecmp($k, $name) === 0) {
                    return (string) $v;
                }
            }
        }
        return null;
    }

    public static function bearerToken(): ?string
    {
        $auth = self::header('Authorization');
        if ($auth !== null && preg_match('/^Bearer\s+([A-Za-z0-9._\-]+)$/i', trim($auth), $m)) {
            return $m[1];
        }
        return null;
    }

    /**
     * 规范化单字段多文件上传
     *
     * @return array<int,array{name:string,type:string,tmp_name:string,error:int,size:int}>
     */
    public static function files(string $field): array
    {
        if (!isset($_FILES[$field])) {
            return [];
        }
        $file = $_FILES[$field];
        if (!is_array($file['name'])) {
            return [$file];
        }
        $list = [];
        $count = count($file['name']);
        for ($i = 0; $i < $count; $i++) {
            $list[] = [
                'name' => (string) $file['name'][$i],
                'type' => (string) $file['type'][$i],
                'tmp_name' => (string) $file['tmp_name'][$i],
                'error' => (int) $file['error'][$i],
                'size' => (int) $file['size'][$i],
            ];
        }
        return $list;
    }
}
