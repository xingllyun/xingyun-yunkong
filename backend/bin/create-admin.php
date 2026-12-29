#!/usr/bin/env php
<?php
declare(strict_types=1);

/**
 * 命令行创建 / 重置后台管理员（可视化安装器的兜底方案）
 *
 * 用法：
 *   php bin/create-admin.php <username> <email> <password>
 *   php bin/create-admin.php            # 交互式输入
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

$args = array_slice($argv, 1);
if (count($args) >= 3) {
    [$username, $email, $password] = [$args[0], $args[1], $args[2]];
} else {
    echo "创建 / 重置后台管理员\n";
    echo "用户名: ";
    $username = trim((string) fgets(STDIN));
    echo "邮箱: ";
    $email = normalize_email((string) fgets(STDIN));
    echo "密码（至少 8 位，含字母和数字）: ";
    $password = trim((string) fgets(STDIN));
}

if (!preg_match('/^[A-Za-z0-9_]{3,32}$/', $username)) {
    fwrite(STDERR, "用户名需为 3-32 位字母、数字或下划线\n");
    exit(1);
}
if (!valid_email($email)) {
    fwrite(STDERR, "邮箱格式不正确\n");
    exit(1);
}
if ($problem = password_problem($password)) {
    fwrite(STDERR, $problem . "\n");
    exit(1);
}

try {
    $existing = Db::row('SELECT id FROM admins WHERE username = ? OR email = ? LIMIT 1', [$username, $email]);
    if ($existing) {
        Db::exec('UPDATE admins SET username = ?, email = ?, password_hash = ? WHERE id = ?', [
            $username, $email, hash_password($password), $existing['id'],
        ]);
        echo "已更新管理员 #{$existing['id']}：{$username} <{$email}>\n";
    } else {
        $id = Db::insert(
            'INSERT INTO admins (username, email, password_hash, created_at) VALUES (?, ?, ?, ?)',
            [$username, $email, hash_password($password), now()]
        );
        echo "已创建管理员 #{$id}：{$username} <{$email}>\n";
    }
} catch (Throwable $e) {
    fwrite(STDERR, '操作失败：' . $e->getMessage() . "\n");
    exit(1);
}
