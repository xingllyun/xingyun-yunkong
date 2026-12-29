<?php
declare(strict_types=1);

namespace App\Core;

final class Auth
{
    public const ADMIN_COOKIE = 'xy_admin';
    private const USER_TOKEN_DAYS = 30;
    private const ADMIN_TOKEN_DAYS = 7;

    /** @return array{token:string,expires_at:string} */
    public static function issueUserToken(int $userId, string $deviceName = '', string $ip = ''): array
    {
        $token = bin2hex(random_bytes(32));
        $expiresAt = date('Y-m-d H:i:s', time() + self::USER_TOKEN_DAYS * 86400);
        Db::exec(
            'INSERT INTO user_tokens (user_id, token_hash, device_name, ip, expires_at, created_at, last_used_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [$userId, hash('sha256', $token), mb_substr($deviceName, 0, 120), $ip, $expiresAt, now(), now()]
        );
        return ['token' => $token, 'expires_at' => $expiresAt];
    }

    public static function revokeUserToken(string $token): void
    {
        Db::exec('DELETE FROM user_tokens WHERE token_hash = ?', [hash('sha256', $token)]);
    }

    /** @return array<string,mixed>|null */
    public static function userFromRequest(): ?array
    {
        $token = Request::bearerToken();
        if ($token === null) {
            return null;
        }
        $hash = hash('sha256', $token);
        $row = Db::row(
            'SELECT u.*, t.id AS token_id, t.last_used_at AS token_last_used_at
             FROM user_tokens t JOIN users u ON u.id = t.user_id
             WHERE t.token_hash = ? AND t.expires_at > ? LIMIT 1',
            [$hash, now()]
        );
        if (!$row) {
            return null;
        }
        if ($row['token_last_used_at'] === null || strtotime((string) $row['token_last_used_at']) < time() - 3600) {
            Db::exec('UPDATE user_tokens SET last_used_at = ? WHERE id = ?', [now(), $row['token_id']]);
        }
        unset($row['password_hash']);
        return $row;
    }

    /** @return array<string,mixed> */
    public static function requireUser(): array
    {
        $user = self::userFromRequest();
        if ($user === null) {
            Response::fail('请先登录', 401, 401);
        }
        if (($user['status'] ?? 'active') !== 'active') {
            Response::fail('账号已被禁用', 403, 403);
        }
        return $user;
    }

    /** @return array{token:string,expires_at:string} */
    public static function issueAdminSession(int $adminId, string $ip = '', string $userAgent = ''): array
    {
        $token = bin2hex(random_bytes(32));
        $expiresAt = date('Y-m-d H:i:s', time() + self::ADMIN_TOKEN_DAYS * 86400);
        Db::exec(
            'INSERT INTO admin_sessions (admin_id, token_hash, ip, user_agent, expires_at, created_at) VALUES (?, ?, ?, ?, ?, ?)',
            [$adminId, hash('sha256', $token), $ip, mb_substr($userAgent, 0, 255), $expiresAt, now()]
        );
        if (!headers_sent()) {
            setcookie(self::ADMIN_COOKIE, $token, [
                'expires' => time() + self::ADMIN_TOKEN_DAYS * 86400,
                'path' => '/',
                'secure' => is_https(),
                'httponly' => true,
                'samesite' => 'Lax',
            ]);
        }
        return ['token' => $token, 'expires_at' => $expiresAt];
    }

    public static function revokeAdminToken(string $token): void
    {
        Db::exec('DELETE FROM admin_sessions WHERE token_hash = ?', [hash('sha256', $token)]);
    }

    public static function adminTokenFromRequest(): ?string
    {
        $bearer = Request::bearerToken();
        if ($bearer !== null) {
            return $bearer;
        }
        $cookie = $_COOKIE[self::ADMIN_COOKIE] ?? null;
        return is_string($cookie) && $cookie !== '' ? $cookie : null;
    }

    /** @return array<string,mixed>|null */
    public static function adminFromRequest(): ?array
    {
        $token = self::adminTokenFromRequest();
        if ($token === null) {
            return null;
        }
        $row = Db::row(
            'SELECT a.id, a.username, a.email, a.created_at, a.last_login_at, s.id AS session_id
             FROM admin_sessions s JOIN admins a ON a.id = s.admin_id
             WHERE s.token_hash = ? AND s.expires_at > ? LIMIT 1',
            [hash('sha256', $token), now()]
        );
        return $row ?: null;
    }

    /** @return array<string,mixed> */
    public static function requireAdmin(): array
    {
        $admin = self::adminFromRequest();
        if ($admin === null) {
            Response::fail('未登录或会话已过期', 401, 401);
        }
        return $admin;
    }

    /** @return array<string,mixed> */
    public static function requireAdminWeb(): array
    {
        $admin = self::adminFromRequest();
        if ($admin === null) {
            Response::redirect('/ioccoi/login');
        }
        return $admin;
    }
}
