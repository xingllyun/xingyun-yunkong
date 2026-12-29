#!/usr/bin/env php
<?php
declare(strict_types=1);

/**
 * 定期清理脚本（建议每小时执行一次）
 *
 * 用法：
 *   php bin/cleanup.php
 *
 * 清理内容：
 *   - 过期邮箱验证码、过期用户 Token、过期后台会话
 *   - 过期限流计数
 *   - 超过 24 小时仍待支付的订单置为已关闭
 *   - 180 天前的操作日志与客户端事件
 */

if (PHP_SAPI !== 'cli') {
    fwrite(STDERR, "仅支持命令行运行\n");
    exit(1);
}

require __DIR__ . '/../app/bootstrap.php';

use App\Core\Db;
use App\Core\Env;

if (!Env::installed()) {
    fwrite(STDERR, "系统尚未安装，请先访问 /install 完成安装向导。\n");
    exit(1);
}

$now = now();
$result = [];

$result['email_codes'] = Db::exec(
    'DELETE FROM email_codes WHERE expires_at < ? OR created_at < ?',
    [$now, date('Y-m-d H:i:s', time() - 172800)]
);
$result['user_tokens'] = Db::exec('DELETE FROM user_tokens WHERE expires_at < ?', [$now]);
$result['admin_sessions'] = Db::exec('DELETE FROM admin_sessions WHERE expires_at < ?', [$now]);
$result['rate_limits'] = Db::exec('DELETE FROM rate_limits WHERE reset_at < ?', [time() - 3600]);
$result['orders_closed'] = Db::exec(
    "UPDATE support_orders SET status = 'closed' WHERE status = 'pending' AND created_at < ?",
    [date('Y-m-d H:i:s', time() - 86400)]
);
$result['events'] = Db::exec(
    'DELETE FROM events WHERE created_at < ?',
    [date('Y-m-d H:i:s', time() - 180 * 86400)]
);
$result['admin_logs'] = Db::exec(
    'DELETE FROM admin_logs WHERE created_at < ?',
    [date('Y-m-d H:i:s', time() - 180 * 86400)]
);

echo json_encode(['time' => $now, 'result' => $result], JSON_UNESCAPED_UNICODE | JSON_PRETTY_PRINT) . PHP_EOL;
