<?php
declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Db;
use App\Core\Logger;
use App\Core\Markdown;
use App\Core\RateLimit;
use App\Core\Request;
use App\Core\Response;
use App\Core\Sanitizer;
use App\Services\Epay;

/**
 * App 端内容接口：更新日志、使用说明、问题反馈、支持作者
 */
final class AppContentController
{
    private const FEEDBACK_TYPES = ['bug', 'feature', 'other'];
    private const MAX_IMAGES = 3;
    private const MAX_IMAGE_BYTES = 3 * 1024 * 1024;
    private const IMAGE_MIMES = [
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
    ];

    public function changelogs(): never
    {
        $rows = Db::rows(
            "SELECT id, version, title, summary, cover_url, released_at, pinned FROM changelogs
             WHERE status = 'published' ORDER BY pinned DESC, released_at DESC, id DESC LIMIT 100"
        );
        $list = array_map(static fn(array $r): array => [
            'id' => (int) $r['id'],
            'version' => (string) $r['version'],
            'title' => (string) $r['title'],
            'summary' => (string) $r['summary'],
            'cover_url' => (string) $r['cover_url'],
            'released_at' => (string) $r['released_at'],
            'pinned' => (bool) $r['pinned'],
        ], $rows);
        Response::ok(['list' => $list]);
    }

    public function changelog(string $id): never
    {
        $row = Db::row("SELECT * FROM changelogs WHERE id = ? AND status = 'published' LIMIT 1", [(int) $id]);
        if (!$row) {
            Response::fail('更新日志不存在', 404, 404);
        }
        Response::ok($this->docPayload($row, true));
    }

    public function helpList(): never
    {
        $rows = Db::rows(
            "SELECT id, title, category, sort_order FROM help_docs WHERE status = 'published' ORDER BY sort_order ASC, id ASC"
        );
        $list = array_map(static fn(array $r): array => [
            'id' => (int) $r['id'],
            'title' => (string) $r['title'],
            'category' => (string) $r['category'],
            'sort_order' => (int) $r['sort_order'],
        ], $rows);
        Response::ok(['list' => $list]);
    }

    public function helpDoc(string $id): never
    {
        $row = Db::row("SELECT * FROM help_docs WHERE id = ? AND status = 'published' LIMIT 1", [(int) $id]);
        if (!$row) {
            Response::fail('文档不存在', 404, 404);
        }
        Response::ok($this->docPayload($row, false));
    }

    public function feedbackList(): never
    {
        $user = Auth::requireUser();
        $rows = Db::rows(
            'SELECT f.*, (SELECT COUNT(*) FROM feedback_replies r WHERE r.feedback_id = f.id) AS reply_count
             FROM feedbacks f WHERE f.user_id = ? ORDER BY f.id DESC LIMIT 100',
            [$user['id']]
        );
        $list = [];
        foreach ($rows as $row) {
            $list[] = [
                'id' => (int) $row['id'],
                'ticket_no' => (string) $row['ticket_no'],
                'type' => (string) $row['type'],
                'content' => (string) $row['content'],
                'status' => (string) $row['status'],
                'reply_count' => (int) $row['reply_count'],
                'has_new_reply' => $this->hasNewReply($row),
                'created_at' => (string) $row['created_at'],
                'updated_at' => (string) $row['updated_at'],
            ];
        }
        Response::ok(['list' => $list]);
    }

    public function feedbackCreate(): never
    {
        $user = Auth::requireUser();
        if (!RateLimit::attempt('feedback:user:' . $user['id'], 10, 3600)) {
            Response::fail('提交过于频繁，请稍后再试', 429, 429);
        }
        $type = Request::str('type', 'other');
        $content = Request::str('content');
        $contact = Request::str('contact', (string) $user['email'], 190);
        if (!in_array($type, self::FEEDBACK_TYPES, true)) {
            Response::fail('反馈类型不正确', 422, 422);
        }
        $length = mb_strlen($content);
        if ($length === 0) {
            Response::fail('请填写反馈内容', 422, 422);
        }
        if ($length > 2000) {
            Response::fail('反馈内容不能超过 2000 字', 422, 422);
        }
        if ($contact !== '' && mb_strlen($contact) > 190) {
            Response::fail('联系方式过长', 422, 422);
        }

        $files = Request::files('images');
        if (count($files) > self::MAX_IMAGES) {
            Response::fail('最多上传 3 张图片', 422, 422);
        }
        $saved = [];
        try {
            foreach ($files as $file) {
                $saved[] = $this->storeImage($file);
            }
            $ticketNo = 'FB' . date('Ymd') . strtoupper(bin2hex(random_bytes(3)));
            $feedbackId = Db::transaction(function () use ($user, $type, $content, $contact, $ticketNo, $saved): int {
                $id = Db::insert(
                    'INSERT INTO feedbacks (ticket_no, user_id, type, content, contact, status, created_at, updated_at)
                     VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
                    [$ticketNo, $user['id'], $type, $content, $contact, 'pending', now(), now()]
                );
                foreach ($saved as $img) {
                    Db::exec(
                        'INSERT INTO feedback_images (feedback_id, path, mime, size, created_at) VALUES (?, ?, ?, ?, ?)',
                        [$id, $img['path'], $img['mime'], $img['size'], now()]
                    );
                }
                return $id;
            });
        } catch (\Throwable $e) {
            foreach ($saved as $img) {
                @unlink(storage_path('uploads/' . $img['path']));
            }
            Logger::error('feedback create failed: ' . $e->getMessage());
            Response::fail('提交失败，请稍后重试', 500, 500);
        }
        Response::ok(['id' => $feedbackId, 'ticket_no' => $ticketNo, 'status' => 'pending'], '反馈已提交');
    }

    public function feedbackDetail(string $id): never
    {
        $user = Auth::requireUser();
        $row = Db::row('SELECT * FROM feedbacks WHERE id = ? AND user_id = ? LIMIT 1', [(int) $id, $user['id']]);
        if (!$row) {
            Response::fail('反馈不存在', 404, 404);
        }
        $hasNew = $this->hasNewReply($row);
        Db::exec('UPDATE feedbacks SET user_viewed_at = ? WHERE id = ?', [now(), $row['id']]);
        $replies = Db::rows(
            'SELECT id, content, created_at FROM feedback_replies WHERE feedback_id = ? ORDER BY id ASC',
            [$row['id']]
        );
        $images = Db::rows('SELECT path, mime FROM feedback_images WHERE feedback_id = ? ORDER BY id ASC', [$row['id']]);
        Response::ok([
            'id' => (int) $row['id'],
            'ticket_no' => (string) $row['ticket_no'],
            'type' => (string) $row['type'],
            'content' => (string) $row['content'],
            'contact' => (string) $row['contact'],
            'status' => (string) $row['status'],
            'has_new_reply' => $hasNew,
            'created_at' => (string) $row['created_at'],
            'updated_at' => (string) $row['updated_at'],
            'images' => array_map(fn(array $i): array => ['url' => $this->uploadUrl((string) $i['path']), 'mime' => (string) $i['mime']], $images),
            'replies' => array_map(static fn(array $r): array => [
                'id' => (int) $r['id'],
                'content' => (string) $r['content'],
                'created_at' => (string) $r['created_at'],
            ], $replies),
        ]);
    }

    public function supportConfig(): never
    {
        $channels = Epay::channels();
        Response::ok([
            'enabled' => Epay::enabled() && $channels !== [],
            'min_amount' => Epay::minAmount(),
            'amounts' => [5, 10, 20, 50],
            'channels' => $channels,
            'remark_max' => 100,
        ]);
    }

    public function supportOrderCreate(): never
    {
        $user = Auth::requireUser();
        if (!Epay::enabled()) {
            Response::fail('支付功能暂未开启', 403, 403);
        }
        $amount = round((float) Request::input('amount', 0), 2);
        $payType = Request::str('pay_type');
        $remark = Request::str('remark', '', 100);
        $allowedTypes = array_column(Epay::channels(), 'type');
        if ($amount <= 0 || $amount > 100000) {
            Response::fail('金额不正确', 422, 422);
        }
        if ($amount < Epay::minAmount()) {
            Response::fail('最低支持金额为 ' . Epay::minAmount() . ' 元', 422, 422);
        }
        if (!in_array($payType, $allowedTypes, true)) {
            Response::fail('支付方式不可用', 422, 422);
        }
        if (!RateLimit::attempt('order:user:' . $user['id'], 20, 3600)) {
            Response::fail('下单过于频繁，请稍后再试', 429, 429);
        }
        $orderNo = 'XY' . date('YmdHis') . strtoupper(bin2hex(random_bytes(3)));
        Db::insert(
            'INSERT INTO support_orders (order_no, user_id, amount, pay_type, remark, status, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [$orderNo, $user['id'], number_format($amount, 2, '.', ''), $payType, $remark, 'pending', now()]
        );
        $payUrl = Epay::buildPayUrl($orderNo, $payType, $amount, '支持作者 - ' . (string) setting('site_name', '星云云控'));
        Response::ok([
            'order_no' => $orderNo,
            'amount' => number_format($amount, 2, '.', ''),
            'pay_type' => $payType,
            'status' => 'pending',
            'pay_url' => $payUrl,
        ], '订单已创建');
    }

    public function supportOrders(): never
    {
        $user = Auth::requireUser();
        $rows = Db::rows(
            'SELECT order_no, amount, pay_type, remark, status, created_at, paid_at FROM support_orders
             WHERE user_id = ? ORDER BY id DESC LIMIT 100',
            [$user['id']]
        );
        Response::ok(['list' => array_map([$this, 'orderPayload'], $rows)]);
    }

    public function supportOrder(string $orderNo): never
    {
        $user = Auth::requireUser();
        $row = Db::row(
            'SELECT order_no, amount, pay_type, remark, status, created_at, paid_at FROM support_orders
             WHERE order_no = ? AND user_id = ? LIMIT 1',
            [$orderNo, $user['id']]
        );
        if (!$row) {
            Response::fail('订单不存在', 404, 404);
        }
        Response::ok($this->orderPayload($row));
    }

    private function orderPayload(array $row): array
    {
        return [
            'order_no' => (string) $row['order_no'],
            'amount' => (string) $row['amount'],
            'pay_type' => (string) $row['pay_type'],
            'pay_type_name' => Epay::PAY_TYPES[(string) $row['pay_type']] ?? (string) $row['pay_type'],
            'remark' => (string) $row['remark'],
            'status' => (string) $row['status'],
            'created_at' => (string) $row['created_at'],
            'paid_at' => $row['paid_at'],
        ];
    }

    private function docPayload(array $row, bool $isChangelog): array
    {
        $content = (string) ($row['content'] ?? '');
        $format = (string) ($row['content_format'] ?? 'markdown');
        $html = $format === 'html' ? Sanitizer::html($content) : Sanitizer::html(Markdown::toHtml($content));
        $payload = [
            'id' => (int) $row['id'],
            'title' => (string) $row['title'],
            'content' => $content,
            'content_format' => $format,
            'content_html' => $html,
        ];
        if ($isChangelog) {
            $payload += [
                'version' => (string) $row['version'],
                'summary' => (string) $row['summary'],
                'cover_url' => (string) $row['cover_url'],
                'released_at' => (string) $row['released_at'],
                'pinned' => (bool) $row['pinned'],
            ];
        } else {
            $payload += [
                'category' => (string) $row['category'],
                'sort_order' => (int) $row['sort_order'],
            ];
        }
        return $payload;
    }

    private function hasNewReply(array $feedback): bool
    {
        $lastReply = Db::value('SELECT MAX(created_at) FROM feedback_replies WHERE feedback_id = ?', [$feedback['id']]);
        if ($lastReply === null) {
            return false;
        }
        if (($feedback['user_viewed_at'] ?? null) === null) {
            return true;
        }
        return strtotime((string) $lastReply) > strtotime((string) $feedback['user_viewed_at']);
    }

    /**
     * @param array{name:string,type:string,tmp_name:string,error:int,size:int} $file
     * @return array{path:string,mime:string,size:int}
     */
    private function storeImage(array $file): array
    {
        if ($file['error'] !== UPLOAD_ERR_OK) {
            throw new \RuntimeException('图片上传失败');
        }
        if ($file['size'] <= 0 || $file['size'] > self::MAX_IMAGE_BYTES) {
            throw new \RuntimeException('单张图片不能超过 3MB');
        }
        $finfo = new \finfo(FILEINFO_MIME_TYPE);
        $mime = (string) $finfo->file($file['tmp_name']);
        if (!isset(self::IMAGE_MIMES[$mime])) {
            throw new \RuntimeException('仅支持 JPG / PNG / WebP / GIF 图片');
        }
        if (@getimagesize($file['tmp_name']) === false) {
            throw new \RuntimeException('图片文件无效');
        }
        $relativeDir = 'feedback/' . date('Ym');
        $absoluteDir = storage_path('uploads/' . $relativeDir);
        if (!is_dir($absoluteDir) && !mkdir($absoluteDir, 0750, true) && !is_dir($absoluteDir)) {
            throw new \RuntimeException('无法创建上传目录');
        }
        $name = bin2hex(random_bytes(16)) . '.' . self::IMAGE_MIMES[$mime];
        $target = $absoluteDir . '/' . $name;
        if (!move_uploaded_file($file['tmp_name'], $target)) {
            throw new \RuntimeException('图片保存失败');
        }
        @chmod($target, 0640);
        return ['path' => $relativeDir . '/' . $name, 'mime' => $mime, 'size' => (int) $file['size']];
    }

    private function uploadUrl(string $path): string
    {
        $site = rtrim((string) setting('site_url', ''), '/');
        if ($site === '') {
            $site = rtrim((string) env('APP_URL', ''), '/');
        }
        return $site . '/uploads/' . $path;
    }
}
