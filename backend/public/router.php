<?php
/**
 * PHP 内置服务器路由脚本（仅用于本地开发 / 测试）
 * 生产环境请使用 Nginx + PHP-FPM，参考 docs/DEPLOY.md
 */
$path = parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH) ?: '/';
$file = __DIR__ . $path;
if ($path !== '/' && is_file($file)) {
    return false;
}
require __DIR__ . '/index.php';
