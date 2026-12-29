<?php
declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Db;
use App\Core\Logger;
use App\Core\RateLimit;
use App\Core\Request;
use App\Core\Response;
use App\Core\Settings;
use App\Services\Epay;
use App\Services\Mailer;

final class AdminApiController
{
    private const MODES = ['toast', 'system', 'beautified', 'ios', 'browser', 'html'];
    private const ACTIONS = ['none', 'close', 'open_url', 'copy'];
    private const CONTENT_FORMATS = ['markdown', 'html'];
    private const PUBLISH_STATUS = ['published', 'hidden'];
    private const FEEDBACK_STATUS = ['pending', 'processing', 'replied', 'closed'];

    // ---------------------------------------------------------------- 认证

    public function login(): never
    {
        if (!RateLimit::attempt('adminlogin:ip:' . client_ip(), 5, 900)) {
            Response::fail('登录尝试过于频繁，请 15 分钟后再试', 429, 429);
        }
        $account = Request::str('username', Request::str('email'));
        $password = (string) Request::input('password', '');
        if ($account === '' || $password === '') {
            Response::fail('用户名或密码错误', 401, 401);
        }
        $admin = Db::row('SELECT * FROM admins WHERE username = ? OR email = ? LIMIT 1', [$account, $account]);
        if (!$admin || !verify_password($password, (string) $admin['password_hash'])) {
            Response::fail('用户名或密码错误', 401, 401);
        }
        $session = Auth::issueAdminSession((int) $admin['id'], client_ip(), (string) Request::header('User-Agent'));
        Db::exec('UPDATE admins SET last_login_at = ? WHERE id = ?', [now(), $admin['id']]);
        Logger::admin((int) $admin['id'], '登录', '管理员登录成功');
        Response::ok([
            'token' => $session['token'],
            'expires_at' => $session['expires_at'],
            'admin' => ['id' => (int) $admin['id'], 'username' => (string) $admin['username'], 'email' => (string) $admin['email']],
        ], '登录成功');
    }

    public function logout(): never
    {
        $token = Auth::adminTokenFromRequest();
        if ($token !== null) {
            Auth::revokeAdminToken($token);
        }
        if (!headers_sent()) {
            setcookie(Auth::ADMIN_COOKIE, '', ['expires' => time() - 3600, 'path' => '/', 'httponly' => true, 'samesite' => 'Lax']);
        }
        Response::ok(null, '已退出');
    }

    public function dashboard(): never
    {
        Auth::requireAdmin();
        $today = date('Y-m-d');
        Response::ok([
            'apps' => (int) Db::value('SELECT COUNT(*) FROM apps'),
            'users' => (int) Db::value('SELECT COUNT(*) FROM users'),
            'devices_today' => (int) Db::value('SELECT COUNT(*) FROM devices WHERE stat_date = ?', [$today]),
            'users_today' => (int) Db::value('SELECT COUNT(*) FROM users WHERE created_at >= ?', [$today . ' 00:00:00']),
            'pending_feedbacks' => (int) Db::value("SELECT COUNT(*) FROM feedbacks WHERE status IN ('pending','processing')"),
            'orders_paid' => (int) Db::value("SELECT COUNT(*) FROM support_orders WHERE status = 'paid'"),
            'revenue' => number_format((float) Db::value("SELECT COALESCE(SUM(amount),0) FROM support_orders WHERE status = 'paid'"), 2, '.', ''),
            'trend' => $this->deviceTrend(7),
        ]);
    }


    // ---------------------------------------------------------------- App 端管理鉴权

    /**
     * App 用户（启用状态）或管理员均可访问：App 端使用用户 Token 管理应用、公告与升级配置。
     * 管理员 Token / Cookie 仍然有效，后台行为不变。
     *
     * @return array{type: string, id: int}
     */
    private function requireAppManager(): array
    {
        $admin = Auth::adminFromRequest();
        if ($admin) {
            return ['type' => 'admin', 'id' => (int) $admin['id']];
        }
        $user = Auth::userFromRequest();
        if (!$user) {
            Response::fail('请先登录', 401, 401);
        }
        if (($user['status'] ?? 'active') !== 'active') {
            Response::fail('账号已被禁用', 403, 403);
        }
        return ['type' => 'user', 'id' => (int) $user['id']];
    }

    private function logAppManager(array $actor, string $action, string $detail): void
    {
        if (($actor['type'] ?? '') === 'admin') {
            Logger::admin((int) $actor['id'], $action, $detail);
        }
    }

    // ---------------------------------------------------------------- 应用

    public function appsIndex(): never
    {
        // 管理后台列表仅管理员可访问；App 端使用 /api/admin/stats/apps（用户 Token 可用）
        Auth::requireAdmin();
        $rows = Db::rows('SELECT * FROM apps ORDER BY id DESC LIMIT 500');
        Response::ok(['list' => array_map([$this, 'appPayload'], $rows)]);
    }

    public function appsCreate(): never
    {
        $actor = $this->requireAppManager();
        $data = $this->pickApp();
        $data['created_at'] = now();
        $data['updated_at'] = now();
        if (Db::row('SELECT id FROM apps WHERE bundle_id = ?', [$data['bundle_id']])) {
            Response::fail('Bundle ID 已存在', 409, 409);
        }
        $id = Db::insert(
            'INSERT INTO apps (bundle_id, name, version, build, channel, icon_url, remark, announcement_enabled, update_enabled, stats_enabled, created_at, updated_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            array_values($data)
        );
        $this->logAppManager($actor, '新增应用', $data['bundle_id']);
        Response::ok(['id' => $id], '已创建');
    }

    public function appsUpdate(string $id): never
    {
        $actor = $this->requireAppManager();
        if (!Db::row('SELECT id FROM apps WHERE id = ?', [(int) $id])) {
            Response::fail('应用不存在', 404, 404);
        }
        $data = $this->pickApp();
        if (Db::row('SELECT id FROM apps WHERE bundle_id = ? AND id <> ?', [$data['bundle_id'], (int) $id])) {
            Response::fail('Bundle ID 已存在', 409, 409);
        }
        $data['updated_at'] = now();
        $sets = implode(', ', array_map(static fn(string $k): string => "`{$k}` = ?", array_keys($data)));
        Db::exec("UPDATE apps SET {$sets} WHERE id = ?", [...array_values($data), (int) $id]);
        $this->logAppManager($actor, '更新应用', $data['bundle_id']);
        Response::ok(null, '已保存');
    }

    public function appsDelete(string $id): never
    {
        $actor = $this->requireAppManager();
        $app = Db::row('SELECT * FROM apps WHERE id = ?', [(int) $id]);
        if (!$app) {
            Response::fail('应用不存在', 404, 404);
        }
        Db::exec('DELETE FROM announcements WHERE app_id = ?', [$app['id']]);
        Db::exec('DELETE FROM app_updates WHERE app_id = ?', [$app['id']]);
        Db::exec('DELETE FROM devices WHERE app_id = ?', [$app['id']]);
        Db::exec('DELETE FROM events WHERE app_id = ?', [$app['id']]);
        Db::exec('DELETE FROM apps WHERE id = ?', [$app['id']]);
        $this->logAppManager($actor, '删除应用', (string) $app['bundle_id']);
        Response::ok(null, '已删除');
    }

    // ---------------------------------------------------------------- 渠道

    public function channelsIndex(): never
    {
        Auth::requireAdmin();
        Response::ok(['list' => Db::rows('SELECT * FROM channels ORDER BY id ASC')]);
    }

    public function channelsCreate(): never
    {
        $admin = Auth::requireAdmin();
        [$slug, $name, $enabled] = $this->pickChannel();
        if (Db::row('SELECT id FROM channels WHERE slug = ?', [$slug])) {
            Response::fail('渠道标识已存在', 409, 409);
        }
        $id = Db::insert('INSERT INTO channels (slug, name, enabled, created_at, updated_at) VALUES (?, ?, ?, ?, ?)', [$slug, $name, $enabled, now(), now()]);
        Logger::admin((int) $admin['id'], '新增渠道', $slug);
        Response::ok(['id' => $id], '已创建');
    }

    public function channelsUpdate(string $id): never
    {
        $admin = Auth::requireAdmin();
        if (!Db::row('SELECT id FROM channels WHERE id = ?', [(int) $id])) {
            Response::fail('渠道不存在', 404, 404);
        }
        [$slug, $name, $enabled] = $this->pickChannel();
        if (Db::row('SELECT id FROM channels WHERE slug = ? AND id <> ?', [$slug, (int) $id])) {
            Response::fail('渠道标识已存在', 409, 409);
        }
        Db::exec('UPDATE channels SET slug = ?, name = ?, enabled = ?, updated_at = ? WHERE id = ?', [$slug, $name, $enabled, now(), (int) $id]);
        Logger::admin((int) $admin['id'], '更新渠道', $slug);
        Response::ok(null, '已保存');
    }

    public function channelsDelete(string $id): never
    {
        $admin = Auth::requireAdmin();
        Db::exec('DELETE FROM channels WHERE id = ?', [(int) $id]);
        Logger::admin((int) $admin['id'], '删除渠道', '#' . (int) $id);
        Response::ok(null, '已删除');
    }

    // ---------------------------------------------------------------- 公告

    public function announcementsIndex(): never
    {
        $this->requireAppManager();
        $appId = (int) Request::query('app_id', 0);
        $sql = 'SELECT n.*, a.bundle_id, a.name AS app_name FROM announcements n LEFT JOIN apps a ON a.id = n.app_id';
        $params = [];
        if ($appId > 0) {
            $sql .= ' WHERE n.app_id = ?';
            $params[] = $appId;
        }
        $sql .= ' ORDER BY n.id DESC LIMIT 300';
        Response::ok(['list' => array_map([$this, 'announcementPayload'], Db::rows($sql, $params))]);
    }

    public function announcementsCreate(): never
    {
        $actor = $this->requireAppManager();
        $data = $this->pickAnnouncement();
        $data['created_at'] = now();
        $data['updated_at'] = now();
        $cols = implode(', ', array_map(static fn(string $k): string => "`{$k}`", array_keys($data)));
        $marks = implode(', ', array_fill(0, count($data), '?'));
        $id = Db::insert("INSERT INTO announcements ({$cols}) VALUES ({$marks})", array_values($data));
        $this->logAppManager($actor, '新增公告', 'app_id=' . $data['app_id']);
        Response::ok(['id' => $id], '已保存');
    }

    public function announcementsUpdate(string $id): never
    {
        $actor = $this->requireAppManager();
        if (!Db::row('SELECT id FROM announcements WHERE id = ?', [(int) $id])) {
            Response::fail('公告不存在', 404, 404);
        }
        $data = $this->pickAnnouncement();
        $data['updated_at'] = now();
        $sets = implode(', ', array_map(static fn(string $k): string => "`{$k}` = ?", array_keys($data)));
        Db::exec("UPDATE announcements SET {$sets} WHERE id = ?", [...array_values($data), (int) $id]);
        $this->logAppManager($actor, '更新公告', '#' . (int) $id);
        Response::ok(null, '已保存');
    }

    public function announcementsDelete(string $id): never
    {
        $admin = Auth::requireAdmin();
        Db::exec('DELETE FROM announcements WHERE id = ?', [(int) $id]);
        Logger::admin((int) $admin['id'], '删除公告', '#' . (int) $id);
        Response::ok(null, '已删除');
    }

    // ---------------------------------------------------------------- 升级

    public function updatesIndex(): never
    {
        $this->requireAppManager();
        $appId = (int) Request::query('app_id', 0);
        $sql = 'SELECT u.*, a.bundle_id, a.name AS app_name FROM app_updates u LEFT JOIN apps a ON a.id = u.app_id';
        $params = [];
        if ($appId > 0) {
            $sql .= ' WHERE u.app_id = ?';
            $params[] = $appId;
        }
        $sql .= ' ORDER BY u.id DESC LIMIT 300';
        Response::ok(['list' => array_map([$this, 'updatePayload'], Db::rows($sql, $params))]);
    }

    public function updatesCreate(): never
    {
        $actor = $this->requireAppManager();
        $data = $this->pickUpdate();
        $data['created_at'] = now();
        $data['updated_at'] = now();
        $cols = implode(', ', array_map(static fn(string $k): string => "`{$k}`", array_keys($data)));
        $marks = implode(', ', array_fill(0, count($data), '?'));
        $id = Db::insert("INSERT INTO app_updates ({$cols}) VALUES ({$marks})", array_values($data));
        $this->logAppManager($actor, '新增升级', 'app_id=' . $data['app_id']);
        Response::ok(['id' => $id], '已保存');
    }

    public function updatesUpdate(string $id): never
    {
        $actor = $this->requireAppManager();
        if (!Db::row('SELECT id FROM app_updates WHERE id = ?', [(int) $id])) {
            Response::fail('升级配置不存在', 404, 404);
        }
        $data = $this->pickUpdate();
        $data['updated_at'] = now();
        $sets = implode(', ', array_map(static fn(string $k): string => "`{$k}` = ?", array_keys($data)));
        Db::exec("UPDATE app_updates SET {$sets} WHERE id = ?", [...array_values($data), (int) $id]);
        $this->logAppManager($actor, '更新升级', '#' . (int) $id);
        Response::ok(null, '已保存');
    }

    public function updatesDelete(string $id): never
    {
        $admin = Auth::requireAdmin();
        Db::exec('DELETE FROM app_updates WHERE id = ?', [(int) $id]);
        Logger::admin((int) $admin['id'], '删除升级', '#' . (int) $id);
        Response::ok(null, '已删除');
    }

    // ---------------------------------------------------------------- 统计

    public function statsApps(): never
    {
        $user = Auth::userFromRequest();
        $admin = Auth::adminFromRequest();
        if (!$user && !$admin) {
            Response::fail('请先登录', 401, 401);
        }
        if ($user && ($user['status'] ?? 'active') !== 'active') {
            Response::fail('账号已被禁用', 403, 403);
        }
        $search = trim((string) Request::query('search', ''));
        $today = date('Y-m-d');
        $sql = 'SELECT a.*, COALESCE(d.cnt, 0) AS today_users
                FROM apps a
                LEFT JOIN (SELECT app_id, COUNT(*) AS cnt FROM devices WHERE stat_date = ? GROUP BY app_id) d ON d.app_id = a.id';
        $params = [$today];
        if ($search !== '') {
            $like = '%' . $search . '%';
            $sql .= ' WHERE (a.name LIKE ? OR a.bundle_id LIKE ? OR a.remark LIKE ?)';
            array_push($params, $like, $like, $like);
        }
        $sql .= ' ORDER BY today_users DESC, a.id DESC LIMIT 200';
        $list = array_map(function (array $row): array {
            $payload = $this->appPayload($row);
            $payload['today_users'] = (int) $row['today_users'];
            return $payload;
        }, Db::rows($sql, $params));
        Response::ok(['list' => $list, 'date' => $today]);
    }

    public function eventsIndex(): never
    {
        Auth::requireAdmin();
        $limit = min(200, max(1, (int) Request::query('limit', 50)));
        $rows = Db::rows(
            'SELECT e.*, a.bundle_id FROM events e LEFT JOIN apps a ON a.id = e.app_id ORDER BY e.id DESC LIMIT ' . $limit
        );
        Response::ok(['list' => $rows]);
    }

    // ---------------------------------------------------------------- 用户

    public function usersIndex(): never
    {
        Auth::requireAdmin();
        $search = trim((string) Request::query('search', ''));
        $sql = 'SELECT id, email, nickname, status, created_at, last_login_at FROM users';
        $params = [];
        if ($search !== '') {
            $sql .= ' WHERE email LIKE ? OR nickname LIKE ?';
            $like = '%' . $search . '%';
            array_push($params, $like, $like);
        }
        $sql .= ' ORDER BY id DESC LIMIT 300';
        $list = Db::rows($sql, $params);
        foreach ($list as &$row) {
            $row['id'] = (int) $row['id'];
        }
        Response::ok(['list' => $list]);
    }

    public function userStatus(string $id): never
    {
        $admin = Auth::requireAdmin();
        $status = Request::str('status');
        if (!in_array($status, ['active', 'disabled'], true)) {
            Response::fail('状态不正确', 422, 422);
        }
        if (!Db::row('SELECT id FROM users WHERE id = ?', [(int) $id])) {
            Response::fail('用户不存在', 404, 404);
        }
        Db::exec('UPDATE users SET status = ? WHERE id = ?', [$status, (int) $id]);
        if ($status === 'disabled') {
            Db::exec('DELETE FROM user_tokens WHERE user_id = ?', [(int) $id]);
        }
        Logger::admin((int) $admin['id'], '修改用户状态', '#' . (int) $id . ' -> ' . $status);
        Response::ok(null, '已更新');
    }

    // ---------------------------------------------------------------- 邮件设置

    public function emailSettings(): never
    {
        Auth::requireAdmin();
        Response::ok([
            'mail_enabled' => Settings::bool('mail_enabled'),
            'mail_driver' => (string) Settings::get('mail_driver', 'smtp'),
            'mail_host' => (string) Settings::get('mail_host', ''),
            'mail_port' => (int) Settings::get('mail_port', 465),
            'mail_user' => (string) Settings::get('mail_user', ''),
            'mail_secure' => (string) Settings::get('mail_secure', 'ssl'),
            'mail_from' => (string) Settings::get('mail_from', ''),
            'mail_from_name' => (string) Settings::get('mail_from_name', '星云云控'),
            'mail_pass_set' => (string) Settings::get('mail_pass', '') !== '',
        ]);
    }

    public function emailSettingsUpdate(): never
    {
        $admin = Auth::requireAdmin();
        $driver = Request::str('mail_driver', 'smtp');
        if (!in_array($driver, ['smtp', 'log'], true)) {
            Response::fail('驱动不正确', 422, 422);
        }
        $secure = Request::str('mail_secure', 'ssl');
        if (!in_array($secure, ['ssl', 'tls', ''], true)) {
            $secure = 'ssl';
        }
        $values = [
            'mail_enabled' => Request::bool('mail_enabled') ? '1' : '0',
            'mail_driver' => $driver,
            'mail_host' => Request::str('mail_host', '', 190),
            'mail_port' => (string) max(1, min(65535, Request::int('mail_port', 465))),
            'mail_user' => Request::str('mail_user', '', 190),
            'mail_secure' => $secure,
            'mail_from' => Request::str('mail_from', '', 190),
            'mail_from_name' => Request::str('mail_from_name', '星云云控', 60),
        ];
        $pass = (string) Request::input('mail_pass', '');
        if ($pass !== '') {
            $values['mail_pass'] = $pass;
        }
        Settings::setMany($values);
        Logger::admin((int) $admin['id'], '更新邮件设置', 'driver=' . $driver);
        Response::ok(null, '已保存');
    }

    public function testEmail(): never
    {
        $admin = Auth::requireAdmin();
        $to = normalize_email(Request::str('to'));
        if (!valid_email($to)) {
            Response::fail('收件邮箱格式不正确', 422, 422);
        }
        if (!Mailer::configured()) {
            Response::fail('请先启用并保存邮件配置', 400, 400);
        }
        $ok = Mailer::send($to, '星云云控 测试邮件', '<p>这是一封来自星云云控后台的测试邮件，收到说明 SMTP 配置可用。</p>');
        if (!$ok) {
            Response::fail('测试邮件发送失败，请检查 SMTP 配置或查看日志', 502, 502);
        }
        Logger::admin((int) $admin['id'], '发送测试邮件', mask_email($to));
        Response::ok(null, '测试邮件已发送');
    }

    // ---------------------------------------------------------------- 更新日志

    public function changelogsIndex(): never
    {
        Auth::requireAdmin();
        Response::ok(['list' => Db::rows('SELECT * FROM changelogs ORDER BY pinned DESC, released_at DESC, id DESC')]);
    }

    public function changelogsCreate(): never
    {
        $admin = Auth::requireAdmin();
        $data = $this->pickChangelog();
        $data['created_at'] = now();
        $data['updated_at'] = now();
        $cols = implode(', ', array_map(static fn(string $k): string => "`{$k}`", array_keys($data)));
        $marks = implode(', ', array_fill(0, count($data), '?'));
        $id = Db::insert("INSERT INTO changelogs ({$cols}) VALUES ({$marks})", array_values($data));
        Logger::admin((int) $admin['id'], '新增更新日志', $data['version']);
        Response::ok(['id' => $id], '已保存');
    }

    public function changelogsUpdate(string $id): never
    {
        $admin = Auth::requireAdmin();
        if (!Db::row('SELECT id FROM changelogs WHERE id = ?', [(int) $id])) {
            Response::fail('更新日志不存在', 404, 404);
        }
        $data = $this->pickChangelog();
        $data['updated_at'] = now();
        $sets = implode(', ', array_map(static fn(string $k): string => "`{$k}` = ?", array_keys($data)));
        Db::exec("UPDATE changelogs SET {$sets} WHERE id = ?", [...array_values($data), (int) $id]);
        Logger::admin((int) $admin['id'], '更新更新日志', $data['version']);
        Response::ok(null, '已保存');
    }

    public function changelogsDelete(string $id): never
    {
        $admin = Auth::requireAdmin();
        Db::exec('DELETE FROM changelogs WHERE id = ?', [(int) $id]);
        Logger::admin((int) $admin['id'], '删除更新日志', '#' . (int) $id);
        Response::ok(null, '已删除');
    }

    // ---------------------------------------------------------------- 使用说明

    public function helpIndex(): never
    {
        Auth::requireAdmin();
        Response::ok(['list' => Db::rows('SELECT * FROM help_docs ORDER BY sort_order ASC, id ASC')]);
    }

    public function helpCreate(): never
    {
        $admin = Auth::requireAdmin();
        $data = $this->pickHelp();
        $data['created_at'] = now();
        $data['updated_at'] = now();
        $cols = implode(', ', array_map(static fn(string $k): string => "`{$k}`", array_keys($data)));
        $marks = implode(', ', array_fill(0, count($data), '?'));
        $id = Db::insert("INSERT INTO help_docs ({$cols}) VALUES ({$marks})", array_values($data));
        Logger::admin((int) $admin['id'], '新增使用说明', $data['title']);
        Response::ok(['id' => $id], '已保存');
    }

    public function helpUpdate(string $id): never
    {
        $admin = Auth::requireAdmin();
        if (!Db::row('SELECT id FROM help_docs WHERE id = ?', [(int) $id])) {
            Response::fail('文档不存在', 404, 404);
        }
        $data = $this->pickHelp();
        $data['updated_at'] = now();
        $sets = implode(', ', array_map(static fn(string $k): string => "`{$k}` = ?", array_keys($data)));
        Db::exec("UPDATE help_docs SET {$sets} WHERE id = ?", [...array_values($data), (int) $id]);
        Logger::admin((int) $admin['id'], '更新使用说明', $data['title']);
        Response::ok(null, '已保存');
    }

    public function helpDelete(string $id): never
    {
        $admin = Auth::requireAdmin();
        Db::exec('DELETE FROM help_docs WHERE id = ?', [(int) $id]);
        Logger::admin((int) $admin['id'], '删除使用说明', '#' . (int) $id);
        Response::ok(null, '已删除');
    }

    // ---------------------------------------------------------------- 反馈

    public function feedbacksIndex(): never
    {
        Auth::requireAdmin();
        $status = (string) Request::query('status', '');
        $sql = 'SELECT f.*, u.email AS user_email,
                (SELECT COUNT(*) FROM feedback_replies r WHERE r.feedback_id = f.id) AS reply_count
                FROM feedbacks f LEFT JOIN users u ON u.id = f.user_id';
        $params = [];
        if (in_array($status, self::FEEDBACK_STATUS, true)) {
            $sql .= ' WHERE f.status = ?';
            $params[] = $status;
        }
        $sql .= ' ORDER BY f.id DESC LIMIT 200';
        Response::ok(['list' => Db::rows($sql, $params)]);
    }

    public function feedbackDetail(string $id): never
    {
        Auth::requireAdmin();
        $row = Db::row(
            'SELECT f.*, u.email AS user_email FROM feedbacks f LEFT JOIN users u ON u.id = f.user_id WHERE f.id = ?',
            [(int) $id]
        );
        if (!$row) {
            Response::fail('反馈不存在', 404, 404);
        }
        $row['images'] = Db::rows('SELECT path, mime FROM feedback_images WHERE feedback_id = ?', [(int) $id]);
        $row['replies'] = Db::rows(
            'SELECT r.id, r.content, r.created_at, a.username AS admin_name
             FROM feedback_replies r LEFT JOIN admins a ON a.id = r.admin_id WHERE r.feedback_id = ? ORDER BY r.id ASC',
            [(int) $id]
        );
        Response::ok($row);
    }

    public function feedbackReply(string $id): never
    {
        $admin = Auth::requireAdmin();
        $content = Request::str('content');
        if ($content === '' || mb_strlen($content) > 2000) {
            Response::fail('回复内容需为 1-2000 字', 422, 422);
        }
        if (!Db::row('SELECT id FROM feedbacks WHERE id = ?', [(int) $id])) {
            Response::fail('反馈不存在', 404, 404);
        }
        Db::insert(
            'INSERT INTO feedback_replies (feedback_id, admin_id, content, created_at) VALUES (?, ?, ?, ?)',
            [(int) $id, $admin['id'], $content, now()]
        );
        Db::exec("UPDATE feedbacks SET status = 'replied', updated_at = ? WHERE id = ?", [now(), (int) $id]);
        Logger::admin((int) $admin['id'], '回复反馈', '#' . (int) $id);
        Response::ok(null, '回复已发送');
    }

    public function feedbackStatus(string $id): never
    {
        $admin = Auth::requireAdmin();
        $status = Request::str('status');
        if (!in_array($status, self::FEEDBACK_STATUS, true)) {
            Response::fail('状态不正确', 422, 422);
        }
        Db::exec('UPDATE feedbacks SET status = ?, updated_at = ? WHERE id = ?', [$status, now(), (int) $id]);
        Logger::admin((int) $admin['id'], '修改反馈状态', '#' . (int) $id . ' -> ' . $status);
        Response::ok(null, '已更新');
    }

    // ---------------------------------------------------------------- 易支付

    public function epaySettings(): never
    {
        Auth::requireAdmin();
        Response::ok([
            'epay_enabled' => Settings::bool('epay_enabled'),
            'epay_gateway' => (string) Settings::get('epay_gateway', ''),
            'epay_pid' => (string) Settings::get('epay_pid', ''),
            'epay_key_set' => (string) Settings::get('epay_key', '') !== '',
            'epay_channels' => array_values(array_filter(explode(',', (string) Settings::get('epay_channels', 'alipay,wxpay,qqpay')))),
            'epay_min_amount' => (float) Settings::get('epay_min_amount', 1),
            'notify_url' => Epay::notifyUrl(),
            'return_url' => Epay::returnUrl(),
        ]);
    }

    public function epaySettingsUpdate(): never
    {
        $admin = Auth::requireAdmin();
        $gateway = Request::str('epay_gateway', '', 500);
        if ($gateway !== '' && !valid_url($gateway)) {
            Response::fail('易支付网关地址不正确', 422, 422);
        }
        $channels = Request::input('epay_channels', []);
        if (!is_array($channels)) {
            $channels = array_filter(array_map('trim', explode(',', (string) $channels)));
        }
        $channels = array_values(array_intersect(array_keys(Epay::PAY_TYPES), $channels));
        $values = [
            'epay_enabled' => Request::bool('epay_enabled') ? '1' : '0',
            'epay_gateway' => $gateway,
            'epay_pid' => Request::str('epay_pid', '', 64),
            'epay_channels' => implode(',', $channels),
            'epay_min_amount' => (string) max(0.01, min(100000, (float) Request::input('epay_min_amount', 1))),
        ];
        $key = (string) Request::input('epay_key', '');
        if ($key !== '') {
            $values['epay_key'] = $key;
        }
        Settings::setMany($values);
        Logger::admin((int) $admin['id'], '更新易支付设置', 'enabled=' . $values['epay_enabled']);
        Response::ok(null, '已保存');
    }

    public function supportOrders(): never
    {
        Auth::requireAdmin();
        $rows = Db::rows(
            'SELECT o.*, u.email AS user_email FROM support_orders o LEFT JOIN users u ON u.id = o.user_id ORDER BY o.id DESC LIMIT 300'
        );
        Response::ok(['list' => $rows]);
    }

    // ---------------------------------------------------------------- 系统设置 / 日志

    public function settingsGet(): never
    {
        Auth::requireAdmin();
        Response::ok([
            'site_name' => (string) Settings::get('site_name', '星云云控'),
            'site_url' => (string) Settings::get('site_url', ''),
            'api_url' => (string) Settings::get('api_url', ''),
            'register_enabled' => Settings::bool('register_enabled', true),
            'github_url' => (string) Settings::get('github_url', ''),
            'copyright' => (string) Settings::get('copyright', '© 2026 星云云络（IOCC）科技 版权所有 · 星云云控'),
        ]);
    }

    public function settingsUpdate(): never
    {
        $admin = Auth::requireAdmin();
        $siteUrl = rtrim(Request::str('site_url', '', 500), '/');
        $apiUrl = rtrim(Request::str('api_url', '', 500), '/');
        if ($siteUrl !== '' && !valid_url($siteUrl)) {
            Response::fail('站点地址不正确', 422, 422);
        }
        if ($apiUrl !== '' && !valid_url($apiUrl)) {
            Response::fail('API 地址不正确', 422, 422);
        }
        $github = Request::str('github_url', '', 500);
        if ($github !== '' && !valid_url($github)) {
            Response::fail('GitHub 地址不正确', 422, 422);
        }
        Settings::setMany([
            'site_name' => Request::str('site_name', '星云云控', 60),
            'site_url' => $siteUrl,
            'api_url' => $apiUrl,
            'register_enabled' => Request::bool('register_enabled') ? '1' : '0',
            'github_url' => $github,
            'copyright' => Request::str('copyright', '', 200),
        ]);
        Logger::admin((int) $admin['id'], '更新系统设置', '');
        Response::ok(null, '已保存');
    }

    public function logsIndex(): never
    {
        Auth::requireAdmin();
        $rows = Db::rows(
            'SELECT l.*, a.username FROM admin_logs l LEFT JOIN admins a ON a.id = l.admin_id ORDER BY l.id DESC LIMIT 200'
        );
        Response::ok(['list' => $rows]);
    }

    // ---------------------------------------------------------------- 数据组装 / 校验

    private function deviceTrend(int $days): array
    {
        $out = [];
        for ($i = $days - 1; $i >= 0; $i--) {
            $date = date('Y-m-d', strtotime("-{$i} day"));
            $out[] = [
                'date' => $date,
                'devices' => (int) Db::value('SELECT COUNT(*) FROM devices WHERE stat_date = ?', [$date]),
            ];
        }
        return $out;
    }

    private function appPayload(array $row): array
    {
        return [
            'id' => (int) $row['id'],
            'bundle_id' => (string) $row['bundle_id'],
            'name' => (string) $row['name'],
            'version' => (string) $row['version'],
            'build' => (string) $row['build'],
            'channel' => (string) $row['channel'],
            'icon_url' => (string) $row['icon_url'],
            'remark' => (string) $row['remark'],
            'announcement_enabled' => (bool) $row['announcement_enabled'],
            'update_enabled' => (bool) $row['update_enabled'],
            'stats_enabled' => (bool) $row['stats_enabled'],
            'created_at' => (string) $row['created_at'],
            'updated_at' => (string) $row['updated_at'],
        ];
    }

    private function announcementPayload(array $row): array
    {
        return [
            'id' => (int) $row['id'],
            'app_id' => (int) $row['app_id'],
            'bundle_id' => (string) ($row['bundle_id'] ?? ''),
            'app_name' => (string) ($row['app_name'] ?? ''),
            'title' => (string) $row['title'],
            'content' => (string) $row['content'],
            'mode' => (string) $row['mode'],
            'smart_reminder' => (bool) $row['smart_reminder'],
            'cancelable' => (bool) $row['cancelable'],
            'theme_color' => (string) $row['theme_color'],
            'confirm_text' => (string) $row['confirm_text'],
            'confirm_action' => (string) $row['confirm_action'],
            'confirm_url' => (string) $row['confirm_url'],
            'cancel_text' => (string) $row['cancel_text'],
            'cancel_action' => (string) $row['cancel_action'],
            'cancel_url' => (string) $row['cancel_url'],
            'extra_text' => (string) $row['extra_text'],
            'extra_action' => (string) $row['extra_action'],
            'extra_url' => (string) $row['extra_url'],
            'enabled' => (bool) $row['enabled'],
            'created_at' => (string) $row['created_at'],
            'updated_at' => (string) $row['updated_at'],
        ];
    }

    private function updatePayload(array $row): array
    {
        return [
            'id' => (int) $row['id'],
            'app_id' => (int) $row['app_id'],
            'bundle_id' => (string) ($row['bundle_id'] ?? ''),
            'app_name' => (string) ($row['app_name'] ?? ''),
            'title' => (string) $row['title'],
            'content' => (string) $row['content'],
            'version' => (string) $row['version'],
            'build' => (string) $row['build'],
            'download_url' => (string) $row['download_url'],
            'force_update' => (bool) $row['force_update'],
            'cancelable' => (bool) $row['cancelable'],
            'confirm_text' => (string) $row['confirm_text'],
            'confirm_action' => (string) $row['confirm_action'],
            'confirm_url' => (string) $row['confirm_url'],
            'cancel_text' => (string) $row['cancel_text'],
            'cancel_action' => (string) $row['cancel_action'],
            'cancel_url' => (string) $row['cancel_url'],
            'extra_text' => (string) $row['extra_text'],
            'extra_action' => (string) $row['extra_action'],
            'extra_url' => (string) $row['extra_url'],
            'enabled' => (bool) $row['enabled'],
            'created_at' => (string) $row['created_at'],
            'updated_at' => (string) $row['updated_at'],
        ];
    }

    private function pickApp(): array
    {
        $bundleId = Request::str('bundle_id', '', 190);
        if ($bundleId === '' || !preg_match('/^[A-Za-z0-9._-]+$/', $bundleId)) {
            Response::fail('Bundle ID 格式不正确', 422, 422);
        }
        $name = Request::str('name', '', 150);
        if ($name === '') {
            $name = $bundleId;
        }
        return [
            'bundle_id' => $bundleId,
            'name' => $name,
            'version' => Request::str('version', '', 32),
            'build' => Request::str('build', '', 32),
            'channel' => Request::str('channel', 'default', 64) ?: 'default',
            'icon_url' => Request::str('icon_url', '', 500),
            'remark' => Request::str('remark', '', 255),
            'announcement_enabled' => Request::bool('announcement_enabled') ? 1 : 0,
            'update_enabled' => Request::bool('update_enabled') ? 1 : 0,
            'stats_enabled' => Request::bool('stats_enabled', true) ? 1 : 0,
        ];
    }

    private function pickChannel(): array
    {
        $slug = Request::str('slug', '', 64);
        $name = Request::str('name', '', 100);
        if (!preg_match('/^[a-zA-Z0-9_-]{2,64}$/', $slug)) {
            Response::fail('渠道标识仅支持字母、数字、下划线、短横线（2-64 位）', 422, 422);
        }
        if ($name === '') {
            Response::fail('请填写渠道名称', 422, 422);
        }
        return [$slug, $name, Request::bool('enabled', true) ? 1 : 0];
    }

    private function pickAnnouncement(): array
    {
        $appId = Request::int('app_id', 0);
        if ($appId <= 0 || !Db::row('SELECT id FROM apps WHERE id = ?', [$appId])) {
            Response::fail('请选择有效的应用', 422, 422);
        }
        $mode = Request::str('mode', 'ios');
        if (!in_array($mode, self::MODES, true)) {
            Response::fail('显示模式不正确', 422, 422);
        }
        $data = [
            'app_id' => $appId,
            'title' => Request::str('title', '', 200),
            'content' => Request::str('content'),
            'mode' => $mode,
            'smart_reminder' => Request::bool('smart_reminder') ? 1 : 0,
            'cancelable' => Request::bool('cancelable', true) ? 1 : 0,
            'theme_color' => $this->pickColor((string) Request::input('theme_color', '#008577')),
            'enabled' => Request::bool('enabled', true) ? 1 : 0,
        ];
        $data += $this->pickButtons();
        if ($data['title'] === '') {
            Response::fail('请填写公告标题', 422, 422);
        }
        return $data;
    }

    private function pickUpdate(): array
    {
        $appId = Request::int('app_id', 0);
        if ($appId <= 0 || !Db::row('SELECT id FROM apps WHERE id = ?', [$appId])) {
            Response::fail('请选择有效的应用', 422, 422);
        }
        $downloadUrl = Request::str('download_url', '', 500);
        if (!valid_url($downloadUrl)) {
            Response::fail('下载链接必须是合法的 http(s) 地址', 422, 422);
        }
        $data = [
            'app_id' => $appId,
            'title' => Request::str('title', '', 200),
            'content' => Request::str('content'),
            'version' => Request::str('version', '', 32),
            'build' => Request::str('build', '', 32),
            'download_url' => $downloadUrl,
            'force_update' => Request::bool('force_update') ? 1 : 0,
            'cancelable' => Request::bool('cancelable', true) ? 1 : 0,
            'enabled' => Request::bool('enabled', true) ? 1 : 0,
        ];
        $data += $this->pickButtons('立即更新');
        if ($data['title'] === '') {
            Response::fail('请填写升级标题', 422, 422);
        }
        return $data;
    }

    /**
     * 确认 / 取消 / 额外按钮通用字段
     */
    private function pickButtons(string $defaultConfirmText = ''): array
    {
        $out = [];
        foreach (['confirm', 'cancel', 'extra'] as $slot) {
            $text = Request::str($slot . '_text', $slot === 'confirm' ? $defaultConfirmText : '', 60);
            $action = Request::str($slot . '_action', $slot === 'confirm' ? 'close' : 'none');
            $url = Request::str($slot . '_url', '', 500);
            if (!in_array($action, self::ACTIONS, true)) {
                $action = 'none';
            }
            if ($action === 'open_url' && !valid_url($url)) {
                Response::fail('按钮“' . ($text !== '' ? $text : $slot) . '”的跳转链接必须是合法的 http(s) 地址', 422, 422);
            }
            if ($text === '') {
                $action = 'none';
                $url = '';
            }
            if ($action !== 'open_url') {
                $url = '';
            }
            $out[$slot . '_text'] = $text;
            $out[$slot . '_action'] = $action;
            $out[$slot . '_url'] = $url;
        }
        return $out;
    }

    private function pickColor(string $color): string
    {
        return preg_match('/^#[0-9A-Fa-f]{6}$/', $color) ? strtoupper($color) : '#008577';
    }

    private function pickChangelog(): array
    {
        $version = Request::str('version', '', 32);
        $title = Request::str('title', '', 200);
        if ($version === '' || $title === '') {
            Response::fail('版本号和标题不能为空', 422, 422);
        }
        $format = Request::str('content_format', 'markdown');
        if (!in_array($format, self::CONTENT_FORMATS, true)) {
            Response::fail('正文格式不正确', 422, 422);
        }
        $status = Request::str('status', 'published');
        if (!in_array($status, self::PUBLISH_STATUS, true)) {
            $status = 'hidden';
        }
        $releasedAt = Request::str('released_at', date('Y-m-d'));
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $releasedAt)) {
            $releasedAt = date('Y-m-d');
        }
        return [
            'version' => $version,
            'title' => $title,
            'summary' => Request::str('summary', '', 500),
            'content' => Request::str('content'),
            'content_format' => $format,
            'cover_url' => Request::str('cover_url', '', 500),
            'released_at' => $releasedAt,
            'pinned' => Request::bool('pinned') ? 1 : 0,
            'status' => $status,
        ];
    }

    private function pickHelp(): array
    {
        $title = Request::str('title', '', 200);
        if ($title === '') {
            Response::fail('标题不能为空', 422, 422);
        }
        $format = Request::str('content_format', 'markdown');
        if (!in_array($format, self::CONTENT_FORMATS, true)) {
            Response::fail('正文格式不正确', 422, 422);
        }
        $status = Request::str('status', 'published');
        if (!in_array($status, self::PUBLISH_STATUS, true)) {
            $status = 'hidden';
        }
        return [
            'title' => $title,
            'category' => Request::str('category', '通用', 64),
            'content' => Request::str('content'),
            'content_format' => $format,
            'sort_order' => Request::int('sort_order', 0),
            'status' => $status,
        ];
    }
}
