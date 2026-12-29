<?php
declare(strict_types=1);

namespace App\Core;

use Throwable;

final class Settings
{
    private static ?array $cache = null;

    /** @return array<string,string> */
    public static function all(): array
    {
        if (self::$cache !== null) {
            return self::$cache;
        }
        self::$cache = [];
        try {
            foreach (Db::rows('SELECT `key`, `value` FROM settings') as $row) {
                self::$cache[(string) $row['key']] = (string) $row['value'];
            }
        } catch (Throwable) {
            self::$cache = [];
        }
        return self::$cache;
    }

    public static function get(string $key, mixed $default = ''): mixed
    {
        $all = self::all();
        return array_key_exists($key, $all) ? $all[$key] : $default;
    }

    public static function bool(string $key, bool $default = false): bool
    {
        $all = self::all();
        if (!array_key_exists($key, $all)) {
            return $default;
        }
        return in_array(strtolower($all[$key]), ['1', 'true', 'yes', 'on'], true);
    }

    public static function set(string $key, string $value): void
    {
        Db::exec(
            'INSERT INTO settings (`key`, `value`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)',
            [$key, $value]
        );
        self::all();
        self::$cache[$key] = $value;
    }

    /** @param array<string,string> $values */
    public static function setMany(array $values): void
    {
        foreach ($values as $key => $value) {
            self::set((string) $key, (string) $value);
        }
    }

    public static function clear(): void
    {
        self::$cache = null;
    }
}
