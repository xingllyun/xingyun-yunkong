<?php
declare(strict_types=1);

/**
 * 星云云控 后端入口引导文件
 */

define('BASE_PATH', dirname(__DIR__));
define('APP_START', microtime(true));

error_reporting(E_ALL);
ini_set('display_errors', '0');
ini_set('log_errors', '1');
ini_set('error_log', BASE_PATH . '/storage/logs/php-error.log');
date_default_timezone_set('Asia/Shanghai');

spl_autoload_register(static function (string $class): void {
    $prefix = 'App\\';
    if (!str_starts_with($class, $prefix)) {
        return;
    }
    $relative = str_replace('\\', '/', substr($class, strlen($prefix)));
    $file = BASE_PATH . '/app/' . $relative . '.php';
    if (is_file($file)) {
        require_once $file;
    }
});

require_once BASE_PATH . '/app/helpers.php';

\App\Core\Env::load(BASE_PATH . '/.env');

set_exception_handler(static function (\Throwable $e): void {
    \App\Core\Logger::error($e->getMessage() . ' @ ' . $e->getFile() . ':' . $e->getLine());
    $path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
    if (str_starts_with($path, '/api/')) {
        \App\Core\Response::fail('服务器内部错误', 500, 500);
    }
    \App\Core\Response::html('<h1>500</h1><p>服务器内部错误，请查看日志。</p>', 500);
});
