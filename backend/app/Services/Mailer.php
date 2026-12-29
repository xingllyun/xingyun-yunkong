<?php
declare(strict_types=1);

namespace App\Services;

use App\Core\Logger;
use App\Core\Settings;

/**
 * 邮件发送：生产环境使用 PHPMailer + SMTP；本地/测试可用 log 驱动（写入 storage/logs/mail.log）。
 */
final class Mailer
{
    public static function driver(): string
    {
        return (string) Settings::get('mail_driver', 'smtp');
    }

    public static function configured(): bool
    {
        if (self::driver() === 'log') {
            return true;
        }
        return Settings::bool('mail_enabled')
            && trim((string) Settings::get('mail_host')) !== ''
            && trim((string) Settings::get('mail_from')) !== '';
    }

    public static function send(string $to, string $subject, string $html): bool
    {
        if (!self::configured()) {
            Logger::error('mail not configured');
            return false;
        }
        if (self::driver() === 'log') {
            $dir = storage_path('logs');
            if (!is_dir($dir)) {
                @mkdir($dir, 0750, true);
            }
            $entry = sprintf(
                "==== %s ====\nTo: %s\nSubject: %s\n%s\n\n",
                date('Y-m-d H:i:s'),
                $to,
                $subject,
                $html
            );
            return file_put_contents($dir . '/mail.log', $entry, FILE_APPEND | LOCK_EX) !== false;
        }
        return self::sendSmtp($to, $subject, $html);
    }

    public static function sendCode(string $to, string $code): bool
    {
        $site = (string) Settings::get('site_name', '星云云控');
        $subject = $site . ' 邮箱验证码';
        $html = '<div style="font-family:-apple-system,BlinkMacSystemFont,\'Segoe UI\',sans-serif;font-size:15px;color:#222;line-height:1.7">'
            . '<p>你好，</p>'
            . '<p>你的 ' . e($site) . ' 验证码是 <strong style="font-size:22px;letter-spacing:3px;color:#008577">' . e($code) . '</strong>，5 分钟内有效。</p>'
            . '<p style="color:#888">如果这不是你本人的操作，请忽略本邮件。</p>'
            . '</div>';
        return self::send($to, $subject, $html);
    }

    private static function sendSmtp(string $to, string $subject, string $html): bool
    {
        $autoload = BASE_PATH . '/vendor/autoload.php';
        if (!is_file($autoload)) {
            Logger::error('PHPMailer not installed: run composer install');
            return false;
        }
        require_once $autoload;
        if (!class_exists(\PHPMailer\PHPMailer\PHPMailer::class)) {
            Logger::error('PHPMailer class missing');
            return false;
        }
        $mail = new \PHPMailer\PHPMailer\PHPMailer(true);
        try {
            $mail->isSMTP();
            $mail->CharSet = 'UTF-8';
            $mail->Host = (string) Settings::get('mail_host');
            $mail->Port = (int) Settings::get('mail_port', 465);
            $mail->SMTPAuth = trim((string) Settings::get('mail_user')) !== '';
            $mail->Username = (string) Settings::get('mail_user');
            $mail->Password = (string) Settings::get('mail_pass');
            $secure = strtolower((string) Settings::get('mail_secure', 'ssl'));
            if (in_array($secure, ['ssl', 'tls'], true)) {
                $mail->SMTPSecure = $secure === 'ssl'
                    ? \PHPMailer\PHPMailer\PHPMailer::ENCRYPTION_SMTPS
                    : \PHPMailer\PHPMailer\PHPMailer::ENCRYPTION_STARTTLS;
            } else {
                $mail->SMTPSecure = '';
                $mail->SMTPAutoTLS = false;
            }
            $mail->SMTPTimeout = 10;
            $from = (string) Settings::get('mail_from');
            $mail->setFrom($from, (string) Settings::get('mail_from_name', '星云云控'));
            $mail->addAddress($to);
            $mail->isHTML(true);
            $mail->Subject = $subject;
            $mail->Body = $html;
            $mail->AltBody = strip_tags($html);
            return $mail->send();
        } catch (\Throwable $e) {
            Logger::error('smtp send failed: ' . $e->getMessage());
            return false;
        }
    }
}
