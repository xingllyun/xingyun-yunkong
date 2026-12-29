<?php
declare(strict_types=1);

namespace App\Core;

/**
 * 日志工具：所有日志写入 storage/logs，敏感字段自动脱敏。
 */
final class Logger
{
    private const REDACT_KEYS = ['password', 'code', 'token', 'api_key', 'apikey', 'secret', 'p12_pass', 'mail_pass', 'epay_key', 'private_key'];

    public static function info(string $message, array $context = []): void
    {
        self::write('INFO', $message, $context);
    }

    public static function error(string $message, array $context = []): void
    {
        self::write('ERROR', $message, $context);
    }

    public static function write(string $level, string $message, array $context = []): void
    {
        $dir = storage_path('logs');
        if (!is_dir($dir)) {
            @mkdir($dir, 0750, true);
        }
        $line = sprintf(
            "[%s] %s %s%s\n",
            date('Y-m-d H:i:s'),
            $level,
            $message,
            $context === [] ? '' : ' ' . json_encode(self::redact($context), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES)
        );
        @file_put_contents($dir . '/app-' . date('Y-m-d') . '.log', $line, FILE_APPEND | LOCK_EX);
    }

    public static function admin(int $adminId, string $action, string $detail = ''): void
    {
        try {
            Db::exec(
                'INSERT INTO admin_logs (admin_id, action, detail, ip, created_at) VALUES (?, ?, ?, ?, ?)',
                [$adminId, mb_substr($action, 0, 100), mb_substr($detail, 0, 500), client_ip(), now()]
            );
        } catch (\Throwable) {
            // 日志失败不影响主流程
        }
    }

    private static function redact(array $context): array
    {
        foreach ($context as $key => $value) {
            $lower = strtolower((string) $key);
            foreach (self::REDACT_KEYS as $needle) {
                if (str_contains($lower, $needle)) {
                    $context[$key] = '***';
                    continue 2;
                }
            }
            if (is_array($value)) {
                $context[$key] = self::redact($value);
            }
        }
        return $context;
    }
}
