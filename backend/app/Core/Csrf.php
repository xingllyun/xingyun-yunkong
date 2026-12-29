<?php
declare(strict_types=1);

namespace App\Core;

final class Csrf
{
    public static function startSession(): void
    {
        if (session_status() === PHP_SESSION_ACTIVE) {
            return;
        }
        $secure = is_https();
        session_name('xy_session');
        session_set_cookie_params([
            'lifetime' => 0,
            'path' => '/',
            'secure' => $secure,
            'httponly' => true,
            'samesite' => 'Lax',
        ]);
        session_start();
    }

    public static function token(): string
    {
        self::startSession();
        if (empty($_SESSION['_csrf'])) {
            $_SESSION['_csrf'] = bin2hex(random_bytes(24));
        }
        return (string) $_SESSION['_csrf'];
    }

    public static function field(): string
    {
        return '<input type="hidden" name="_csrf" value="' . e(self::token()) . '">';
    }

    public static function verify(): bool
    {
        self::startSession();
        $sent = (string) ($_POST['_csrf'] ?? $_SERVER['HTTP_X_CSRF_TOKEN'] ?? '');
        return $sent !== '' && !empty($_SESSION['_csrf']) && hash_equals((string) $_SESSION['_csrf'], $sent);
    }

    public static function require(): void
    {
        if (!self::verify()) {
            Response::html('<h1>403</h1><p>CSRF 校验失败，请刷新页面后重试。</p>', 403);
        }
    }
}
