<?php
declare(strict_types=1);

namespace App\Controllers;

use App\Core\Db;
use App\Core\Logger;
use App\Core\RateLimit;
use App\Core\Request;
use App\Core\Response;
use App\Core\Sanitizer;
use App\Core\Settings;
use App\Services\Epay;

/**
 * 注入客户端（dylib）与支付回调接口
 */
final class ClientController
{
    public const VERSION = '1.0.0';

    public function health(): never
    {
        Response::ok([
            'service' => 'xingyun-yunkong',
            'version' => self::VERSION,
            'installed' => \App\Core\Env::installed(),
            'server_time' => time(),
        ]);
    }

    public function config(): never
    {
        $bundleId = Request::str('bundle_id', '', 190);
        $version = Request::str('version', '', 32);
        $build = Request::str('build', '', 32);
        $channel = Request::str('channel', 'default', 64);
        $deviceId = Request::str('device_id', '', 64);
        if ($bundleId === '' || !preg_match('/^[A-Za-z0-9._-]+$/', $bundleId)) {
            Response::fail('bundle_id 不合法', 422, 422);
        }
        if ($deviceId === '' || !preg_match('/^[A-Za-z0-9._-]{8,64}$/', $deviceId)) {
            Response::fail('device_id 不合法', 422, 422);
        }
        if (!RateLimit::attempt('cfg:ip:' . client_ip(), 120, 60)) {
            Response::fail('请求过于频繁', 429, 429);
        }
        if (!RateLimit::attempt('cfg:dev:' . $deviceId, 30, 60)) {
            Response::fail('请求过于频繁', 429, 429);
        }
        if ($channel === '') {
            $channel = 'default';
        }

        $now = now();
        $today = date('Y-m-d');
        Db::exec(
            'INSERT INTO apps (bundle_id, name, version, build, channel, created_at, updated_at)
             VALUES (?, ?, ?, ?, ?, ?, ?)
             ON DUPLICATE KEY UPDATE
               version = IF(VALUES(version) <> \'\', VALUES(version), version),
               build = IF(VALUES(build) <> \'\', VALUES(build), build),
               channel = VALUES(channel),
               updated_at = VALUES(updated_at)',
            [$bundleId, $bundleId, $version, $build, $channel, $now, $now]
        );
        $app = Db::row('SELECT * FROM apps WHERE bundle_id = ? LIMIT 1', [$bundleId]);
        if (!$app) {
            Response::fail('应用初始化失败', 500, 500);
        }

        Db::exec(
            'INSERT INTO devices (device_id, app_id, stat_date, version, build, channel, ip, first_seen_at, last_seen_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
             ON DUPLICATE KEY UPDATE
               version = VALUES(version), build = VALUES(build), channel = VALUES(channel),
               ip = VALUES(ip), last_seen_at = VALUES(last_seen_at)',
            [$deviceId, $app['id'], $today, $version, $build, $channel, client_ip(), $now, $now]
        );

        $announcement = null;
        if ((int) $app['announcement_enabled'] === 1) {
            $row = Db::row(
                'SELECT * FROM announcements WHERE app_id = ? AND enabled = 1 ORDER BY id DESC LIMIT 1',
                [$app['id']]
            );
            if ($row) {
                $announcement = $this->announcementPayload($row);
            }
        }

        $update = null;
        if ((int) $app['update_enabled'] === 1) {
            $row = Db::row(
                'SELECT * FROM app_updates WHERE app_id = ? AND enabled = 1 ORDER BY id DESC LIMIT 1',
                [$app['id']]
            );
            if ($row && $this->isNewer((string) $row['version'], (string) $row['build'], $version, $build)) {
                $update = $this->updatePayload($row);
            }
        }

        Response::ok([
            'announcement' => $announcement,
            'update' => $update,
            'server_time' => time(),
        ]);
    }

    public function event(): never
    {
        $bundleId = Request::str('bundle_id', '', 190);
        $deviceId = Request::str('device_id', '', 64);
        $eventType = Request::str('event_type', '', 64);
        if ($bundleId === '' || $eventType === '') {
            Response::fail('参数错误', 422, 422);
        }
        if (!RateLimit::attempt('event:ip:' . client_ip(), 120, 60)) {
            Response::fail('请求过于频繁', 429, 429);
        }
        $appId = Db::value('SELECT id FROM apps WHERE bundle_id = ? LIMIT 1', [$bundleId]);
        $payload = Request::input('payload', null);
        Db::exec(
            'INSERT INTO events (app_id, device_id, event_type, payload, ip, created_at) VALUES (?, ?, ?, ?, ?, ?)',
            [$appId ?: null, $deviceId, $eventType, $payload === null ? null : json_encode($payload, JSON_UNESCAPED_UNICODE), client_ip(), now()]
        );
        Response::ok(null);
    }

    public function notify(): never
    {
        $params = array_merge($_GET, $_POST);
        $key = (string) Settings::get('epay_key');
        if (!Epay::verify($params, $key)) {
            Logger::error('epay notify: bad signature', ['order_no' => $params['out_trade_no'] ?? '']);
            Response::text('fail');
        }
        if ((string) ($params['pid'] ?? '') !== (string) Settings::get('epay_pid')) {
            Logger::error('epay notify: pid mismatch');
            Response::text('fail');
        }
        $orderNo = (string) ($params['out_trade_no'] ?? '');
        $order = Db::row('SELECT * FROM support_orders WHERE order_no = ? LIMIT 1', [$orderNo]);
        if (!$order) {
            Logger::error('epay notify: order not found', ['order_no' => $orderNo]);
            Response::text('fail');
        }
        if (($params['trade_status'] ?? '') !== 'TRADE_SUCCESS') {
            Response::text('fail');
        }
        if (abs((float) ($params['money'] ?? 0) - (float) $order['amount']) > 0.001) {
            Logger::error('epay notify: amount mismatch', ['order_no' => $orderNo]);
            Response::text('fail');
        }
        // 幂等：仅 pending 订单会被更新为 paid
        Db::exec(
            'UPDATE support_orders SET status = \'paid\', epay_trade_no = ?, notify_raw = ?, paid_at = ?
             WHERE order_no = ? AND status = \'pending\'',
            [(string) ($params['trade_no'] ?? ''), json_encode($params, JSON_UNESCAPED_UNICODE), now(), $orderNo]
        );
        Response::text('success');
    }

    public function payReturn(): never
    {
        $params = $_GET;
        $key = (string) Settings::get('epay_key');
        $verified = Epay::verify($params, $key);
        $orderNo = (string) ($params['out_trade_no'] ?? '');
        $order = $orderNo !== '' ? Db::row('SELECT * FROM support_orders WHERE order_no = ? LIMIT 1', [$orderNo]) : null;
        $paid = $order && $order['status'] === 'paid';
        $title = $paid ? '感谢你的支持' : '支付结果确认中';
        $desc = $paid
            ? '订单已完成支付，请返回星云云控 App 查看支持记录。'
            : '如果已完成支付，请稍等片刻后返回星云云控 App 刷新订单状态。';
        $refresh = $paid ? '' : '<meta http-equiv="refresh" content="3">';
        $body = '<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">'
            . '<meta name="viewport" content="width=device-width,initial-scale=1">' . $refresh
            . '<title>' . e($title) . '</title><style>'
            . 'body{margin:0;font-family:-apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;background:#f2f2f7;color:#1c1c1e;display:flex;min-height:100vh;align-items:center;justify-content:center}'
            . '.card{background:#fff;border-radius:16px;padding:32px 24px;margin:20px;max-width:420px;text-align:center;box-shadow:0 8px 30px rgba(0,0,0,.06)}'
            . 'h1{font-size:20px;margin:16px 0 8px}p{color:#6b6b70;line-height:1.6;font-size:15px;margin:0}'
            . '.badge{width:56px;height:56px;border-radius:50%;background:#008577;color:#fff;display:flex;align-items:center;justify-content:center;margin:0 auto;font-size:28px}'
            . '</style></head><body><div class="card"><div class="badge">' . ($paid ? '✓' : '…') . '</div>'
            . '<h1>' . e($title) . '</h1><p>' . e($desc) . '</p></div></body></html>';
        Response::html($body);
    }

    private function isNewer(string $newVersion, string $newBuild, string $curVersion, string $curBuild): bool
    {
        if ($newVersion === '') {
            return true;
        }
        if ($curVersion === '') {
            return true;
        }
        $cmp = version_compare($newVersion, $curVersion);
        if ($cmp > 0) {
            return true;
        }
        if ($cmp === 0 && $newBuild !== '' && $curBuild !== '' && version_compare($newBuild, $curBuild) > 0) {
            return true;
        }
        return false;
    }

    private function announcementPayload(array $row): array
    {
        $mode = (string) $row['mode'];
        $content = (string) $row['content'];
        $content = $mode === 'html' ? Sanitizer::html($content) : trim(strip_tags($content));
        $theme = (string) $row['theme_color'];
        if (!preg_match('/^#[0-9A-Fa-f]{6}$/', $theme)) {
            $theme = '#008577';
        }
        return [
            'id' => (int) $row['id'],
            'title' => (string) $row['title'],
            'content' => $content,
            'mode' => $mode,
            'smart_reminder' => (bool) $row['smart_reminder'],
            'cancelable' => (bool) $row['cancelable'],
            'theme_color' => $theme,
            'confirm_text' => (string) $row['confirm_text'],
            'confirm_action' => (string) $row['confirm_action'],
            'confirm_url' => (string) $row['confirm_url'],
            'cancel_text' => (string) $row['cancel_text'],
            'cancel_action' => (string) $row['cancel_action'],
            'cancel_url' => (string) $row['cancel_url'],
            'extra_text' => (string) $row['extra_text'],
            'extra_action' => (string) $row['extra_action'],
            'extra_url' => (string) $row['extra_url'],
        ];
    }

    private function updatePayload(array $row): array
    {
        return [
            'id' => (int) $row['id'],
            'title' => (string) $row['title'],
            'content' => trim(strip_tags((string) $row['content'])),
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
        ];
    }
}
