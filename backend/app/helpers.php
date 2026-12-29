<?php
declare(strict_types=1);

use App\Core\Env;
use App\Core\Settings;

function env(string $key, mixed $default = null): mixed
{
    return Env::get($key, $default);
}

function setting(string $key, mixed $default = ''): mixed
{
    return Settings::get($key, $default);
}

function e(mixed $value): string
{
    return htmlspecialchars((string) $value, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}

function now(): string
{
    return date('Y-m-d H:i:s');
}

function storage_path(string $relative = ''): string
{
    $base = BASE_PATH . '/storage';
    return $relative === '' ? $base : $base . '/' . ltrim($relative, '/');
}

function api_base(): string
{
    $url = (string) setting('api_url', '');
    if ($url === '') {
        $url = rtrim((string) env('APP_URL', 'http://localhost'), '/') . '/api';
    }
    return rtrim($url, '/');
}

function admin_base(): string
{
    $url = (string) setting('site_url', '');
    if ($url === '') {
        $url = rtrim((string) env('APP_URL', 'http://localhost'), '/');
    }
    return rtrim($url, '/') . '/ioccoi';
}

function client_ip(): string
{
    return (string) ($_SERVER['REMOTE_ADDR'] ?? '0.0.0.0');
}

function is_https(): bool
{
    if (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off') {
        return true;
    }
    return (($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '') === 'https');
}

function random_hex(int $bytes = 16): string
{
    return bin2hex(random_bytes($bytes));
}

function uuid_v4(): string
{
    $data = random_bytes(16);
    $data[6] = chr((ord($data[6]) & 0x0f) | 0x40);
    $data[8] = chr((ord($data[8]) & 0x3f) | 0x80);
    return vsprintf('%s%s-%s-%s-%s-%s%s%s', str_split(bin2hex($data), 4));
}

function hash_password(string $password): string
{
    if (defined('PASSWORD_ARGON2ID')) {
        return password_hash($password, PASSWORD_ARGON2ID);
    }
    return password_hash($password, PASSWORD_BCRYPT);
}

function verify_password(string $password, string $hash): bool
{
    return password_verify($password, $hash);
}

function valid_email(string $email): bool
{
    return filter_var($email, FILTER_VALIDATE_EMAIL) !== false && strlen($email) <= 190;
}

/**
 * 密码强度：至少 8 位，包含字母和数字
 */
function password_problem(string $password): ?string
{
    if (strlen($password) < 8) {
        return '密码至少需要 8 位';
    }
    if (strlen($password) > 72) {
        return '密码不能超过 72 位';
    }
    if (!preg_match('/[A-Za-z]/', $password) || !preg_match('/\d/', $password)) {
        return '密码需要同时包含字母和数字';
    }
    return null;
}

function normalize_email(string $email): string
{
    return strtolower(trim($email));
}

function valid_url(string $url): bool
{
    if ($url === '') {
        return false;
    }
    $parts = parse_url($url);
    if ($parts === false || empty($parts['scheme']) || empty($parts['host'])) {
        return false;
    }
    return in_array(strtolower($parts['scheme']), ['http', 'https'], true);
}

/**
 * 截断展示用字符串，避免日志中出现完整敏感信息
 */
function mask_secret(string $value, int $keep = 4): string
{
    $len = strlen($value);
    if ($len <= $keep) {
        return str_repeat('*', $len);
    }
    return substr($value, 0, $keep) . str_repeat('*', max(0, $len - $keep - 2)) . substr($value, -2);
}

function mask_email(string $email): string
{
    $parts = explode('@', $email, 2);
    if (count($parts) !== 2) {
        return '***';
    }
    $name = $parts[0];
    $visible = substr($name, 0, 1);
    return $visible . str_repeat('*', max(1, strlen($name) - 1)) . '@' . $parts[1];
}
