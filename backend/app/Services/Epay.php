<?php
declare(strict_types=1);

namespace App\Services;

use App\Core\Settings;

/**
 * 易支付（EPay）协议实现：MD5 签名、下单链接、异步回调验签。
 */
final class Epay
{
    public const PAY_TYPES = [
        'alipay' => '支付宝',
        'wxpay' => '微信',
        'qqpay' => 'QQ',
    ];

    /**
     * 易支付标准签名：剔除 sign / sign_type / 空值，按键名升序拼接 k=v&...，末尾直接拼密钥后 MD5。
     */
    public static function sign(array $params, string $key): string
    {
        $filtered = [];
        foreach ($params as $k => $v) {
            if ($k === 'sign' || $k === 'sign_type' || $v === '' || $v === null) {
                continue;
            }
            $filtered[$k] = (string) $v;
        }
        ksort($filtered);
        $pairs = [];
        foreach ($filtered as $k => $v) {
            $pairs[] = $k . '=' . $v;
        }
        return md5(implode('&', $pairs) . $key);
    }

    public static function verify(array $params, string $key): bool
    {
        $sign = (string) ($params['sign'] ?? '');
        if ($sign === '' || $key === '') {
            return false;
        }
        return hash_equals(self::sign($params, $key), strtolower($sign));
    }

    public static function enabled(): bool
    {
        return Settings::bool('epay_enabled')
            && trim((string) Settings::get('epay_gateway')) !== ''
            && trim((string) Settings::get('epay_pid')) !== ''
            && trim((string) Settings::get('epay_key')) !== '';
    }

    /** @return array<int,array{type:string,name:string}> */
    public static function channels(): array
    {
        $raw = (string) Settings::get('epay_channels', 'alipay,wxpay,qqpay');
        $list = [];
        foreach (explode(',', $raw) as $type) {
            $type = trim($type);
            if ($type !== '' && isset(self::PAY_TYPES[$type])) {
                $list[] = ['type' => $type, 'name' => self::PAY_TYPES[$type]];
            }
        }
        return $list;
    }

    public static function minAmount(): float
    {
        return max(0.01, (float) Settings::get('epay_min_amount', '1'));
    }

    public static function gateway(): string
    {
        return rtrim((string) Settings::get('epay_gateway'), '/');
    }

    public static function notifyUrl(): string
    {
        return api_base() . '/pay/epay/notify';
    }

    public static function returnUrl(): string
    {
        return api_base() . '/pay/epay/return';
    }

    /**
     * 生成收银台跳转地址
     */
    public static function buildPayUrl(string $orderNo, string $payType, float $amount, string $subject): string
    {
        $params = [
            'pid' => (string) Settings::get('epay_pid'),
            'type' => $payType,
            'out_trade_no' => $orderNo,
            'notify_url' => self::notifyUrl(),
            'return_url' => self::returnUrl(),
            'name' => $subject,
            'money' => number_format($amount, 2, '.', ''),
        ];
        $params['sign'] = self::sign($params, (string) Settings::get('epay_key'));
        $params['sign_type'] = 'MD5';
        return self::gateway() . '/submit.php?' . http_build_query($params);
    }
}
