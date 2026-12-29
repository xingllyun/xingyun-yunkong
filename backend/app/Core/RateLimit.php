<?php
declare(strict_types=1);

namespace App\Core;

/**
 * 基于数据库固定窗口的限流器。
 */
final class RateLimit
{
    /**
     * 记录一次访问，返回是否仍然允许。
     *
     * @param string $bucket 限流桶（例如 "sendcode:ip:1.2.3.4"）
     * @param int $limit 窗口内最大次数
     * @param int $window 窗口秒数
     */
    public static function attempt(string $bucket, int $limit, int $window): bool
    {
        $bucket = mb_substr($bucket, 0, 190);
        $now = time();
        $resetAt = $now + $window;
        try {
            Db::exec(
                'INSERT INTO rate_limits (bucket, hits, reset_at) VALUES (?, 1, ?)
                 ON DUPLICATE KEY UPDATE
                   hits = IF(reset_at <= VALUES(reset_at) - ?, 1, hits + 1),
                   reset_at = IF(reset_at <= VALUES(reset_at) - ?, VALUES(reset_at), reset_at)',
                [$bucket, $resetAt, $window, $window]
            );
            $hits = (int) Db::value('SELECT hits FROM rate_limits WHERE bucket = ?', [$bucket]);
            return $hits <= $limit;
        } catch (\Throwable $e) {
            Logger::error('rate limit failed: ' . $e->getMessage());
            return true;
        }
    }

    /**
     * 仅检查是否已达上限，不计数。
     */
    public static function blocked(string $bucket, int $limit): bool
    {
        try {
            $row = Db::row('SELECT hits, reset_at FROM rate_limits WHERE bucket = ?', [mb_substr($bucket, 0, 190)]);
            if (!$row) {
                return false;
            }
            return (int) $row['reset_at'] > time() && (int) $row['hits'] >= $limit;
        } catch (\Throwable) {
            return false;
        }
    }

    public static function clear(string $bucket): void
    {
        Db::exec('DELETE FROM rate_limits WHERE bucket = ?', [mb_substr($bucket, 0, 190)]);
    }
}
