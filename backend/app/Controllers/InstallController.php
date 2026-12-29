<?php
declare(strict_types=1);

namespace App\Controllers;

use App\Core\Csrf;
use App\Core\Env;
use App\Core\Response;
use App\Core\Settings;
use App\Services\Epay;
use App\Services\Mailer;
use PDO;
use Throwable;

/**
 * Web 可视化安装向导（/install）
 */
final class InstallController
{
    private const TOTAL_STEPS = 7;

    public function handle(string $path): void
    {
        if (Env::installed()) {
            Response::redirect('/ioccoi');
        }
        Csrf::startSession();

        if ($_SERVER['REQUEST_METHOD'] === 'POST') {
            $this->handlePost();
            return;
        }
        $step = $this->currentStep();
        $this->render($step, [], []);
    }

    private function handlePost(): void
    {
        if (!Csrf::verify()) {
            $this->render($this->currentStep(), ['error' => '页面已过期，请刷新后重试'], []);
            return;
        }
        $step = (int) ($_POST['step'] ?? 0);
        $action = (string) ($_POST['action'] ?? 'next');
        $current = $this->currentStep();

        if ($action === 'back' && $step > 1) {
            $_SESSION['install_step'] = $step - 1;
            Response::redirect('/install');
        }
        if ($step !== $current) {
            Response::redirect('/install');
        }

        switch ($step) {
            case 1:
                $checks = $this->environmentChecks();
                $failed = array_filter($checks, static fn(array $c): bool => !$c['ok']);
                if ($failed !== []) {
                    $this->render(1, ['error' => '请先解决未通过的环境检查项'], ['checks' => $checks]);
                    return;
                }
                $this->goto(2);
                break;
            case 2:
                $this->stepDatabase($action);
                break;
            case 3:
                $this->stepAdmin();
                break;
            case 4:
                $this->stepSite();
                break;
            case 5:
                $this->stepMail($action);
                break;
            case 6:
                $this->stepEpay($action);
                break;
            case 7:
                $this->finish();
                break;
            default:
                Response::redirect('/install');
        }
    }

    // ---------------------------------------------------------------- 步骤 1：环境检查

    private function environmentChecks(): array
    {
        $checks = [];
        $checks[] = ['label' => 'PHP 版本 >= 8.2', 'ok' => version_compare(PHP_VERSION, '8.2.0', '>='), 'detail' => '当前 ' . PHP_VERSION];
        $extensions = [
            'pdo_mysql' => 'PDO MySQL', 'openssl' => 'OpenSSL', 'curl' => 'cURL', 'mbstring' => 'mbstring',
            'fileinfo' => 'fileinfo', 'zip' => 'zip', 'json' => 'JSON', 'session' => 'session',
        ];
        foreach ($extensions as $ext => $label) {
            $checks[] = ['label' => '扩展 ' . $label, 'ok' => extension_loaded($ext), 'detail' => extension_loaded($ext) ? '已安装' : '未安装，请启用 ' . $ext];
        }
        $checks[] = ['label' => 'config/ 目录可写', 'ok' => is_dir(BASE_PATH . '/config') && is_writable(BASE_PATH . '/config'), 'detail' => BASE_PATH . '/config'];
        $checks[] = ['label' => 'storage/ 目录可写', 'ok' => is_dir(storage_path()) && is_writable(storage_path()), 'detail' => storage_path()];
        $checks[] = ['label' => '.env 可写', 'ok' => is_writable(BASE_PATH) && (!file_exists(BASE_PATH . '/.env') || is_writable(BASE_PATH . '/.env')), 'detail' => BASE_PATH . '/.env'];
        return $checks;
    }

    // ---------------------------------------------------------------- 步骤 2：数据库

    private function stepDatabase(string $action): void
    {
        $db = [
            'host' => trim((string) ($_POST['db_host'] ?? '127.0.0.1')),
            'port' => trim((string) ($_POST['db_port'] ?? '3306')),
            'name' => trim((string) ($_POST['db_name'] ?? '')),
            'user' => trim((string) ($_POST['db_user'] ?? '')),
            'pass' => (string) ($_POST['db_pass'] ?? ''),
        ];
        $error = null;
        if (!preg_match('/^[A-Za-z0-9._\-]{1,190}$/', $db['host'])) {
            $error = '数据库主机格式不正确';
        } elseif (!ctype_digit($db['port']) || (int) $db['port'] < 1 || (int) $db['port'] > 65535) {
            $error = '数据库端口不正确';
        } elseif (!preg_match('/^[A-Za-z0-9_]{1,64}$/', $db['name'])) {
            $error = '数据库名仅支持字母、数字、下划线';
        } elseif ($db['user'] === '') {
            $error = '请填写数据库用户名';
        }

        if ($error === null) {
            try {
                $pdo = $this->connect($db, false);
                $exists = $pdo->query('SHOW DATABASES LIKE ' . $pdo->quote($db['name']))->fetchColumn();
                if (!$exists) {
                    $pdo->exec('CREATE DATABASE `' . $db['name'] . '` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci');
                }
            } catch (Throwable $e) {
                $error = '数据库连接失败：' . $this->friendlyDbError($e->getMessage());
            }
        }

        if ($error !== null) {
            $this->render(2, ['error' => $error], ['db' => $db]);
            return;
        }
        if ($action === 'test') {
            $this->render(2, ['success' => '数据库连接成功，且数据库已就绪。'], ['db' => $db]);
            return;
        }

        // 写入 .env 并导入 schema
        try {
            $this->writeEnv([
                'DB_HOST' => $db['host'],
                'DB_PORT' => $db['port'],
                'DB_NAME' => $db['name'],
                'DB_USER' => $db['user'],
                'DB_PASS' => $db['pass'],
                'APP_KEY' => (string) (Env::get('APP_KEY') ?: bin2hex(random_bytes(32))),
            ]);
            $pdo = $this->connect($db, true);
            $this->importSchema($pdo);
        } catch (Throwable $e) {
            $this->render(2, ['error' => '初始化数据库失败：' . $this->friendlyDbError($e->getMessage())], ['db' => $db]);
            return;
        }
        $_SESSION['install_db'] = $db;
        $this->goto(3);
    }

    private function connect(array $db, bool $withDatabase): PDO
    {
        $dsn = 'mysql:host=' . $db['host'] . ';port=' . $db['port'] . ';charset=utf8mb4';
        if ($withDatabase) {
            $dsn .= ';dbname=' . $db['name'];
        }
        return new PDO($dsn, $db['user'], $db['pass'], [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        ]);
    }

    private function importSchema(PDO $pdo): void
    {
        $sql = (string) file_get_contents(BASE_PATH . '/schema.sql');
        $sql = preg_replace('/^--.*$/m', '', $sql) ?? $sql;
        $statements = preg_split('/;\s*(?:\r?\n|$)/', $sql) ?: [];
        foreach ($statements as $statement) {
            $statement = trim($statement);
            if ($statement !== '') {
                $pdo->exec($statement);
            }
        }
    }

    private function friendlyDbError(string $message): string
    {
        if (str_contains($message, 'Access denied')) {
            return '用户名或密码错误，或该账号无权访问（Access denied）';
        }
        if (str_contains($message, 'Unknown database')) {
            return '数据库不存在且自动创建失败，请手动创建后重试';
        }
        if (str_contains($message, 'Connection refused') || str_contains($message, 'No such host')) {
            return '无法连接到数据库服务器，请检查主机与端口';
        }
        return $message;
    }

    // ---------------------------------------------------------------- 步骤 3：管理员

    private function stepAdmin(): void
    {
        $username = trim((string) ($_POST['username'] ?? ''));
        $email = normalize_email((string) ($_POST['email'] ?? ''));
        $password = (string) ($_POST['password'] ?? '');
        $confirm = (string) ($_POST['password_confirm'] ?? '');
        $error = null;
        if (!preg_match('/^[A-Za-z0-9_]{3,32}$/', $username)) {
            $error = '用户名需为 3-32 位字母、数字或下划线';
        } elseif (!valid_email($email)) {
            $error = '管理员邮箱格式不正确';
        } elseif ($problem = password_problem($password)) {
            $error = $problem;
        } elseif ($password !== $confirm) {
            $error = '两次输入的密码不一致';
        }
        if ($error !== null) {
            $this->render(3, ['error' => $error], ['username' => $username, 'email' => $email]);
            return;
        }
        try {
            $pdo = $this->pdoFromEnv();
            $stmt = $pdo->prepare('SELECT id FROM admins WHERE username = ? OR email = ? LIMIT 1');
            $stmt->execute([$username, $email]);
            if ($stmt->fetch()) {
                $this->render(3, ['error' => '该用户名或邮箱已存在，请更换'], ['username' => $username, 'email' => $email]);
                return;
            }
            $stmt = $pdo->prepare('INSERT INTO admins (username, email, password_hash, created_at) VALUES (?, ?, ?, ?)');
            $stmt->execute([$username, $email, hash_password($password), now()]);
        } catch (Throwable $e) {
            $this->render(3, ['error' => '创建管理员失败：' . $e->getMessage()], ['username' => $username, 'email' => $email]);
            return;
        }
        $this->goto(4);
    }

    // ---------------------------------------------------------------- 步骤 4：站点与 API

    private function stepSite(): void
    {
        $siteName = trim((string) ($_POST['site_name'] ?? '星云云控'));
        $siteUrl = rtrim(trim((string) ($_POST['site_url'] ?? '')), '/');
        $apiUrl = rtrim(trim((string) ($_POST['api_url'] ?? '')), '/');
        if ($siteName === '') {
            $siteName = '星云云控';
        }
        if (!valid_url($siteUrl)) {
            $this->render(4, ['error' => '站点地址必须是合法的 http(s) 地址'], ['site_name' => $siteName, 'site_url' => $siteUrl, 'api_url' => $apiUrl]);
            return;
        }
        if (!valid_url($apiUrl)) {
            $this->render(4, ['error' => 'API 地址必须是合法的 http(s) 地址'], ['site_name' => $siteName, 'site_url' => $siteUrl, 'api_url' => $apiUrl]);
            return;
        }
        try {
            Settings::setMany([
                'site_name' => $siteName,
                'site_url' => $siteUrl,
                'api_url' => $apiUrl,
            ]);
            $this->writeEnv(['APP_URL' => $siteUrl, 'APP_NAME' => $siteName]);
        } catch (Throwable $e) {
            $this->render(4, ['error' => '保存失败：' . $e->getMessage()], ['site_name' => $siteName, 'site_url' => $siteUrl, 'api_url' => $apiUrl]);
            return;
        }
        $this->goto(5);
    }

    // ---------------------------------------------------------------- 步骤 5：邮件

    private function stepMail(string $action): void
    {
        if ($action === 'skip') {
            Settings::setMany(['mail_enabled' => '0']);
            $this->goto(6);
            return;
        }
        $host = trim((string) ($_POST['mail_host'] ?? ''));
        $port = (int) ($_POST['mail_port'] ?? 465);
        $user = trim((string) ($_POST['mail_user'] ?? ''));
        $pass = (string) ($_POST['mail_pass'] ?? '');
        $secure = (string) ($_POST['mail_secure'] ?? 'ssl');
        $from = normalize_email((string) ($_POST['mail_from'] ?? ''));
        $fromName = trim((string) ($_POST['mail_from_name'] ?? '星云云控'));
        if ($host === '' && $from === '') {
            Settings::setMany(['mail_enabled' => '0']);
            $this->goto(6);
            return;
        }
        if ($host === '' || !valid_email($from)) {
            $this->render(5, ['error' => '请填写 SMTP 主机和正确的发件邮箱，或直接跳过'], ['mail' => compact('host', 'port', 'user', 'secure', 'from', 'fromName')]);
            return;
        }
        if (!in_array($secure, ['ssl', 'tls', ''], true)) {
            $secure = 'ssl';
        }
        Settings::setMany([
            'mail_enabled' => '1',
            'mail_driver' => 'smtp',
            'mail_host' => $host,
            'mail_port' => (string) max(1, min(65535, $port)),
            'mail_user' => $user,
            'mail_pass' => $pass,
            'mail_secure' => $secure,
            'mail_from' => $from,
            'mail_from_name' => $fromName !== '' ? $fromName : '星云云控',
        ]);
        $message = '邮件配置已保存。';
        $error = null;
        $testTo = normalize_email((string) ($_POST['test_to'] ?? ''));
        if ($testTo !== '') {
            if (!valid_email($testTo)) {
                $error = '测试收件邮箱格式不正确';
            } elseif (!Mailer::send($testTo, '星云云控 测试邮件', '<p>SMTP 配置测试成功。</p>')) {
                $error = '测试邮件发送失败，请检查 SMTP 配置（可先跳过，稍后在后台修改）';
            } else {
                $message = '邮件配置已保存，测试邮件已发送至 ' . $testTo;
            }
        }
        if ($error !== null) {
            $this->render(5, ['error' => $error], ['mail' => compact('host', 'port', 'user', 'secure', 'from', 'fromName')]);
            return;
        }
        if ($action === 'test') {
            $this->render(5, ['success' => $message], ['mail' => compact('host', 'port', 'user', 'secure', 'from', 'fromName')]);
            return;
        }
        $this->goto(6);
    }

    // ---------------------------------------------------------------- 步骤 6：易支付

    private function stepEpay(string $action): void
    {
        if ($action === 'skip') {
            Settings::setMany(['epay_enabled' => '0']);
            $this->goto(7);
            return;
        }
        $gateway = rtrim(trim((string) ($_POST['epay_gateway'] ?? '')), '/');
        $pid = trim((string) ($_POST['epay_pid'] ?? ''));
        $key = trim((string) ($_POST['epay_key'] ?? ''));
        $channels = $_POST['epay_channels'] ?? ['alipay', 'wxpay', 'qqpay'];
        $channels = is_array($channels) ? array_values(array_intersect(array_keys(Epay::PAY_TYPES), $channels)) : [];
        $minAmount = max(0.01, (float) ($_POST['epay_min_amount'] ?? 1));

        if ($gateway === '' && $pid === '') {
            Settings::setMany(['epay_enabled' => '0']);
            $this->goto(7);
            return;
        }
        if (!valid_url($gateway) || $pid === '' || $key === '') {
            $this->render(6, ['error' => '请完整填写接口地址、PID、密钥，或直接跳过'], ['epay' => compact('gateway', 'pid', 'channels', 'minAmount')]);
            return;
        }
        Settings::setMany([
            'epay_enabled' => '1',
            'epay_gateway' => $gateway,
            'epay_pid' => $pid,
            'epay_key' => $key,
            'epay_channels' => implode(',', $channels),
            'epay_min_amount' => (string) $minAmount,
        ]);
        $this->goto(7);
    }

    // ---------------------------------------------------------------- 步骤 7：完成

    private function finish(): void
    {
        try {
            $this->writeEnv(['INSTALLED' => 'true']);
            if (!is_dir(storage_path())) {
                @mkdir(storage_path(), 0750, true);
            }
            file_put_contents(storage_path('install.lock'), 'installed_at=' . now() . "\n");
            @chmod(storage_path('install.lock'), 0640);
            @chmod(BASE_PATH . '/.env', 0600);
        } catch (Throwable $e) {
            $this->render(7, ['error' => '写入安装锁失败：' . $e->getMessage()], []);
            return;
        }
        $_SESSION['install_step'] = self::TOTAL_STEPS + 1;
        $this->render(7, ['finished' => true], []);
    }

    // ---------------------------------------------------------------- 工具

    private function pdoFromEnv(): PDO
    {
        $dsn = 'mysql:host=' . Env::get('DB_HOST') . ';port=' . Env::get('DB_PORT', '3306')
            . ';dbname=' . Env::get('DB_NAME') . ';charset=utf8mb4';
        return new PDO($dsn, (string) Env::get('DB_USER'), (string) Env::get('DB_PASS'), [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        ]);
    }

    /**
     * 写入 .env：保留已有键，覆盖传入键，缺失的追加。
     */
    private function writeEnv(array $values): void
    {
        $file = BASE_PATH . '/.env';
        $defaults = [
            'APP_NAME' => '星云云控',
            'APP_ENV' => 'production',
            'APP_DEBUG' => 'false',
            'APP_URL' => 'http://localhost',
            'APP_KEY' => bin2hex(random_bytes(32)),
            'INSTALLED' => 'false',
            'DB_HOST' => '127.0.0.1',
            'DB_PORT' => '3306',
            'DB_NAME' => '',
            'DB_USER' => '',
            'DB_PASS' => '',
        ];
        $current = [];
        if (is_file($file)) {
            foreach (file($file, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: [] as $line) {
                $pos = strpos($line, '=');
                if ($pos !== false && !str_starts_with(trim($line), '#')) {
                    $current[trim(substr($line, 0, $pos))] = substr($line, $pos + 1);
                }
            }
        }
        $merged = array_merge($defaults, $current, $values);
        $out = "# 星云云控环境配置（安装向导生成，请勿提交到仓库）\n";
        foreach ($merged as $key => $value) {
            if (preg_match('/[\s#"\']/', (string) $value)) {
                $value = '"' . str_replace('"', '\"', (string) $value) . '"';
            }
            $out .= $key . '=' . $value . "\n";
        }
        if (file_put_contents($file, $out, LOCK_EX) === false) {
            throw new \RuntimeException('.env 写入失败，请检查目录权限');
        }
        @chmod($file, 0600);
    }

    private function currentStep(): int
    {
        $step = (int) ($_SESSION['install_step'] ?? 1);
        if ($step > self::TOTAL_STEPS) {
            return self::TOTAL_STEPS + 1;
        }
        return max(1, $step);
    }

    private function goto(int $step): never
    {
        $_SESSION['install_step'] = $step;
        Response::redirect('/install');
    }

    private function render(int $step, array $messages = [], array $data = []): void
    {
        $checks = $data['checks'] ?? ($step === 1 ? $this->environmentChecks() : []);
        $title = '安装向导 · 第 ' . min($step, self::TOTAL_STEPS) . ' 步 / 共 ' . self::TOTAL_STEPS . ' 步';
        $view = BASE_PATH . '/views/install/index.php';
        $layout = BASE_PATH . '/views/install/layout.php';
        $error = $messages['error'] ?? null;
        $success = $messages['success'] ?? null;
        $finished = (bool) ($messages['finished'] ?? false);
        ob_start();
        include $view;
        $content = (string) ob_get_clean();
        include $layout;
        exit;
    }
}
