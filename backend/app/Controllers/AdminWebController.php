<?php
declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Csrf;
use App\Core\Db;
use App\Core\Logger;
use App\Core\RateLimit;
use App\Core\Response;
use App\Core\Settings;
use App\Services\Epay;
use App\Services\Mailer;

/**
 * 管理后台 Web 界面（/ioccoi），服务端渲染，配置驱动 CRUD。
 */
final class AdminWebController
{
    private const ACTIONS = ['none' => '无操作', 'close' => '关闭', 'open_url' => '跳转浏览器', 'copy' => '复制'];
    private const MODES = ['toast' => 'Toast 提示', 'system' => '系统对话框', 'beautified' => '美化版对话框', 'ios' => 'iOS 风格对话框', 'browser' => '浏览器对话框', 'html' => 'HTML 对话框'];
    private const ACTIONS_UI = ['none' => '无操作', 'close' => '关闭', 'open_url' => '跳转浏览器', 'copy' => '复制'];

    /** @var array<string,mixed> */
    private array $admin = [];

    public function handle(string $path): void
    {
        Csrf::startSession();
        $segments = explode('/', trim(substr($path, strlen('/ioccoi')), '/'));
        $page = $segments[0] ?? '';

        if ($page === 'login') {
            $this->loginPage();
            return;
        }
        if ($page === 'logout') {
            $this->logout();
            return;
        }
        $this->admin = Auth::requireAdminWeb();

        switch ($page) {
            case '':
                $this->dashboardPage();
                return;
            case 'apps':
            case 'channels':
            case 'announcements':
            case 'updates':
            case 'changelogs':
            case 'help':
                $this->resourcePage($page);
                return;
            case 'users':
                $this->usersPage();
                return;
            case 'stats':
                $this->statsPage();
                return;
            case 'events':
                $this->eventsPage();
                return;
            case 'feedbacks':
                $this->feedbacksPage($segments[1] ?? null);
                return;
            case 'orders':
                $this->ordersPage();
                return;
            case 'email':
                $this->emailPage();
                return;
            case 'epay':
                $this->epayPage();
                return;
            case 'settings':
                $this->settingsPage();
                return;
            case 'logs':
                $this->logsPage();
                return;
            default:
                $this->render('404', ['title' => '页面不存在'], 'layout');
        }
    }

    // ---------------------------------------------------------------- 登录 / 退出

    private function loginPage(): void
    {
        if (Auth::adminFromRequest()) {
            Response::redirect('/ioccoi');
        }
        $error = null;
        if ($_SERVER['REQUEST_METHOD'] === 'POST') {
            if (!Csrf::verify()) {
                $error = 'CSRF 校验失败，请刷新页面后重试';
            } elseif (!RateLimit::attempt('adminlogin:ip:' . client_ip(), 5, 900)) {
                $error = '登录尝试过于频繁，请 15 分钟后再试';
            } else {
                $account = trim((string) ($_POST['username'] ?? ''));
                $password = (string) ($_POST['password'] ?? '');
                $admin = Db::row('SELECT * FROM admins WHERE username = ? OR email = ? LIMIT 1', [$account, $account]);
                if (!$admin || !verify_password($password, (string) $admin['password_hash'])) {
                    $error = '用户名或密码错误';
                } else {
                    Auth::issueAdminSession((int) $admin['id'], client_ip(), (string) ($_SERVER['HTTP_USER_AGENT'] ?? ''));
                    Db::exec('UPDATE admins SET last_login_at = ? WHERE id = ?', [now(), $admin['id']]);
                    Logger::admin((int) $admin['id'], '登录', '管理员登录成功');
                    Response::redirect('/ioccoi');
                }
            }
        }
        $this->render('login', ['title' => '管理员登录', 'error' => $error], 'blank');
    }

    private function logout(): void
    {
        $token = Auth::adminTokenFromRequest();
        if ($token !== null) {
            Auth::revokeAdminToken($token);
        }
        setcookie(Auth::ADMIN_COOKIE, '', ['expires' => time() - 3600, 'path' => '/', 'httponly' => true, 'samesite' => 'Lax']);
        Response::redirect('/ioccoi/login');
    }

    // ---------------------------------------------------------------- 仪表盘

    private function dashboardPage(): void
    {
        $today = date('Y-m-d');
        $stats = [
            'apps' => (int) Db::value('SELECT COUNT(*) FROM apps'),
            'users' => (int) Db::value('SELECT COUNT(*) FROM users'),
            'devices_today' => (int) Db::value('SELECT COUNT(*) FROM devices WHERE stat_date = ?', [$today]),
            'pending_feedbacks' => (int) Db::value("SELECT COUNT(*) FROM feedbacks WHERE status IN ('pending','processing')"),
            'revenue' => number_format((float) Db::value("SELECT COALESCE(SUM(amount),0) FROM support_orders WHERE status = 'paid'"), 2, '.', ''),
            'paid_orders' => (int) Db::value("SELECT COUNT(*) FROM support_orders WHERE status = 'paid'"),
        ];
        $trend = [];
        for ($i = 6; $i >= 0; $i--) {
            $date = date('Y-m-d', strtotime("-{$i} day"));
            $trend[] = ['date' => $date, 'count' => (int) Db::value('SELECT COUNT(*) FROM devices WHERE stat_date = ?', [$date])];
        }
        $recentApps = Db::rows(
            'SELECT a.*, COALESCE(d.cnt,0) AS today_users FROM apps a
             LEFT JOIN (SELECT app_id, COUNT(*) cnt FROM devices WHERE stat_date = ? GROUP BY app_id) d ON d.app_id = a.id
             ORDER BY today_users DESC, a.id DESC LIMIT 8',
            [$today]
        );
        $recentFeedback = Db::rows(
            'SELECT f.*, u.email AS user_email FROM feedbacks f LEFT JOIN users u ON u.id = f.user_id ORDER BY f.id DESC LIMIT 5'
        );
        $this->render('dashboard', [
            'title' => '仪表盘',
            'stats' => $stats,
            'trend' => $trend,
            'recentApps' => $recentApps,
            'recentFeedback' => $recentFeedback,
        ], 'layout');
    }

    // ---------------------------------------------------------------- 配置驱动 CRUD

    private function resourcePage(string $name): void
    {
        $config = $this->resourceConfig($name);
        if ($config === null) {
            $this->render('404', ['title' => '页面不存在'], 'layout');
            return;
        }
        $method = $_SERVER['REQUEST_METHOD'];
        if ($method === 'POST') {
            if (!Csrf::verify()) {
                $this->flash('error', 'CSRF 校验失败，请重试');
                Response::redirect('/ioccoi/' . $name);
            }
            $action = (string) ($_POST['action'] ?? 'save');
            if ($action === 'delete') {
                $this->deleteResource($name, (int) ($_POST['id'] ?? 0));
                $this->flash('success', '已删除');
            } else {
                $this->saveResource($name, $config);
            }
            Response::redirect('/ioccoi/' . $name);
        }

        $editRow = null;
        if (!empty($_GET['edit'])) {
            $editRow = Db::row('SELECT * FROM `' . $config['table'] . '` WHERE id = ?', [(int) $_GET['edit']]);
        }
        $rows = Db::rows('SELECT * FROM `' . $config['table'] . '` ORDER BY ' . $config['order'] . ' LIMIT 300');
        if (!empty($config['join_apps'])) {
            $rows = Db::rows(
                'SELECT t.*, a.bundle_id AS _bundle_id, a.name AS _app_name FROM `' . $config['table'] . '` t
                 LEFT JOIN apps a ON a.id = t.app_id ORDER BY ' . str_replace('id', 't.id', $config['order']) . ' LIMIT 300'
            );
        }
        $this->render('crud', [
            'title' => $config['title'],
            'page' => $name,
            'config' => $config,
            'rows' => $rows,
            'editRow' => $editRow,
            'apps' => Db::rows('SELECT id, bundle_id, name FROM apps ORDER BY id DESC LIMIT 500'),
        ], 'layout');
    }

    private function saveResource(string $name, array $config): void
    {
        $id = (int) ($_POST['id'] ?? 0);
        $data = [];
        foreach ($config['fields'] as $field) {
            $key = $field['name'];
            $type = $field['type'] ?? 'text';
            if ($type === 'checkbox') {
                $data[$key] = isset($_POST[$key]) ? 1 : 0;
                continue;
            }
            $value = trim((string) ($_POST[$key] ?? ''));
            if ($type === 'number') {
                $data[$key] = (int) $value;
                continue;
            }
            if (!empty($field['required']) && $value === '') {
                $this->flash('error', '请填写“' . $field['label'] . '”');
                Response::redirect('/ioccoi/' . $name);
            }
            $validate = $field['validate'] ?? '';
            if ($value !== '' && $validate === 'url' && !valid_url($value)) {
                $this->flash('error', '“' . $field['label'] . '”必须是合法的 http(s) 地址');
                Response::redirect('/ioccoi/' . $name);
            }
            if ($value !== '' && $validate === 'bundle' && !preg_match('/^[A-Za-z0-9._-]+$/', $value)) {
                $this->flash('error', 'Bundle ID 格式不正确');
                Response::redirect('/ioccoi/' . $name);
            }
            if ($value !== '' && $validate === 'hexcolor' && !preg_match('/^#[0-9A-Fa-f]{6}$/', $value)) {
                $this->flash('error', '颜色需为 #RRGGBB 格式');
                Response::redirect('/ioccoi/' . $name);
            }
            if ($value !== '' && $validate === 'slug' && !preg_match('/^[a-zA-Z0-9_-]{2,64}$/', $value)) {
                $this->flash('error', '标识仅支持字母、数字、下划线、短横线（2-64 位）');
                Response::redirect('/ioccoi/' . $name);
            }
            $data[$key] = $value;
        }
        // 公告/升级按钮联动：文字为空时动作置空；动作非跳转时链接置空
        foreach (['confirm', 'cancel', 'extra'] as $slot) {
            if (isset($data[$slot . '_text']) && $data[$slot . '_text'] === '') {
                $data[$slot . '_action'] = 'none';
                $data[$slot . '_url'] = '';
            }
            if (isset($data[$slot . '_action']) && $data[$slot . '_action'] !== 'open_url') {
                $data[$slot . '_url'] = '';
            }
            if (isset($data[$slot . '_action']) && $data[$slot . '_action'] === 'open_url' && empty($data[$slot . '_url'])) {
                $this->flash('error', '按钮动作是“跳转浏览器”时必须填写跳转 URL');
                Response::redirect('/ioccoi/' . $name);
            }
        }
        if (isset($data['app_id']) && (int) $data['app_id'] <= 0) {
            $this->flash('error', '请选择应用');
            Response::redirect('/ioccoi/' . $name);
        }
        if ($name === 'channels' && !empty($data['slug'])) {
            $dup = Db::row('SELECT id FROM channels WHERE slug = ? AND id <> ?', [$data['slug'], $id]);
            if ($dup) {
                $this->flash('error', '渠道标识已存在');
                Response::redirect('/ioccoi/channels');
            }
        }
        if ($name === 'apps' && !empty($data['bundle_id'])) {
            $dup = Db::row('SELECT id FROM apps WHERE bundle_id = ? AND id <> ?', [$data['bundle_id'], $id]);
            if ($dup) {
                $this->flash('error', 'Bundle ID 已存在');
                Response::redirect('/ioccoi/apps');
            }
        }
        $now = now();
        try {
            if ($id > 0) {
                if (!Db::row('SELECT id FROM `' . $config['table'] . '` WHERE id = ?', [$id])) {
                    $this->flash('error', '记录不存在');
                    Response::redirect('/ioccoi/' . $name);
                }
                $data['updated_at'] = $now;
                $sets = implode(', ', array_map(static fn(string $k): string => "`{$k}` = ?", array_keys($data)));
                Db::exec("UPDATE `{$config['table']}` SET {$sets} WHERE id = ?", [...array_values($data), $id]);
                Logger::admin((int) $this->admin['id'], '更新' . $config['title'], '#' . $id);
                $this->flash('success', '已保存');
            } else {
                $data['created_at'] = $now;
                $data['updated_at'] = $now;
                $cols = implode(', ', array_map(static fn(string $k): string => "`{$k}`", array_keys($data)));
                $marks = implode(', ', array_fill(0, count($data), '?'));
                Db::insert("INSERT INTO `{$config['table']}` ({$cols}) VALUES ({$marks})", array_values($data));
                Logger::admin((int) $this->admin['id'], '新增' . $config['title'], '');
                $this->flash('success', '已创建');
            }
        } catch (\Throwable $e) {
            Logger::error('admin save failed: ' . $e->getMessage());
            $this->flash('error', '保存失败：' . $e->getMessage());
        }
    }

    private function deleteResource(string $name, int $id): void
    {
        $table = $this->resourceConfig($name)['table'] ?? null;
        if ($table === null || $id <= 0) {
            return;
        }
        if ($name === 'apps') {
            Db::exec('DELETE FROM announcements WHERE app_id = ?', [$id]);
            Db::exec('DELETE FROM app_updates WHERE app_id = ?', [$id]);
            Db::exec('DELETE FROM devices WHERE app_id = ?', [$id]);
            Db::exec('DELETE FROM events WHERE app_id = ?', [$id]);
        }
        Db::exec("DELETE FROM `{$table}` WHERE id = ?", [$id]);
        Logger::admin((int) $this->admin['id'], '删除' . $name, '#' . $id);
    }

    private function resourceConfig(string $name): ?array
    {
        $actionOptions = self::ACTIONS;
        $modeOptions = self::MODES;
        $formatOptions = ['markdown' => 'Markdown', 'html' => 'HTML'];
        $statusOptions = ['published' => '已发布', 'hidden' => '已隐藏'];

        $buttonFields = static function (string $defaultConfirm = ''): array {
            $fields = [];
            foreach (['confirm' => '确定按钮', 'cancel' => '取消按钮', 'extra' => '额外按钮'] as $slot => $label) {
                $fields[] = ['name' => $slot . '_text', 'label' => $label . '文字（留空则不显示）', 'type' => 'text', 'default' => $slot === 'confirm' ? $defaultConfirm : ''];
                $fields[] = ['name' => $slot . '_action', 'label' => $label . '动作', 'type' => 'select', 'options' => self::ACTIONS, 'default' => $slot === 'confirm' ? 'close' : 'none'];
                $fields[] = ['name' => $slot . '_url', 'label' => $label . '跳转 URL（动作为跳转浏览器时填写）', 'type' => 'text'];
            }
            return $fields;
        };

        switch ($name) {
            case 'apps':
                return [
                    'title' => '应用管理', 'table' => 'apps', 'order' => 'id DESC', 'singular' => '应用',
                    'columns' => [
                        ['key' => 'bundle_id', 'label' => 'Bundle ID', 'type' => 'code'],
                        ['key' => 'name', 'label' => '应用名'],
                        ['key' => 'version', 'label' => '版本'],
                        ['key' => 'channel', 'label' => '渠道'],
                        ['key' => 'announcement_enabled', 'label' => '公告', 'type' => 'badge'],
                        ['key' => 'update_enabled', 'label' => '升级', 'type' => 'badge'],
                    ],
                    'fields' => [
                        ['name' => 'bundle_id', 'label' => 'Bundle ID', 'type' => 'text', 'required' => true, 'validate' => 'bundle'],
                        ['name' => 'name', 'label' => '应用名', 'type' => 'text'],
                        ['name' => 'version', 'label' => '版本号', 'type' => 'text'],
                        ['name' => 'build', 'label' => 'Build', 'type' => 'text'],
                        ['name' => 'channel', 'label' => '渠道', 'type' => 'text', 'default' => 'default'],
                        ['name' => 'icon_url', 'label' => '图标 URL', 'type' => 'text', 'validate' => 'url'],
                        ['name' => 'remark', 'label' => '备注', 'type' => 'text'],
                        ['name' => 'announcement_enabled', 'label' => '启用远程公告', 'type' => 'checkbox'],
                        ['name' => 'update_enabled', 'label' => '启用应用升级', 'type' => 'checkbox'],
                        ['name' => 'stats_enabled', 'label' => '启用应用统计', 'type' => 'checkbox', 'default' => 1],
                    ],
                ];
            case 'channels':
                return [
                    'title' => '渠道管理', 'table' => 'channels', 'order' => 'id ASC', 'singular' => '渠道',
                    'columns' => [
                        ['key' => 'slug', 'label' => '渠道标识', 'type' => 'code'],
                        ['key' => 'name', 'label' => '名称'],
                        ['key' => 'enabled', 'label' => '启用', 'type' => 'badge'],
                    ],
                    'fields' => [
                        ['name' => 'slug', 'label' => '渠道标识', 'type' => 'text', 'required' => true, 'validate' => 'slug'],
                        ['name' => 'name', 'label' => '渠道名称', 'type' => 'text', 'required' => true],
                        ['name' => 'enabled', 'label' => '启用', 'type' => 'checkbox', 'default' => 1],
                    ],
                ];
            case 'announcements':
                return [
                    'title' => '远程公告管理', 'table' => 'announcements', 'order' => 'id DESC', 'singular' => '公告', 'join_apps' => true,
                    'columns' => [
                        ['key' => '_bundle_id', 'label' => '应用', 'type' => 'code'],
                        ['key' => 'title', 'label' => '标题'],
                        ['key' => 'mode', 'label' => '模式'],
                        ['key' => 'enabled', 'label' => '启用', 'type' => 'badge'],
                        ['key' => 'updated_at', 'label' => '更新时间'],
                    ],
                    'fields' => array_merge([
                        ['name' => 'app_id', 'label' => '所属应用', 'type' => 'select_app', 'required' => true],
                        ['name' => 'title', 'label' => '标题', 'type' => 'text', 'required' => true],
                        ['name' => 'content', 'label' => '内容（HTML 模式支持白名单 HTML）', 'type' => 'textarea'],
                        ['name' => 'mode', 'label' => '显示模式', 'type' => 'select', 'options' => $modeOptions, 'default' => 'ios'],
                        ['name' => 'theme_color', 'label' => '主题颜色', 'type' => 'color', 'default' => '#008577', 'validate' => 'hexcolor'],
                        ['name' => 'smart_reminder', 'label' => '智能提醒（内容变化才展示）', 'type' => 'checkbox', 'default' => 1],
                        ['name' => 'cancelable', 'label' => '点击空白处可取消', 'type' => 'checkbox', 'default' => 1],
                        ['name' => 'enabled', 'label' => '启用公告', 'type' => 'checkbox', 'default' => 1],
                    ], $buttonFields()),
                ];
            case 'updates':
                return [
                    'title' => '应用升级管理', 'table' => 'app_updates', 'order' => 'id DESC', 'singular' => '升级配置', 'join_apps' => true,
                    'columns' => [
                        ['key' => '_bundle_id', 'label' => '应用', 'type' => 'code'],
                        ['key' => 'title', 'label' => '标题'],
                        ['key' => 'version', 'label' => '版本'],
                        ['key' => 'force_update', 'label' => '强制', 'type' => 'badge'],
                        ['key' => 'enabled', 'label' => '启用', 'type' => 'badge'],
                    ],
                    'fields' => array_merge([
                        ['name' => 'app_id', 'label' => '所属应用', 'type' => 'select_app', 'required' => true],
                        ['name' => 'title', 'label' => '标题', 'type' => 'text', 'required' => true],
                        ['name' => 'content', 'label' => '更新内容', 'type' => 'textarea'],
                        ['name' => 'version', 'label' => '新版本号', 'type' => 'text'],
                        ['name' => 'build', 'label' => '新 Build', 'type' => 'text'],
                        ['name' => 'download_url', 'label' => '下载链接', 'type' => 'text', 'required' => true, 'validate' => 'url'],
                        ['name' => 'force_update', 'label' => '强制更新', 'type' => 'checkbox'],
                        ['name' => 'cancelable', 'label' => '点击空白处可取消', 'type' => 'checkbox', 'default' => 1],
                        ['name' => 'enabled', 'label' => '启用升级', 'type' => 'checkbox', 'default' => 1],
                    ], $buttonFields('立即更新')),
                ];
            case 'changelogs':
                return [
                    'title' => '更新日志管理', 'table' => 'changelogs', 'order' => 'pinned DESC, released_at DESC, id DESC', 'singular' => '更新日志',
                    'columns' => [
                        ['key' => 'version', 'label' => '版本'],
                        ['key' => 'title', 'label' => '标题'],
                        ['key' => 'released_at', 'label' => '发布日期'],
                        ['key' => 'pinned', 'label' => '置顶', 'type' => 'badge'],
                        ['key' => 'status', 'label' => '状态', 'type' => 'badge'],
                    ],
                    'fields' => [
                        ['name' => 'version', 'label' => '版本号', 'type' => 'text', 'required' => true],
                        ['name' => 'title', 'label' => '标题', 'type' => 'text', 'required' => true],
                        ['name' => 'summary', 'label' => '摘要', 'type' => 'text'],
                        ['name' => 'content', 'label' => '正文', 'type' => 'textarea'],
                        ['name' => 'content_format', 'label' => '正文格式', 'type' => 'select', 'options' => $formatOptions, 'default' => 'markdown'],
                        ['name' => 'cover_url', 'label' => '封面图 URL', 'type' => 'text', 'validate' => 'url'],
                        ['name' => 'released_at', 'label' => '发布日期', 'type' => 'date', 'default' => date('Y-m-d')],
                        ['name' => 'pinned', 'label' => '置顶', 'type' => 'checkbox'],
                        ['name' => 'status', 'label' => '状态', 'type' => 'select', 'options' => $statusOptions, 'default' => 'published'],
                    ],
                ];
            case 'help':
                return [
                    'title' => '使用说明管理', 'table' => 'help_docs', 'order' => 'sort_order ASC, id ASC', 'singular' => '使用说明',
                    'columns' => [
                        ['key' => 'title', 'label' => '标题'],
                        ['key' => 'category', 'label' => '分类'],
                        ['key' => 'sort_order', 'label' => '排序'],
                        ['key' => 'status', 'label' => '状态', 'type' => 'badge'],
                    ],
                    'fields' => [
                        ['name' => 'title', 'label' => '标题', 'type' => 'text', 'required' => true],
                        ['name' => 'category', 'label' => '分类', 'type' => 'text', 'default' => '通用'],
                        ['name' => 'content', 'label' => '正文', 'type' => 'textarea'],
                        ['name' => 'content_format', 'label' => '正文格式', 'type' => 'select', 'options' => $formatOptions, 'default' => 'markdown'],
                        ['name' => 'sort_order', 'label' => '排序（越小越靠前）', 'type' => 'number', 'default' => 0],
                        ['name' => 'status', 'label' => '状态', 'type' => 'select', 'options' => $statusOptions, 'default' => 'published'],
                    ],
                ];
        }
        return null;
    }

    // ---------------------------------------------------------------- 用户 / 统计 / 事件

    private function usersPage(): void
    {
        if ($_SERVER['REQUEST_METHOD'] === 'POST') {
            if (!Csrf::verify()) {
                $this->flash('error', 'CSRF 校验失败');
                Response::redirect('/ioccoi/users');
            }
            $id = (int) ($_POST['id'] ?? 0);
            $status = (string) ($_POST['status'] ?? 'active');
            if (in_array($status, ['active', 'disabled'], true) && $id > 0) {
                Db::exec('UPDATE users SET status = ? WHERE id = ?', [$status, $id]);
                if ($status === 'disabled') {
                    Db::exec('DELETE FROM user_tokens WHERE user_id = ?', [$id]);
                }
                Logger::admin((int) $this->admin['id'], '修改用户状态', '#' . $id . ' -> ' . $status);
                $this->flash('success', '用户状态已更新');
            }
            Response::redirect('/ioccoi/users');
        }
        $q = trim((string) ($_GET['q'] ?? ''));
        $sql = 'SELECT id, email, nickname, status, created_at, last_login_at FROM users';
        $params = [];
        if ($q !== '') {
            $sql .= ' WHERE email LIKE ? OR nickname LIKE ?';
            array_push($params, '%' . $q . '%', '%' . $q . '%');
        }
        $sql .= ' ORDER BY id DESC LIMIT 200';
        $this->render('list', [
            'title' => '用户管理',
            'columns' => [
                ['key' => 'id', 'label' => 'ID'],
                ['key' => 'email', 'label' => '邮箱'],
                ['key' => 'nickname', 'label' => '昵称'],
                ['key' => 'status', 'label' => '状态', 'type' => 'badge'],
                ['key' => 'created_at', 'label' => '注册时间'],
                ['key' => 'last_login_at', 'label' => '最后登录'],
            ],
            'rows' => Db::rows($sql, $params),
            'search' => $q,
            'rowAction' => static function (array $row): string {
                $next = $row['status'] === 'active' ? 'disabled' : 'active';
                $label = $row['status'] === 'active' ? '禁用' : '启用';
                return '<form method="post" class="inline">' . Csrf::field()
                    . '<input type="hidden" name="id" value="' . (int) $row['id'] . '">'
                    . '<input type="hidden" name="status" value="' . $next . '">'
                    . '<button class="btn small ' . ($next === 'disabled' ? 'danger' : '') . '" type="submit">' . $label . '</button></form>';
            },
        ], 'layout');
    }

    private function statsPage(): void
    {
        $q = trim((string) ($_GET['q'] ?? ''));
        $today = date('Y-m-d');
        $sql = 'SELECT a.*, COALESCE(d.cnt, 0) AS today_users, COALESCE(t.total, 0) AS total_devices
                FROM apps a
                LEFT JOIN (SELECT app_id, COUNT(*) cnt FROM devices WHERE stat_date = ? GROUP BY app_id) d ON d.app_id = a.id
                LEFT JOIN (SELECT app_id, COUNT(DISTINCT device_id) total FROM devices GROUP BY app_id) t ON t.app_id = a.id';
        $params = [$today];
        if ($q !== '') {
            $sql .= ' WHERE a.name LIKE ? OR a.bundle_id LIKE ? OR a.remark LIKE ?';
            array_push($params, '%' . $q . '%', '%' . $q . '%', '%' . $q . '%');
        }
        $sql .= ' ORDER BY today_users DESC, a.id DESC LIMIT 200';
        $this->render('stats', [
            'title' => '应用统计',
            'rows' => Db::rows($sql, $params),
            'search' => $q,
            'date' => $today,
        ], 'layout');
    }

    private function eventsPage(): void
    {
        $this->render('list', [
            'title' => '事件记录',
            'columns' => [
                ['key' => 'id', 'label' => 'ID'],
                ['key' => 'bundle_id', 'label' => '应用', 'type' => 'code'],
                ['key' => 'event_type', 'label' => '事件'],
                ['key' => 'device_id', 'label' => '设备'],
                ['key' => 'payload', 'label' => '内容'],
                ['key' => 'created_at', 'label' => '时间'],
            ],
            'rows' => Db::rows(
                'SELECT e.*, a.bundle_id FROM events e LEFT JOIN apps a ON a.id = e.app_id ORDER BY e.id DESC LIMIT 200'
            ),
            'search' => '',
        ], 'layout');
    }

    // ---------------------------------------------------------------- 反馈

    private function feedbacksPage(?string $id): void
    {
        if ($id !== null && $id !== '') {
            $this->feedbackDetailPage((int) $id);
            return;
        }
        $status = (string) ($_GET['status'] ?? '');
        $sql = 'SELECT f.*, u.email AS user_email,
                (SELECT COUNT(*) FROM feedback_replies r WHERE r.feedback_id = f.id) AS reply_count
                FROM feedbacks f LEFT JOIN users u ON u.id = f.user_id';
        $params = [];
        if (in_array($status, ['pending', 'processing', 'replied', 'closed'], true)) {
            $sql .= ' WHERE f.status = ?';
            $params[] = $status;
        }
        $sql .= ' ORDER BY f.id DESC LIMIT 200';
        $this->render('feedbacks', [
            'title' => '问题反馈',
            'rows' => Db::rows($sql, $params),
            'status' => $status,
        ], 'layout');
    }

    private function feedbackDetailPage(int $id): void
    {
        $feedback = Db::row(
            'SELECT f.*, u.email AS user_email FROM feedbacks f LEFT JOIN users u ON u.id = f.user_id WHERE f.id = ?',
            [$id]
        );
        if (!$feedback) {
            $this->flash('error', '反馈不存在');
            Response::redirect('/ioccoi/feedbacks');
        }
        if ($_SERVER['REQUEST_METHOD'] === 'POST') {
            if (!Csrf::verify()) {
                $this->flash('error', 'CSRF 校验失败');
                Response::redirect('/ioccoi/feedbacks/' . $id);
            }
            $action = (string) ($_POST['action'] ?? '');
            if ($action === 'reply') {
                $content = trim((string) ($_POST['content'] ?? ''));
                if ($content === '' || mb_strlen($content) > 2000) {
                    $this->flash('error', '回复内容需为 1-2000 字');
                } else {
                    Db::insert(
                        'INSERT INTO feedback_replies (feedback_id, admin_id, content, created_at) VALUES (?, ?, ?, ?)',
                        [$id, $this->admin['id'], $content, now()]
                    );
                    Db::exec("UPDATE feedbacks SET status = 'replied', updated_at = ? WHERE id = ?", [now(), $id]);
                    Logger::admin((int) $this->admin['id'], '回复反馈', '#' . $id);
                    $this->flash('success', '回复已发送');
                }
            } elseif ($action === 'status') {
                $status = (string) ($_POST['status'] ?? '');
                if (in_array($status, ['pending', 'processing', 'replied', 'closed'], true)) {
                    Db::exec('UPDATE feedbacks SET status = ?, updated_at = ? WHERE id = ?', [$status, now(), $id]);
                    $this->flash('success', '状态已更新');
                }
            }
            Response::redirect('/ioccoi/feedbacks/' . $id);
        }
        $feedback['images'] = Db::rows('SELECT * FROM feedback_images WHERE feedback_id = ? ORDER BY id ASC', [$id]);
        $feedback['replies'] = Db::rows(
            'SELECT r.*, a.username AS admin_name FROM feedback_replies r LEFT JOIN admins a ON a.id = r.admin_id WHERE r.feedback_id = ? ORDER BY r.id ASC',
            [$id]
        );
        $this->render('feedback_detail', ['title' => '反馈详情', 'feedback' => $feedback], 'layout');
    }

    // ---------------------------------------------------------------- 订单

    private function ordersPage(): void
    {
        $this->render('list', [
            'title' => '易支付订单',
            'columns' => [
                ['key' => 'order_no', 'label' => '订单号', 'type' => 'code'],
                ['key' => 'user_email', 'label' => '用户'],
                ['key' => 'amount', 'label' => '金额'],
                ['key' => 'pay_type', 'label' => '方式'],
                ['key' => 'status', 'label' => '状态', 'type' => 'badge'],
                ['key' => 'epay_trade_no', 'label' => '易支付交易号'],
                ['key' => 'created_at', 'label' => '创建时间'],
                ['key' => 'paid_at', 'label' => '支付时间'],
            ],
            'rows' => Db::rows(
                'SELECT o.*, u.email AS user_email FROM support_orders o LEFT JOIN users u ON u.id = o.user_id ORDER BY o.id DESC LIMIT 200'
            ),
            'search' => '',
        ], 'layout');
    }

    // ---------------------------------------------------------------- 设置页

    private function emailPage(): void
    {
        if ($_SERVER['REQUEST_METHOD'] === 'POST') {
            if (!Csrf::verify()) {
                $this->flash('error', 'CSRF 校验失败');
                Response::redirect('/ioccoi/email');
            }
            $action = (string) ($_POST['action'] ?? 'save');
            if ($action === 'test') {
                $to = normalize_email((string) ($_POST['test_to'] ?? ''));
                if (!valid_email($to)) {
                    $this->flash('error', '测试收件邮箱格式不正确');
                } elseif (!Mailer::configured()) {
                    $this->flash('error', '请先启用并保存邮件配置');
                } elseif (Mailer::send($to, '星云云控 测试邮件', '<p>这是一封来自星云云控后台的测试邮件。</p>')) {
                    $this->flash('success', '测试邮件已发送至 ' . $to);
                } else {
                    $this->flash('error', '测试邮件发送失败，请检查 SMTP 配置或日志');
                }
                Response::redirect('/ioccoi/email');
            }
            $values = [
                'mail_enabled' => isset($_POST['mail_enabled']) ? '1' : '0',
                'mail_driver' => in_array($_POST['mail_driver'] ?? '', ['smtp', 'log'], true) ? (string) $_POST['mail_driver'] : 'smtp',
                'mail_host' => trim((string) ($_POST['mail_host'] ?? '')),
                'mail_port' => (string) max(1, min(65535, (int) ($_POST['mail_port'] ?? 465))),
                'mail_user' => trim((string) ($_POST['mail_user'] ?? '')),
                'mail_secure' => in_array($_POST['mail_secure'] ?? '', ['ssl', 'tls', ''], true) ? (string) $_POST['mail_secure'] : 'ssl',
                'mail_from' => normalize_email((string) ($_POST['mail_from'] ?? '')),
                'mail_from_name' => trim((string) ($_POST['mail_from_name'] ?? '星云云控')),
            ];
            $pass = (string) ($_POST['mail_pass'] ?? '');
            if ($pass !== '') {
                $values['mail_pass'] = $pass;
            }
            Settings::setMany($values);
            Logger::admin((int) $this->admin['id'], '更新邮件设置', '');
            $this->flash('success', '邮件设置已保存');
            Response::redirect('/ioccoi/email');
        }
        $this->render('settings', [
            'title' => '邮件设置',
            'page' => 'email',
            'values' => [
                'mail_enabled' => Settings::bool('mail_enabled'),
                'mail_driver' => (string) Settings::get('mail_driver', 'smtp'),
                'mail_host' => (string) Settings::get('mail_host', ''),
                'mail_port' => (int) Settings::get('mail_port', 465),
                'mail_user' => (string) Settings::get('mail_user', ''),
                'mail_secure' => (string) Settings::get('mail_secure', 'ssl'),
                'mail_from' => (string) Settings::get('mail_from', ''),
                'mail_from_name' => (string) Settings::get('mail_from_name', '星云云控'),
                'mail_pass_set' => (string) Settings::get('mail_pass', '') !== '',
            ],
        ], 'layout');
    }

    private function epayPage(): void
    {
        if ($_SERVER['REQUEST_METHOD'] === 'POST') {
            if (!Csrf::verify()) {
                $this->flash('error', 'CSRF 校验失败');
                Response::redirect('/ioccoi/epay');
            }
            $gateway = rtrim(trim((string) ($_POST['epay_gateway'] ?? '')), '/');
            if ($gateway !== '' && !valid_url($gateway)) {
                $this->flash('error', '易支付网关地址不正确');
                Response::redirect('/ioccoi/epay');
            }
            $channels = $_POST['epay_channels'] ?? [];
            $channels = is_array($channels) ? array_values(array_intersect(array_keys(Epay::PAY_TYPES), $channels)) : [];
            $values = [
                'epay_enabled' => isset($_POST['epay_enabled']) ? '1' : '0',
                'epay_gateway' => $gateway,
                'epay_pid' => trim((string) ($_POST['epay_pid'] ?? '')),
                'epay_channels' => implode(',', $channels),
                'epay_min_amount' => (string) max(0.01, min(100000, (float) ($_POST['epay_min_amount'] ?? 1))),
            ];
            $key = trim((string) ($_POST['epay_key'] ?? ''));
            if ($key !== '') {
                $values['epay_key'] = $key;
            }
            Settings::setMany($values);
            Logger::admin((int) $this->admin['id'], '更新易支付设置', '');
            $this->flash('success', '易支付设置已保存');
            Response::redirect('/ioccoi/epay');
        }
        $this->render('settings', [
            'title' => '易支付设置',
            'page' => 'epay',
            'values' => [
                'epay_enabled' => Settings::bool('epay_enabled'),
                'epay_gateway' => (string) Settings::get('epay_gateway', ''),
                'epay_pid' => (string) Settings::get('epay_pid', ''),
                'epay_key_set' => (string) Settings::get('epay_key', '') !== '',
                'epay_channels' => array_values(array_filter(explode(',', (string) Settings::get('epay_channels', 'alipay,wxpay,qqpay')))),
                'epay_min_amount' => (float) Settings::get('epay_min_amount', 1),
                'notify_url' => Epay::notifyUrl(),
                'return_url' => Epay::returnUrl(),
            ],
        ], 'layout');
    }

    private function settingsPage(): void
    {
        if ($_SERVER['REQUEST_METHOD'] === 'POST') {
            if (!Csrf::verify()) {
                $this->flash('error', 'CSRF 校验失败');
                Response::redirect('/ioccoi/settings');
            }
            $siteUrl = rtrim(trim((string) ($_POST['site_url'] ?? '')), '/');
            $apiUrl = rtrim(trim((string) ($_POST['api_url'] ?? '')), '/');
            $github = trim((string) ($_POST['github_url'] ?? ''));
            if (($siteUrl !== '' && !valid_url($siteUrl)) || ($apiUrl !== '' && !valid_url($apiUrl)) || ($github !== '' && !valid_url($github))) {
                $this->flash('error', '地址格式不正确，需以 http:// 或 https:// 开头');
                Response::redirect('/ioccoi/settings');
            }
            Settings::setMany([
                'site_name' => trim((string) ($_POST['site_name'] ?? '星云云控')),
                'site_url' => $siteUrl,
                'api_url' => $apiUrl,
                'register_enabled' => isset($_POST['register_enabled']) ? '1' : '0',
                'github_url' => $github,
                'copyright' => trim((string) ($_POST['copyright'] ?? '')),
            ]);
            Logger::admin((int) $this->admin['id'], '更新系统设置', '');
            $this->flash('success', '系统设置已保存');
            Response::redirect('/ioccoi/settings');
        }
        $this->render('settings', [
            'title' => '系统设置',
            'page' => 'settings',
            'values' => [
                'site_name' => (string) Settings::get('site_name', '星云云控'),
                'site_url' => (string) Settings::get('site_url', ''),
                'api_url' => (string) Settings::get('api_url', ''),
                'register_enabled' => Settings::bool('register_enabled', true),
                'github_url' => (string) Settings::get('github_url', ''),
                'copyright' => (string) Settings::get('copyright', '© 2026 星云云络（IOCC）科技 版权所有 · 星云云控'),
            ],
        ], 'layout');
    }

    private function logsPage(): void
    {
        $this->render('list', [
            'title' => '操作日志',
            'columns' => [
                ['key' => 'id', 'label' => 'ID'],
                ['key' => 'username', 'label' => '管理员'],
                ['key' => 'action', 'label' => '操作'],
                ['key' => 'detail', 'label' => '详情'],
                ['key' => 'ip', 'label' => 'IP'],
                ['key' => 'created_at', 'label' => '时间'],
            ],
            'rows' => Db::rows(
                'SELECT l.*, a.username FROM admin_logs l LEFT JOIN admins a ON a.id = l.admin_id ORDER BY l.id DESC LIMIT 200'
            ),
            'search' => '',
        ], 'layout');
    }

    // ---------------------------------------------------------------- 工具

    private function flash(string $type, string $text): void
    {
        $_SESSION['flash'] = ['type' => $type, 'text' => $text];
    }

    private function render(string $view, array $vars = [], string $layout = 'layout'): void
    {
        $flash = $_SESSION['flash'] ?? null;
        unset($_SESSION['flash']);
        $admin = $this->admin;
        $currentPage = $vars['page'] ?? (explode('/', trim(substr($_SERVER['REQUEST_URI'] ?? '', strlen('/ioccoi')), '/'))[0] ?? '');
        $title = $vars['title'] ?? '管理后台';
        extract($vars, EXTR_SKIP);
        ob_start();
        include BASE_PATH . '/views/admin/' . $view . '.php';
        $content = (string) ob_get_clean();
        include BASE_PATH . '/views/admin/' . $layout . '.php';
        exit;
    }
}
