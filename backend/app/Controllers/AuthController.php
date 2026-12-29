<?php
declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Db;
use App\Core\RateLimit;
use App\Core\Request;
use App\Core\Response;
use App\Core\Settings;
use App\Services\Mailer;

final class AuthController
{
    private const CODE_TTL = 300;
    private const CODE_MAX_ATTEMPTS = 5;

    public function sendCode(): never
    {
        $email = normalize_email(Request::str('email'));
        $purpose = Request::str('purpose', 'register');
        if (!valid_email($email)) {
            Response::fail('邮箱格式不正确', 422, 422);
        }
        if (!in_array($purpose, ['register', 'reset_password'], true)) {
            Response::fail('参数错误', 422, 422);
        }
        if (!RateLimit::attempt('sendcode:ip:' . client_ip(), 20, 3600)) {
            Response::fail('发送过于频繁，请稍后再试', 429, 429);
        }
        $last = Db::row('SELECT created_at FROM email_codes WHERE email = ? ORDER BY id DESC LIMIT 1', [$email]);
        if ($last && strtotime((string) $last['created_at']) > time() - 60) {
            Response::fail('发送过于频繁，请 60 秒后再试', 429, 429);
        }
        $count24 = (int) Db::value(
            'SELECT COUNT(*) FROM email_codes WHERE email = ? AND created_at > ?',
            [$email, date('Y-m-d H:i:s', time() - 86400)]
        );
        if ($count24 >= 10) {
            Response::fail('该邮箱今日发送次数已达上限', 429, 429);
        }

        $user = Db::row('SELECT id FROM users WHERE email = ? LIMIT 1', [$email]);
        if ($purpose === 'register') {
            if (!Settings::bool('register_enabled', true)) {
                Response::fail('当前暂未开放注册', 403, 403);
            }
            if ($user) {
                Response::fail('该邮箱已注册，请直接登录', 409, 409);
            }
        }
        if (!Mailer::configured()) {
            Response::fail('邮箱服务未配置，请联系管理员', 503, 503);
        }
        if ($purpose === 'reset_password' && !$user) {
            // 不暴露邮箱是否存在
            Response::ok(['cooldown' => 60], '如果邮箱已注册，验证码将发送至该邮箱');
        }

        $code = str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);
        $hash = self::hashCode($email, $purpose, $code);

        // 使同一邮箱同一用途的旧验证码立即失效
        Db::exec(
            'UPDATE email_codes SET used_at = ? WHERE email = ? AND purpose = ? AND used_at IS NULL',
            [now(), $email, $purpose]
        );
        $codeId = Db::insert(
            'INSERT INTO email_codes (email, purpose, code_hash, expires_at, attempts, ip, created_at) VALUES (?, ?, ?, ?, 0, ?, ?)',
            [$email, $purpose, $hash, date('Y-m-d H:i:s', time() + self::CODE_TTL), client_ip(), now()]
        );
        if (!Mailer::sendCode($email, $code)) {
            Db::exec('DELETE FROM email_codes WHERE id = ?', [$codeId]);
            Response::fail('验证码发送失败，请稍后重试', 502, 502);
        }
        Response::ok(['cooldown' => 60], '验证码已发送');
    }

    public function register(): never
    {
        $email = normalize_email(Request::str('email'));
        $code = Request::str('code');
        $password = (string) Request::input('password', '');
        if (!Settings::bool('register_enabled', true)) {
            Response::fail('当前暂未开放注册', 403, 403);
        }
        if (!valid_email($email)) {
            Response::fail('邮箱格式不正确', 422, 422);
        }
        if (!preg_match('/^\d{6}$/', $code)) {
            Response::fail('验证码格式不正确', 422, 422);
        }
        if ($problem = password_problem($password)) {
            Response::fail($problem, 422, 422);
        }
        if (Db::row('SELECT id FROM users WHERE email = ? LIMIT 1', [$email])) {
            Response::fail('该邮箱已注册，请直接登录', 409, 409);
        }
        $codeId = $this->consumeCode($email, 'register', $code);
        if ($codeId === null) {
            Response::fail('验证码错误或已过期', 422, 422);
        }

        $result = Db::transaction(function () use ($email, $password, $codeId): array {
            Db::exec('UPDATE email_codes SET used_at = ? WHERE id = ?', [now(), $codeId]);
            $nickname = explode('@', $email)[0];
            $userId = Db::insert(
                'INSERT INTO users (email, password_hash, nickname, status, created_at, last_login_at) VALUES (?, ?, ?, ?, ?, ?)',
                [$email, hash_password($password), mb_substr($nickname, 0, 64), 'active', now(), now()]
            );
            $token = Auth::issueUserToken($userId, Request::str('device_name', '', 120), client_ip());
            return ['user_id' => $userId, 'token' => $token];
        });

        $user = Db::row('SELECT id, email, nickname, status, created_at, last_login_at FROM users WHERE id = ?', [$result['user_id']]);
        Response::ok([
            'token' => $result['token']['token'],
            'expires_at' => $result['token']['expires_at'],
            'user' => self::userPayload($user ?? []),
        ], '注册成功');
    }

    public function login(): never
    {
        $email = normalize_email(Request::str('email'));
        $password = (string) Request::input('password', '');
        if (!RateLimit::attempt('login:ip:' . client_ip(), 20, 900)) {
            Response::fail('登录尝试过于频繁，请稍后再试', 429, 429);
        }
        if ($email === '' || $password === '') {
            Response::fail('邮箱或密码错误', 401, 401);
        }
        $user = Db::row('SELECT * FROM users WHERE email = ? LIMIT 1', [$email]);
        if (!$user || !verify_password($password, (string) $user['password_hash'])) {
            Response::fail('邮箱或密码错误', 401, 401);
        }
        if (($user['status'] ?? 'active') !== 'active') {
            Response::fail('账号已被禁用', 403, 403);
        }
        $token = Auth::issueUserToken((int) $user['id'], Request::str('device_name', '', 120), client_ip());
        Db::exec('UPDATE users SET last_login_at = ? WHERE id = ?', [now(), $user['id']]);
        unset($user['password_hash']);
        Response::ok([
            'token' => $token['token'],
            'expires_at' => $token['expires_at'],
            'user' => self::userPayload($user),
        ], '登录成功');
    }

    public function logout(): never
    {
        $token = Request::bearerToken();
        if ($token !== null) {
            Auth::revokeUserToken($token);
        }
        Response::ok(null, '已退出登录');
    }

    public function me(): never
    {
        $user = Auth::requireUser();
        Response::ok(['user' => self::userPayload($user)]);
    }

    public function resetPassword(): never
    {
        $email = normalize_email(Request::str('email'));
        $code = Request::str('code');
        $password = (string) Request::input('password', '');
        if (!valid_email($email)) {
            Response::fail('邮箱格式不正确', 422, 422);
        }
        if ($problem = password_problem($password)) {
            Response::fail($problem, 422, 422);
        }
        $user = Db::row('SELECT id FROM users WHERE email = ? LIMIT 1', [$email]);
        if (!$user) {
            Response::fail('验证码错误或已过期', 422, 422);
        }
        $codeId = $this->consumeCode($email, 'reset_password', $code);
        if ($codeId === null) {
            Response::fail('验证码错误或已过期', 422, 422);
        }
        Db::transaction(function () use ($user, $password, $codeId): void {
            Db::exec('UPDATE email_codes SET used_at = ? WHERE id = ?', [now(), $codeId]);
            Db::exec('UPDATE users SET password_hash = ? WHERE id = ?', [hash_password($password), $user['id']]);
            Db::exec('DELETE FROM user_tokens WHERE user_id = ?', [$user['id']]);
        });
        Response::ok(null, '密码已重置，请重新登录');
    }

    /**
     * 校验验证码；成功返回验证码记录 ID，失败返回 null（并累计尝试次数）。
     */
    private function consumeCode(string $email, string $purpose, string $code): ?int
    {
        $row = Db::row(
            'SELECT * FROM email_codes WHERE email = ? AND purpose = ? AND used_at IS NULL ORDER BY id DESC LIMIT 1',
            [$email, $purpose]
        );
        if (!$row) {
            return null;
        }
        if (strtotime((string) $row['expires_at']) < time()) {
            return null;
        }
        if ((int) $row['attempts'] >= self::CODE_MAX_ATTEMPTS) {
            return null;
        }
        if (!hash_equals((string) $row['code_hash'], self::hashCode($email, $purpose, $code))) {
            Db::exec('UPDATE email_codes SET attempts = attempts + 1 WHERE id = ?', [$row['id']]);
            return null;
        }
        return (int) $row['id'];
    }

    private static function hashCode(string $email, string $purpose, string $code): string
    {
        $secret = (string) env('APP_KEY', 'xingyun');
        return hash_hmac('sha256', $code, $secret . '|' . $email . '|' . $purpose);
    }

    private static function userPayload(array $user): array
    {
        return [
            'id' => (int) ($user['id'] ?? 0),
            'email' => (string) ($user['email'] ?? ''),
            'nickname' => (string) ($user['nickname'] ?? ''),
            'status' => (string) ($user['status'] ?? 'active'),
            'created_at' => (string) ($user['created_at'] ?? ''),
            'last_login_at' => $user['last_login_at'] ?? null,
        ];
    }
}
