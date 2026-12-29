<?php
declare(strict_types=1);

/**
 * 星云云控 前端控制器
 * 路由：/install（安装向导）、/ioccoi（管理后台）、/api（接口）、/uploads（开发环境附件）
 */

require __DIR__ . '/../app/bootstrap.php';

use App\Controllers\AdminWebController;
use App\Controllers\InstallController;
use App\Core\Env;
use App\Core\Request;
use App\Core\Response;

$path = Request::path();
$method = Request::method();

// 反馈图片：生产环境建议由 Nginx 直接托管 /uploads，此处兜底（仅允许严格命名的图片文件）
if (preg_match('#^/uploads/feedback/\d{6}/[a-f0-9]{32}\.(jpg|png|webp|gif)$#', $path, $m)) {
    $file = storage_path('uploads' . substr($path, strlen('/uploads')));
    if (!is_file($file)) {
        http_response_code(404);
        exit;
    }
    $mimes = ['jpg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp', 'gif' => 'image/gif'];
    header('Content-Type: ' . $mimes[$m[1]]);
    header('Content-Length: ' . filesize($file));
    header('Cache-Control: private, max-age=86400');
    header('X-Content-Type-Options: nosniff');
    readfile($file);
    exit;
}

if ($path === '/') {
    Response::redirect(Env::installed() ? '/ioccoi' : '/install');
}

if ($path === '/install' || str_starts_with($path, '/install/')) {
    (new InstallController())->handle($path);
    exit;
}

if ($path === '/ioccoi' || str_starts_with($path, '/ioccoi/')) {
    (new AdminWebController())->handle($path);
    exit;
}

if (str_starts_with($path, '/api/')) {
    if (!Env::installed() && $path !== '/api/health') {
        Response::fail('系统尚未安装，请先访问 /install 完成安装', 503, 503);
    }
    $routes = require __DIR__ . '/../app/routes.php';
    $matchedPath = false;
    foreach ($routes as $route => $handler) {
        [$routeMethod, $routePath] = explode(' ', $route, 2);
        $pattern = '#^' . preg_replace('/\{([a-zA-Z_]+)\}/', '(?P<$1>[^/]+)', $routePath) . '$#';
        if (!preg_match($pattern, $path, $matches)) {
            continue;
        }
        $matchedPath = true;
        if ($routeMethod !== $method) {
            continue;
        }
        $params = [];
        foreach ($matches as $key => $value) {
            if (!is_int($key)) {
                $params[$key] = $value;
            }
        }
        [$class, $action] = $handler;
        $controller = new $class();
        $controller->$action(...array_values($params));
        exit;
    }
    if ($matchedPath) {
        Response::fail('请求方法不被允许', 405, 405);
    }
    Response::fail('接口不存在', 404, 404);
}

Response::html('<!doctype html><meta charset="utf-8"><title>404</title><h1>404 Not Found</h1>', 404);
