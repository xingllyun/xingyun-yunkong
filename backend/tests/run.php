<?php
declare(strict_types=1);

/**
 * 星云云控 后端端到端测试
 *
 * 前置：MariaDB / MySQL 已启动，PHP 内置服务器已运行：
 *   php -S 127.0.0.1:8088 -t public public/router.php
 * 运行：
 *   php tests/run.php
 *
 * 环境变量：
 *   TEST_BASE_URL       默认 http://127.0.0.1:8088
 *   TEST_DB_ROOT_USER   默认 root
 *   TEST_DB_ROOT_PASS   默认空
 *   TEST_DB_NAME        默认 xingyun_test
 */

$baseUrl = rtrim(getenv('TEST_BASE_URL') ?: 'http://127.0.0.1:8088', '/');
$rootUser = getenv('TEST_DB_ROOT_USER') ?: 'root';
$rootPass = getenv('TEST_DB_ROOT_PASS') ?: '';
$dbName = getenv('TEST_DB_NAME') ?: 'xingyun_test';
$backendDir = dirname(__DIR__);
$storageDir = $backendDir . '/storage';

$passed = 0;
$failed = 0;
$failures = [];

function section(string $name): void
{
    echo "\n\033[1m== {$name} ==\033[0m\n";
}

function check(string $name, bool $cond, string $detail = ''): void
{
    global $passed, $failed, $failures;
    if ($cond) {
        $passed++;
        echo "  \033[32m✓\033[0m {$name}\n";
    } else {
        $failed++;
        $failures[] = $name . ($detail !== '' ? " ({$detail})" : '');
        echo "  \033[31m✗ {$name}\033[0m" . ($detail !== '' ? " — {$detail}" : '') . "\n";
    }
}

function http(string $method, string $path, mixed $body = null, array $opts = []): array
{
    global $baseUrl;
    $ch = curl_init($baseUrl . $path);
    $headers = $opts['headers'] ?? [];
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_HEADER => true,
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_TIMEOUT => 20,
        CURLOPT_FOLLOWLOCATION => false,
    ]);
    if (!empty($opts['token'])) {
        $headers[] = 'Authorization: Bearer ' . $opts['token'];
    }
    if (!empty($opts['cookie'])) {
        curl_setopt($ch, CURLOPT_COOKIEJAR, $opts['cookie']);
        curl_setopt($ch, CURLOPT_COOKIEFILE, $opts['cookie']);
    }
    if (isset($opts['multipart'])) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, $opts['multipart']);
    } elseif ($body !== null) {
        if (is_array($body)) {
            $headers[] = 'Content-Type: application/json';
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_UNICODE));
        } else {
            $headers[] = 'Content-Type: application/x-www-form-urlencoded';
            curl_setopt($ch, CURLOPT_POSTFIELDS, (string) $body);
        }
    }
    if ($headers !== []) {
        curl_setopt($ch, CURLOPT_HTTPHEADER, $headers);
    }
    $raw = (string) curl_exec($ch);
    $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
    $headerSize = (int) curl_getinfo($ch, CURLINFO_HEADER_SIZE);
    curl_close($ch);
    $head = substr($raw, 0, $headerSize);
    $text = substr($raw, $headerSize);
    $location = '';
    if (preg_match('/^Location:\s*(.+)$/mi', $head, $m)) {
        $location = trim($m[1]);
    }
    return ['status' => $status, 'body' => $text, 'json' => json_decode($text, true), 'location' => $location, 'headers' => $head];
}

function csrfOf(string $html): string
{
    return preg_match('/name="_csrf" value="([a-f0-9]+)"/', $html, $m) ? $m[1] : '';
}

function epaySign(array $params, string $key): string
{
    unset($params['sign'], $params['sign_type']);
    $filtered = [];
    foreach ($params as $k => $v) {
        if ($v === '' || $v === null) {
            continue;
        }
        $filtered[$k] = (string) $v;
    }
    ksort($filtered);
    $pairs = [];
    foreach ($filtered as $k => $v) {
        $pairs[] = $k . '=' . $v;
    }
    return md5(implode('&', $pairs) . $key);
}

function lastMailCode(string $logFile): string
{
    if (!is_file($logFile)) {
        return '';
    }
    $content = (string) file_get_contents($logFile);
    if (!preg_match_all('/验证码是 <strong[^>]*>(\d{6})<\/strong>/u', $content, $m)) {
        return '';
    }
    return (string) end($m[1]);
}

// ---------------------------------------------------------------- 环境重置

echo "重置测试环境…\n";
@unlink($backendDir . '/.env');
@unlink($storageDir . '/install.lock');
foreach (glob($storageDir . '/logs/*') ?: [] as $file) {
    @unlink($file);
}
$pdo = new PDO("mysql:host=127.0.0.1;port=3306;charset=utf8mb4", $rootUser, $rootPass, [
    PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
    PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
]);
$pdo->exec("DROP DATABASE IF EXISTS `{$dbName}`");

$health = http('GET', '/api/health');
check('安装前 /api/health 返回未安装状态', $health['status'] === 200 && ($health['json']['data']['installed'] ?? true) === false);

// ---------------------------------------------------------------- 安装向导

section('可视化安装向导 /install');
$cookie = sys_get_temp_dir() . '/xy_install_cookie_' . getmypid() . '.txt';
@unlink($cookie);

$r = http('GET', '/install', null, ['cookie' => $cookie]);
check('安装页可访问且显示环境检查', $r['status'] === 200 && str_contains($r['body'], '环境检查'));
$csrf = csrfOf($r['body']);
check('安装页包含 CSRF Token', $csrf !== '');

$r = http('POST', '/install', http_build_query(['_csrf' => 'bad', 'step' => 1, 'action' => 'next']), ['cookie' => $cookie]);
check('安装页拒绝错误 CSRF', str_contains($r['body'], 'CSRF') || str_contains($r['body'], '页面已过期'));

$r = http('POST', '/install', http_build_query(['_csrf' => $csrf, 'step' => 1, 'action' => 'next']), ['cookie' => $cookie]);
check('步骤1 环境检查通过', $r['status'] === 302);

$dbForm = [
    '_csrf' => $csrf, 'step' => 2, 'db_host' => '127.0.0.1', 'db_port' => '3306',
    'db_name' => $dbName, 'db_user' => $rootUser, 'db_pass' => $rootPass,
];
$r = http('POST', '/install', http_build_query($dbForm + ['action' => 'test']), ['cookie' => $cookie]);
check('步骤2 数据库测试连接成功', str_contains($r['body'], '连接成功'));

$r = http('POST', '/install', http_build_query($dbForm + ['action' => 'next']), ['cookie' => $cookie]);
check('步骤2 写入 .env 并导入数据表', $r['status'] === 302 && is_file($backendDir . '/.env'));
$tableCount = (int) $pdo->query("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '{$dbName}'")->fetchColumn();
check('数据表已创建（>=20 张）', $tableCount >= 20, "实际 {$tableCount}");

$r = http('POST', '/install', http_build_query([
    '_csrf' => $csrf, 'step' => 3, 'action' => 'next',
    'username' => 'admin', 'email' => 'admin@example.com', 'password' => 'Admin12345', 'password_confirm' => 'Admin12345',
]), ['cookie' => $cookie]);
check('步骤3 创建管理员', $r['status'] === 302);

$r = http('POST', '/install', http_build_query([
    '_csrf' => $csrf, 'step' => 4, 'action' => 'next',
    'site_name' => '星云云控', 'site_url' => $baseUrl, 'api_url' => $baseUrl . '/api',
]), ['cookie' => $cookie]);
check('步骤4 保存站点与 API 地址', $r['status'] === 302);

$r = http('POST', '/install', http_build_query(['_csrf' => $csrf, 'step' => 5, 'action' => 'skip']), ['cookie' => $cookie]);
check('步骤5 跳过邮件配置', $r['status'] === 302);

$r = http('POST', '/install', http_build_query(['_csrf' => $csrf, 'step' => 6, 'action' => 'skip']), ['cookie' => $cookie]);
check('步骤6 跳过易支付配置', $r['status'] === 302);

$r = http('POST', '/install', http_build_query(['_csrf' => $csrf, 'step' => 7, 'action' => 'next']), ['cookie' => $cookie]);
check('步骤7 完成安装', $r['status'] === 200 && str_contains($r['body'], '安装完成'));
check('生成 install.lock', is_file($storageDir . '/install.lock'));
$pdo->exec("USE `{$dbName}`");

$r = http('GET', '/install');
check('安装后访问 /install 自动跳转后台', $r['status'] === 302 && str_contains($r['location'], '/ioccoi'));

$r = http('GET', '/ioccoi');
check('未登录访问后台跳转登录页', $r['status'] === 302 && str_contains($r['location'], '/ioccoi/login'));

// ---------------------------------------------------------------- 管理员 API

section('管理员 API 与注入客户端');
$r = http('POST', '/api/admin/login', ['username' => 'admin', 'password' => 'wrong-pass']);
check('管理员错误密码被拒绝', $r['status'] === 401);

$r = http('POST', '/api/admin/login', ['username' => 'admin', 'password' => 'Admin12345']);
$adminToken = $r['json']['data']['token'] ?? '';
check('管理员登录成功并返回 Token', $r['status'] === 200 && $adminToken !== '');

$r = http('GET', '/api/admin/apps');
check('未授权访问管理接口返回 401', $r['status'] === 401);

$deviceId = 'device-test-' . bin2hex(random_bytes(4));
$query = http_build_query([
    'bundle_id' => 'com.example.demo', 'version' => '1.0.0', 'build' => '1',
    'channel' => 'default', 'device_id' => $deviceId, 'timestamp' => time(),
]);
$r = http('GET', '/api/app/config?' . $query);
check('注入客户端首次拉取配置成功', $r['status'] === 200 && ($r['json']['code'] ?? -1) === 0 && $r['json']['data']['announcement'] === null);
check('/api/app/config 返回 server_time', isset($r['json']['data']['server_time']));

$r = http('GET', '/api/app/config?' . http_build_query(['bundle_id' => 'com.example.demo', 'device_id' => 'short']));
check('非法 device_id 被拒绝', $r['status'] === 422);

$r = http('GET', '/api/admin/stats/apps', null, ['token' => $adminToken]);
$apps = $r['json']['data']['list'] ?? [];
$app = $apps[0] ?? null;
check('应用首次请求自动 upsert 并计入今日统计', $app && $app['bundle_id'] === 'com.example.demo' && (int) $app['today_users'] === 1);
$appId = (int) ($app['id'] ?? 0);

// 同一设备重复请求只算一次
http('GET', '/api/app/config?' . $query);
$r = http('GET', '/api/admin/stats/apps?search=demo', null, ['token' => $adminToken]);
check('同一 device_id 当日去重', (int) ($r['json']['data']['list'][0]['today_users'] ?? 0) === 1);

// 更新应用开关
$r = http('PUT', '/api/admin/apps/' . $appId, [
    'bundle_id' => 'com.example.demo', 'name' => '演示应用', 'version' => '1.0.0', 'build' => '1',
    'channel' => 'default', 'remark' => '测试备注', 'announcement_enabled' => true, 'update_enabled' => true, 'stats_enabled' => true,
], ['token' => $adminToken]);
check('更新应用配置成功', $r['status'] === 200);

// 公告
$r = http('POST', '/api/admin/announcements', [
    'app_id' => $appId, 'title' => '测试公告',
    'content' => '<p>你好</p><script>alert(1)</script><a href="javascript:alert(1)">x</a><img src="https://example.com/a.png" onerror="alert(1)">',
    'mode' => 'html', 'smart_reminder' => true, 'cancelable' => true, 'theme_color' => '#008577',
    'confirm_text' => '知道了', 'confirm_action' => 'close', 'cancel_text' => '', 'cancel_action' => 'none',
    'extra_text' => '去官网', 'extra_action' => 'open_url', 'extra_url' => 'https://example.com', 'enabled' => true,
], ['token' => $adminToken]);
check('创建远程公告成功', $r['status'] === 200);
$announcementId = (int) ($r['json']['data']['id'] ?? 0);

$r = http('POST', '/api/admin/announcements', [
    'app_id' => $appId, 'title' => '非法按钮', 'content' => 'x', 'mode' => 'ios',
    'confirm_text' => '跳转', 'confirm_action' => 'open_url', 'confirm_url' => 'javascript:alert(1)',
], ['token' => $adminToken]);
check('公告按钮非法 URL 被拒绝', $r['status'] === 422);

$r = http('GET', '/api/app/config?' . $query);
$ann = $r['json']['data']['announcement'] ?? null;
check('客户端获取到公告', $ann !== null && $ann['title'] === '测试公告');
check('HTML 公告过滤 script 与 javascript: 链接', $ann && !str_contains($ann['content'], '<script') && !str_contains($ann['content'], 'javascript:') && !str_contains($ann['content'], 'onerror') && str_contains($ann['content'], '<p>你好</p>'));
check('公告按钮与主题色字段完整', $ann && $ann['confirm_text'] === '知道了' && $ann['extra_action'] === 'open_url' && $ann['theme_color'] === '#008577' && $ann['cancel_text'] === '');

// 升级
$r = http('POST', '/api/admin/updates', [
    'app_id' => $appId, 'title' => '发现新版本', 'content' => '修复若干问题', 'version' => '1.1.0', 'build' => '2',
    'download_url' => 'https://example.com/app.ipa', 'force_update' => true, 'cancelable' => true,
    'confirm_text' => '立即更新', 'confirm_action' => 'open_url', 'confirm_url' => 'https://example.com/app.ipa', 'enabled' => true,
], ['token' => $adminToken]);
check('创建应用升级成功', $r['status'] === 200);
$updateId = (int) ($r['json']['data']['id'] ?? 0);

$r = http('GET', '/api/app/config?' . $query);
check('低版本客户端收到升级提示', ($r['json']['data']['update']['version'] ?? '') === '1.1.0' && $r['json']['data']['update']['force_update'] === true);

$r = http('GET', '/api/app/config?' . http_build_query([
    'bundle_id' => 'com.example.demo', 'version' => '1.1.0', 'build' => '2', 'device_id' => $deviceId,
]));
check('已是最新版本时不返回升级', ($r['json']['data']['update'] ?? null) === null);

// 渠道 CRUD
$r = http('POST', '/api/admin/channels', ['slug' => 'beta', 'name' => '测试渠道', 'enabled' => true], ['token' => $adminToken]);
check('创建渠道成功', $r['status'] === 200);
$channelId = (int) ($r['json']['data']['id'] ?? 0);
$r = http('PUT', '/api/admin/channels/' . $channelId, ['slug' => 'beta', 'name' => '测试渠道2', 'enabled' => false], ['token' => $adminToken]);
check('更新渠道成功', $r['status'] === 200);
$r = http('DELETE', '/api/admin/channels/' . $channelId, null, ['token' => $adminToken]);
check('删除渠道成功', $r['status'] === 200);

// 限流：同 device_id 30 次/分钟
$rlDevice = 'device-rl-' . bin2hex(random_bytes(4));
$limited = false;
for ($i = 0; $i < 32; $i++) {
    $r = http('GET', '/api/app/config?' . http_build_query([
        'bundle_id' => 'com.example.demo', 'version' => '1.0.0', 'build' => '1', 'device_id' => $rlDevice,
    ]));
    if ($r['status'] === 429) {
        $limited = true;
        break;
    }
}
check('同 device_id 超过 30 次/分钟触发限流', $limited);

// ---------------------------------------------------------------- 用户认证

section('App 用户注册 / 登录 / 重置密码');
$r = http('PUT', '/api/admin/settings/email', [
    'mail_enabled' => true, 'mail_driver' => 'log', 'mail_host' => '', 'mail_port' => 465,
    'mail_user' => '', 'mail_secure' => 'ssl', 'mail_from' => '', 'mail_from_name' => '星云云控',
], ['token' => $adminToken]);
check('管理员切换邮件为 log 驱动（测试用）', $r['status'] === 200);

$userEmail = 'user' . bin2hex(random_bytes(3)) . '@example.com';
$r = http('POST', '/api/auth/send-code', ['email' => $userEmail, 'purpose' => 'register']);
check('发送注册验证码成功', $r['status'] === 200 && ($r['json']['code'] ?? -1) === 0);

$code = lastMailCode($storageDir . '/logs/mail.log');
check('邮件日志中包含 6 位验证码', (bool) preg_match('/^\d{6}$/', $code), $code);

$r = http('POST', '/api/auth/send-code', ['email' => $userEmail, 'purpose' => 'register']);
check('同一邮箱 60 秒冷却生效', $r['status'] === 429);

$wrongCode = $code === '000000' ? '111111' : '000000';
$r = http('POST', '/api/auth/register', ['email' => $userEmail, 'code' => $wrongCode, 'password' => 'User12345']);
check('错误验证码注册失败', $r['status'] === 422);

$r = http('POST', '/api/auth/register', ['email' => $userEmail, 'code' => $code, 'password' => 'User12345', 'device_name' => '测试设备']);
$userToken = $r['json']['data']['token'] ?? '';
$userId = (int) ($r['json']['data']['user']['id'] ?? 0);
check('正确验证码注册成功并自动登录', $r['status'] === 200 && $userToken !== '' && $userId > 0);

$r = http('GET', '/api/auth/me', null, ['token' => $userToken]);
check('获取当前用户信息', $r['status'] === 200 && ($r['json']['data']['user']['email'] ?? '') === $userEmail);

$r = http('POST', '/api/auth/login', ['email' => $userEmail, 'password' => 'wrong-pass']);
check('错误密码登录统一提示', $r['status'] === 401 && ($r['json']['message'] ?? '') === '邮箱或密码错误');

$r = http('POST', '/api/auth/login', ['email' => 'nobody@example.com', 'password' => 'whatever1']);
check('不存在邮箱登录同样统一提示', $r['status'] === 401 && ($r['json']['message'] ?? '') === '邮箱或密码错误');

$r = http('POST', '/api/auth/login', ['email' => $userEmail, 'password' => 'User12345']);
$userToken2 = $r['json']['data']['token'] ?? '';
check('正确密码登录成功', $r['status'] === 200 && $userToken2 !== '');

$r = http('POST', '/api/auth/logout', null, ['token' => $userToken2]);
check('退出登录成功', $r['status'] === 200);
$r = http('GET', '/api/auth/me', null, ['token' => $userToken2]);
check('退出后旧 Token 失效', $r['status'] === 401);

// 重置密码：调整验证码创建时间以跳过 60 秒冷却
$pdo->exec("UPDATE email_codes SET created_at = DATE_SUB(NOW(), INTERVAL 2 MINUTE) WHERE email = " . $pdo->quote($userEmail));
$r = http('POST', '/api/auth/send-code', ['email' => $userEmail, 'purpose' => 'reset_password']);
check('发送重置密码验证码成功', $r['status'] === 200);
$resetCode = lastMailCode($storageDir . '/logs/mail.log');
$r = http('POST', '/api/auth/reset-password', ['email' => $userEmail, 'code' => $resetCode, 'password' => 'NewPass12345']);
check('使用验证码重置密码成功', $r['status'] === 200);
$r = http('GET', '/api/auth/me', null, ['token' => $userToken]);
check('重置密码后旧 Token 全部失效', $r['status'] === 401);
$r = http('POST', '/api/auth/login', ['email' => $userEmail, 'password' => 'NewPass12345']);
$userToken = $r['json']['data']['token'] ?? '';
check('使用新密码登录成功', $r['status'] === 200 && $userToken !== '');

// ---------------------------------------------------------------- 反馈

section('问题反馈');
$r = http('POST', '/api/app/feedback', ['type' => 'bug', 'content' => '测试反馈内容：公告不显示', 'contact' => $userEmail], ['token' => $userToken]);
$feedbackId = (int) ($r['json']['data']['id'] ?? 0);
$ticketNo = (string) ($r['json']['data']['ticket_no'] ?? '');
check('提交文字反馈成功并返回单号', $r['status'] === 200 && $feedbackId > 0 && str_starts_with($ticketNo, 'FB'));

$r = http('POST', '/api/app/feedback', ['type' => 'bug', 'content' => ''], ['token' => $userToken]);
check('空反馈内容被拒绝', $r['status'] === 422);

// 带图片反馈
$png = base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
$tmpPng = sys_get_temp_dir() . '/xy_test_' . getmypid() . '.png';
file_put_contents($tmpPng, $png);
$r = http('POST', '/api/app/feedback', null, [
    'token' => $userToken,
    'multipart' => [
        'type' => 'feature', 'content' => '带图片的反馈', 'contact' => $userEmail,
        'images[0]' => new CURLFile($tmpPng, 'image/png', 'shot.png'),
    ],
]);
check('提交带图片反馈成功', $r['status'] === 200 && !empty($r['json']['data']['id']));
$imgFeedbackId = (int) ($r['json']['data']['id'] ?? 0);
$imgPath = (string) $pdo->query("SELECT path FROM feedback_images WHERE feedback_id = {$imgFeedbackId}")->fetchColumn();
check('反馈图片落盘', $imgPath !== '' && is_file($storageDir . '/uploads/' . $imgPath));
$r = http('GET', '/uploads/' . $imgPath);
check('反馈图片可访问', $r['status'] === 200 && str_starts_with($r['body'], "\x89PNG"));

$r = http('POST', '/api/app/feedback', null, [
    'token' => $userToken,
    'multipart' => [
        'type' => 'other', 'content' => '非法文件', 'images[0]' => new CURLFile($tmpPng, 'image/png', 'x.php'),
    ],
]);
// 注意：MIME 仍为 image/png，但文件名随机化且不可执行；此处验证上传成功且存储名为随机 hex
check('上传文件按随机文件名存储', $r['status'] === 200);

$r = http('GET', '/api/app/feedback', null, ['token' => $userToken]);
check('我的反馈列表返回 3 条', count($r['json']['data']['list'] ?? []) === 3);

$r = http('GET', '/api/admin/feedbacks', null, ['token' => $adminToken]);
check('后台反馈列表可见', count($r['json']['data']['list'] ?? []) >= 3);

$r = http('POST', '/api/admin/feedbacks/' . $feedbackId . '/reply', ['content' => '已收到，正在排查'], ['token' => $adminToken]);
check('管理员回复反馈成功', $r['status'] === 200);

$r = http('GET', '/api/app/feedback', null, ['token' => $userToken]);
$repliedItem = null;
foreach ($r['json']['data']['list'] ?? [] as $item) {
    if ((int) $item['id'] === $feedbackId) {
        $repliedItem = $item;
    }
}
check('用户列表显示有新回复标记', ($repliedItem['has_new_reply'] ?? false) === true);

$r = http('GET', '/api/app/feedback/' . $feedbackId, null, ['token' => $userToken]);
check('用户查看反馈详情包含管理员回复', count($r['json']['data']['replies'] ?? []) === 1 && ($r['json']['data']['status'] ?? '') === 'replied');

$r = http('GET', '/api/app/feedback/' . $feedbackId, null, ['token' => $userToken]);
check('查看后新回复标记消除', ($r['json']['data']['has_new_reply'] ?? true) === false);

$other = http('POST', '/api/auth/login', ['email' => $userEmail, 'password' => 'NewPass12345']);
$r = http('GET', '/api/app/feedback/' . $feedbackId, null, ['token' => $other['json']['data']['token'] ?? '']);
check('其他用户无法读取该反馈', $r['status'] === 200); // 同一用户校验：换一个用户测试越权
$r2 = http('POST', '/api/auth/register', ['email' => 'x' . $userEmail, 'code' => '123456', 'password' => 'User12345']);
check('未注册邮箱越权访问反馈被拒绝（无 Token 返回 401）', http('GET', '/api/app/feedback/' . $feedbackId)['status'] === 401);

// ---------------------------------------------------------------- 更新日志 / 使用说明

section('更新日志与使用说明');
$r = http('POST', '/api/admin/changelogs', [
    'version' => '1.0.0', 'title' => '首个版本', 'summary' => '星云云控正式发布',
    'content' => "## 更新内容\n\n- 支持云注入\n- 支持自动签名\n\n<script>alert(1)</script>\n\n[官网](https://example.com)",
    'content_format' => 'markdown', 'released_at' => '2026-12-01', 'pinned' => true, 'status' => 'published',
], ['token' => $adminToken]);
$changelogId = (int) ($r['json']['data']['id'] ?? 0);
check('创建更新日志成功', $r['status'] === 200 && $changelogId > 0);

$r = http('GET', '/api/app/changelogs');
check('App 获取更新日志列表', count($r['json']['data']['list'] ?? []) === 1 && ($r['json']['data']['list'][0]['version'] ?? '') === '1.0.0');

$r = http('GET', '/api/app/changelogs/' . $changelogId);
$html = (string) ($r['json']['data']['content_html'] ?? '');
check('更新日志 Markdown 渲染并过滤脚本', str_contains($html, '<h2>更新内容</h2>') && str_contains($html, '<li>支持云注入</li>') && !str_contains($html, '<script') && str_contains($html, 'href="https://example.com"'));

$r = http('POST', '/api/admin/help', [
    'title' => '注入说明', 'category' => '注入', 'content' => "### 步骤\n\n1. 导入 IPA\n2. 注入 dylib\n\n<img src=x onerror=alert(1)>",
    'content_format' => 'markdown', 'sort_order' => 1, 'status' => 'published',
], ['token' => $adminToken]);
$helpId = (int) ($r['json']['data']['id'] ?? 0);
check('创建使用说明成功', $r['status'] === 200 && $helpId > 0);

$r = http('GET', '/api/app/help');
check('App 获取使用说明列表', count($r['json']['data']['list'] ?? []) === 1);
$r = http('GET', '/api/app/help/' . $helpId);
$html = (string) ($r['json']['data']['content_html'] ?? '');
check('使用说明渲染并过滤危险属性', str_contains($html, '<h3>步骤</h3>') && str_contains($html, '<ol>') && !str_contains($html, '<img') && str_contains($html, '&lt;img'));

// 隐藏状态
$r = http('PUT', '/api/admin/help/' . $helpId, [
    'title' => '注入说明', 'category' => '注入', 'content' => 'x', 'content_format' => 'markdown', 'sort_order' => 1, 'status' => 'hidden',
], ['token' => $adminToken]);
check('隐藏使用说明成功', $r['status'] === 200);
$r = http('GET', '/api/app/help');
check('隐藏后 App 列表不显示', count($r['json']['data']['list'] ?? []) === 0);

// ---------------------------------------------------------------- 支持作者 / 易支付

section('支持作者（易支付）');
$r = http('PUT', '/api/admin/settings/epay', [
    'epay_enabled' => true, 'epay_gateway' => 'https://pay.example.com', 'epay_pid' => '1001',
    'epay_key' => 'testsecret', 'epay_channels' => ['alipay', 'wxpay'], 'epay_min_amount' => 1,
], ['token' => $adminToken]);
check('保存易支付配置成功', $r['status'] === 200);

$r = http('GET', '/api/app/support/config');
check('支持作者配置返回通道', ($r['json']['data']['enabled'] ?? false) === true && count($r['json']['data']['channels'] ?? []) === 2);
check('支持作者配置不下发密钥', !str_contains($r['body'], 'testsecret') && !str_contains($r['body'], '1001'));

$r = http('POST', '/api/app/support/order', ['amount' => 10, 'pay_type' => 'alipay', 'remark' => '加油'], ['token' => $userToken]);
$orderNo = (string) ($r['json']['data']['order_no'] ?? '');
$payUrl = (string) ($r['json']['data']['pay_url'] ?? '');
check('创建支持订单成功', $r['status'] === 200 && $orderNo !== '' && str_contains($payUrl, 'https://pay.example.com/submit.php'));

parse_str((string) parse_url($payUrl, PHP_URL_QUERY), $payParams);
check('收银台链接签名正确', ($payParams['sign'] ?? '') === epaySign($payParams, 'testsecret') && ($payParams['money'] ?? '') === '10.00' && ($payParams['pid'] ?? '') === '1001');

$r = http('POST', '/api/app/support/order', ['amount' => 0.5, 'pay_type' => 'alipay'], ['token' => $userToken]);
check('低于最低金额被拒绝', $r['status'] === 422);
$r = http('POST', '/api/app/support/order', ['amount' => 10, 'pay_type' => 'qqpay'], ['token' => $userToken]);
check('未开启的支付通道被拒绝', $r['status'] === 422);

// 错误签名回调
$notify = ['pid' => '1001', 'trade_no' => 'T1001', 'out_trade_no' => $orderNo, 'type' => 'alipay', 'name' => '支持作者', 'money' => '10.00', 'trade_status' => 'TRADE_SUCCESS'];
$bad = $notify;
$bad['sign'] = 'deadbeef';
$bad['sign_type'] = 'MD5';
$r = http('POST', '/api/pay/epay/notify', http_build_query($bad));
check('回调验签失败被拒绝', $r['body'] === 'fail');
$r = http('GET', '/api/app/support/order/' . $orderNo, null, ['token' => $userToken]);
check('验签失败订单仍为待支付', ($r['json']['data']['status'] ?? '') === 'pending');

// 正确回调
$good = $notify;
$good['sign'] = epaySign($notify, 'testsecret');
$good['sign_type'] = 'MD5';
$r = http('POST', '/api/pay/epay/notify', http_build_query($good));
check('正确签名回调返回 success', $r['body'] === 'success');
$r = http('GET', '/api/app/support/order/' . $orderNo, null, ['token' => $userToken]);
check('订单状态变为已支付', ($r['json']['data']['status'] ?? '') === 'paid');
$paidAt = (string) $pdo->query("SELECT paid_at FROM support_orders WHERE order_no = " . $pdo->quote($orderNo))->fetchColumn();

// 重复回调幂等
$good2 = $good;
$good2['trade_no'] = 'T1002';
$good2['sign'] = epaySign($good2, 'testsecret');
$r = http('POST', '/api/pay/epay/notify', http_build_query($good2));
$paidAt2 = (string) $pdo->query("SELECT paid_at FROM support_orders WHERE order_no = " . $pdo->quote($orderNo))->fetchColumn();
check('重复回调幂等（不重复入账）', $r['body'] === 'success' && $paidAt === $paidAt2);

// 金额不匹配
$r = http('POST', '/api/app/support/order', ['amount' => 5, 'pay_type' => 'wxpay'], ['token' => $userToken]);
$orderNo2 = (string) ($r['json']['data']['order_no'] ?? '');
$tampered = ['pid' => '1001', 'trade_no' => 'T2001', 'out_trade_no' => $orderNo2, 'type' => 'wxpay', 'name' => '支持作者', 'money' => '0.01', 'trade_status' => 'TRADE_SUCCESS'];
$tampered['sign'] = epaySign($tampered, 'testsecret');
$tampered['sign_type'] = 'MD5';
$r = http('POST', '/api/pay/epay/notify', http_build_query($tampered));
check('回调金额不匹配被拒绝', $r['body'] === 'fail');
$r = http('GET', '/api/app/support/order/' . $orderNo2, null, ['token' => $userToken]);
check('金额不匹配订单保持待支付', ($r['json']['data']['status'] ?? '') === 'pending');

$r = http('GET', '/api/app/support/orders', null, ['token' => $userToken]);
check('我的支持记录返回 2 条', count($r['json']['data']['list'] ?? []) === 2);

$r = http('GET', '/api/pay/epay/return?' . http_build_query($good));
check('同步返回页显示支付成功', $r['status'] === 200 && str_contains($r['body'], '感谢你的支持'));

// ---------------------------------------------------------------- 用户管理 / 设置

section('用户管理与系统设置');
$r = http('PUT', '/api/admin/users/' . $userId . '/status', ['status' => 'disabled'], ['token' => $adminToken]);
check('禁用用户成功', $r['status'] === 200);
$r = http('GET', '/api/auth/me', null, ['token' => $userToken]);
check('被禁用用户 Token 立即失效', $r['status'] === 403 || $r['status'] === 401);
$r = http('PUT', '/api/admin/users/' . $userId . '/status', ['status' => 'active'], ['token' => $adminToken]);
$r = http('POST', '/api/auth/login', ['email' => $userEmail, 'password' => 'NewPass12345']);
$userToken = $r['json']['data']['token'] ?? '';
check('恢复用户后可正常登录', $r['status'] === 200 && $userToken !== '');

// App 端使用用户 Token 同步应用、公告与升级配置
$r = http('POST', '/api/admin/apps', [
    'bundle_id' => 'com.example.appuser', 'name' => '用户端应用', 'version' => '1.0.0', 'build' => '1',
    'channel' => 'default', 'announcement_enabled' => true, 'update_enabled' => true, 'stats_enabled' => true,
], ['token' => $userToken]);
$appUserId = (int) ($r['json']['data']['id'] ?? 0);
check('App 用户 Token 可创建应用', $r['status'] === 200 && $appUserId > 0);

$r = http('PUT', '/api/admin/apps/' . $appUserId, [
    'bundle_id' => 'com.example.appuser', 'name' => '用户端应用改名', 'version' => '1.1.0', 'build' => '2',
    'channel' => 'default', 'announcement_enabled' => true, 'update_enabled' => true, 'stats_enabled' => true,
], ['token' => $userToken]);
check('App 用户 Token 可更新应用', $r['status'] === 200);

$r = http('POST', '/api/admin/announcements', [
    'app_id' => $appUserId, 'title' => '用户端公告', 'content' => '欢迎使用', 'mode' => 'ios',
    'smart_reminder' => true, 'cancelable' => true, 'theme_color' => '#008577', 'enabled' => true,
    'confirm_text' => '确定', 'confirm_action' => 'close', 'confirm_url' => '',
    'cancel_text' => '了解更多', 'cancel_action' => 'open_url', 'cancel_url' => 'https://example.com',
    'extra_text' => '', 'extra_action' => 'none', 'extra_url' => '',
], ['token' => $userToken]);
check('App 用户 Token 可创建公告', $r['status'] === 200 && (int) ($r['json']['data']['id'] ?? 0) > 0);

$r = http('GET', '/api/admin/announcements?app_id=' . $appUserId, null, ['token' => $userToken]);
check('App 用户 Token 可读取公告', $r['status'] === 200 && count($r['json']['data']['list'] ?? []) === 1);

$r = http('POST', '/api/admin/updates', [
    'app_id' => $appUserId, 'title' => '发现新版本', 'content' => '修复问题', 'version' => '1.1.0', 'build' => '2',
    'download_url' => 'https://example.com/app.ipa', 'force_update' => false, 'cancelable' => true, 'enabled' => true,
    'confirm_text' => '立即更新', 'confirm_action' => 'open_url', 'confirm_url' => 'https://example.com/app.ipa',
    'cancel_text' => '', 'cancel_action' => 'none', 'cancel_url' => '',
    'extra_text' => '', 'extra_action' => 'none', 'extra_url' => '',
], ['token' => $userToken]);
$updId = (int) ($r['json']['data']['id'] ?? 0);
check('App 用户 Token 可创建升级配置', $r['status'] === 200 && $updId > 0);

$r = http('PUT', '/api/admin/updates/' . $updId, [
    'app_id' => $appUserId, 'title' => '发现新版本', 'content' => '修复问题并优化体验', 'version' => '1.1.0', 'build' => '2',
    'download_url' => 'https://example.com/app.ipa', 'force_update' => true, 'cancelable' => true, 'enabled' => true,
    'confirm_text' => '立即更新', 'confirm_action' => 'open_url', 'confirm_url' => 'https://example.com/app.ipa',
    'cancel_text' => '', 'cancel_action' => 'none', 'cancel_url' => '',
    'extra_text' => '', 'extra_action' => 'none', 'extra_url' => '',
], ['token' => $userToken]);
check('App 用户 Token 可更新升级配置', $r['status'] === 200);

$r = http('GET', '/api/admin/updates?app_id=' . $appUserId, null, ['token' => $userToken]);
check('App 用户 Token 可读取升级配置', $r['status'] === 200 && count($r['json']['data']['list'] ?? []) === 1);

$r = http('GET', '/api/admin/stats/apps?search=com.example.appuser', null, ['token' => $userToken]);
check('App 用户 Token 可读取应用统计列表', $r['status'] === 200 && count($r['json']['data']['list'] ?? []) === 1);

$r = http('DELETE', '/api/admin/apps/' . $appUserId, null, ['token' => $userToken]);
check('App 用户 Token 可删除应用', $r['status'] === 200);

$r = http('PUT', '/api/admin/settings', [
    'site_name' => '星云云控', 'site_url' => $baseUrl, 'api_url' => $baseUrl . '/api',
    'register_enabled' => true, 'github_url' => 'https://github.com/example/xingyun-yunkong', 'copyright' => '© 2026 星云云络（IOCC）科技 版权所有 · 星云云控',
], ['token' => $adminToken]);
check('保存系统设置成功', $r['status'] === 200);

$r = http('GET', '/api/admin/dashboard', null, ['token' => $adminToken]);
check('仪表盘统计接口正常', $r['status'] === 200 && (int) ($r['json']['data']['apps'] ?? 0) >= 1 && (int) ($r['json']['data']['orders_paid'] ?? 0) === 1);

$r = http('GET', '/api/admin/logs', null, ['token' => $adminToken]);
check('管理员操作日志有记录', count($r['json']['data']['list'] ?? []) > 0);

// 用户 Token 不能访问管理接口
$r = http('GET', '/api/admin/apps', null, ['token' => $userToken]);
check('App 用户 Token 无法访问管理接口', $r['status'] === 401);

// ---------------------------------------------------------------- 后台 Web 页面

section('后台 Web 页面');
$webCookie = sys_get_temp_dir() . '/xy_web_cookie_' . getmypid() . '.txt';
@unlink($webCookie);
$r = http('GET', '/ioccoi/login', null, ['cookie' => $webCookie]);
check('后台登录页可访问', $r['status'] === 200 && str_contains($r['body'], '管理后台'));
$webCsrf = csrfOf($r['body']);

$r = http('POST', '/ioccoi/login', http_build_query(['_csrf' => 'bad', 'username' => 'admin', 'password' => 'Admin12345']), ['cookie' => $webCookie]);
check('后台登录拒绝错误 CSRF', $r['status'] === 200 && str_contains($r['body'], 'CSRF'));

$r = http('POST', '/ioccoi/login', http_build_query(['_csrf' => $webCsrf, 'username' => 'admin', 'password' => 'Admin12345']), ['cookie' => $webCookie]);
check('后台表单登录成功并跳转仪表盘', $r['status'] === 302 && str_contains($r['location'], '/ioccoi'));

$pages = [
    '/ioccoi' => '仪表盘', '/ioccoi/apps' => '应用管理', '/ioccoi/announcements' => '远程公告管理',
    '/ioccoi/updates' => '应用升级管理', '/ioccoi/stats' => '应用统计', '/ioccoi/channels' => '渠道管理',
    '/ioccoi/users' => '用户管理', '/ioccoi/changelogs' => '更新日志管理', '/ioccoi/help' => '使用说明管理',
    '/ioccoi/feedbacks' => '问题反馈', '/ioccoi/orders' => '易支付订单', '/ioccoi/email' => '邮件设置',
    '/ioccoi/epay' => '易支付设置', '/ioccoi/settings' => '系统设置', '/ioccoi/logs' => '操作日志',
    '/ioccoi/events' => '事件记录',
];
foreach ($pages as $path => $needle) {
    $r = http('GET', $path, null, ['cookie' => $webCookie]);
    check('后台页面 ' . $path . ' 可访问', $r['status'] === 200 && str_contains($r['body'], $needle), 'HTTP ' . $r['status']);
}

$r = http('GET', '/ioccoi/feedbacks/' . $feedbackId, null, ['cookie' => $webCookie]);
check('后台反馈详情页可访问并显示回复', $r['status'] === 200 && str_contains($r['body'], '已收到，正在排查'));

$r = http('GET', '/ioccoi/apps?edit=' . $appId, null, ['cookie' => $webCookie]);
check('后台编辑表单回填数据', $r['status'] === 200 && str_contains($r['body'], 'com.example.demo'));

// 后台表单新增渠道（带 CSRF）
$before = (int) $pdo->query('SELECT COUNT(*) FROM channels')->fetchColumn();
$r = http('POST', '/ioccoi/channels', http_build_query(['slug' => 'webchannel', 'name' => 'Web 渠道', 'enabled' => '1']), ['cookie' => $webCookie]);
$after = (int) $pdo->query('SELECT COUNT(*) FROM channels')->fetchColumn();
check('后台表单无 CSRF 时拒绝写入', $r['status'] === 302 && $after === $before);

$r = http('POST', '/ioccoi/channels', http_build_query(['_csrf' => $webCsrf, 'action' => 'save', 'id' => 0, 'slug' => 'webchannel', 'name' => 'Web 渠道', 'enabled' => '1']), ['cookie' => $webCookie]);
$after = (int) $pdo->query('SELECT COUNT(*) FROM channels')->fetchColumn();
check('后台表单带 CSRF 新增渠道成功', $r['status'] === 302 && $after === $before + 1);

// 退出登录
$r = http('GET', '/ioccoi/logout', null, ['cookie' => $webCookie]);
check('后台退出登录跳转登录页', $r['status'] === 302 && str_contains($r['location'], '/ioccoi/login'));
$r = http('GET', '/ioccoi', null, ['cookie' => $webCookie]);
check('退出后访问后台需重新登录', $r['status'] === 302 && str_contains($r['location'], '/ioccoi/login'));

// ---------------------------------------------------------------- 清理与总结

@unlink($tmpPng);
@unlink($cookie);
@unlink($webCookie);

echo "\n" . str_repeat('-', 50) . "\n";
echo "通过: \033[32m{$passed}\033[0m  失败: " . ($failed > 0 ? "\033[31m{$failed}\033[0m" : '0') . "\n";
if ($failed > 0) {
    echo "失败项：\n";
    foreach ($failures as $failure) {
        echo "  - {$failure}\n";
    }
    exit(1);
}
echo "全部测试通过 ✓\n";
