# 星云云控后台部署文档

适用版本：v1.0.0 起  
技术栈：PHP 8.2+（FPM）+ MySQL 8.0+ + Nginx + PHPMailer  
后台入口：`https://你的域名/ioccoi`　API 前缀：`https://你的域名/api`　安装向导：`https://你的域名/install`

---

## 1. 环境要求

| 组件 | 要求 | 说明 |
| --- | --- | --- |
| PHP | 8.2 及以上（CLI + FPM） | 需要扩展：`pdo_mysql`、`mbstring`、`curl`、`zip`、`xml`、`gd`、`openssl`、`json`、`fileinfo` |
| MySQL | 8.0 及以上（MariaDB 10.6+ 兼容） | 字符集 `utf8mb4` |
| Nginx | 1.18+ | 站点根目录指向 `backend/public` |
| Composer | 2.x | 仅用于安装 PHPMailer |
| HTTPS | 必须 | App 与注入客户端均通过 HTTPS 访问；后台会话 Cookie 在 HTTPS 下带 `Secure` |

Ubuntu 22.04 安装示例：

```bash
sudo apt update
sudo apt install -y nginx mysql-server php8.2-fpm php8.2-cli php8.2-mysql php8.2-mbstring \
  php8.2-curl php8.2-zip php8.2-xml php8.2-gd php8.2-openssl composer unzip
```

> 若发行版默认 PHP 版本低于 8.2，请先添加 ondrej/php 源安装 8.2。

---

## 2. 上传代码与安装依赖

```bash
# 站点目录（示例）
sudo mkdir -p /var/www/xingyun
sudo chown -R $USER:www-data /var/www/xingyun
cd /var/www/xingyun

# 上传或解压 xingyun-backend-v1.0.0.zip 到 backend/
unzip xingyun-backend-v1.0.0.zip -d backend

cd backend
composer install --no-dev --optimize-autoloader --no-interaction
```

`composer install` 会在 `backend/vendor/` 安装 PHPMailer。若服务器无法访问外网，可在本地执行后随包上传 `vendor/`。

目录说明：

```
backend/
  app/            核心代码（控制器、服务、核心类、路由）
  bin/            CLI：create-admin.php 创建/重置管理员，cleanup.php 定时清理
  config/         运行配置目录（安装向导要求可写，随包保留 .gitkeep）
  public/         Web 根目录：index.php 入口、router.php（仅 php -S 本地用）
  storage/        运行数据：logs/、cache/、uploads/feedback/、install.lock
  tests/          run.php 端到端测试脚本
  views/          安装向导与后台页面模板
  schema.sql      数据库结构（安装向导会自动导入）
  composer.json   PHPMailer 依赖
  .env.example    环境变量示例
  README-DEPLOY.md
```

---

## 3. 目录权限与环境文件

```bash
cd /var/www/xingyun/backend

# 运行数据目录交给 PHP-FPM 用户（storage/ 存日志与上传，config/ 由安装向导检查可写）
sudo chown -R www-data:www-data storage config
sudo chmod -R 775 storage config

# 安装向导需要写入 .env：预先创建并交给 PHP-FPM 用户
cp .env.example .env
sudo chown www-data:www-data .env
sudo chmod 660 .env

# 安装期间需要 www-data 能在 backend 根目录写入 .env（替换方式写入）
sudo chown www-data:www-data /var/www/xingyun/backend
```

安装完成后 `.env` 会被自动设为 `0600`，可把 `backend` 目录收紧为 `755`（`storage/` 与 `config/` 仍需对 PHP-FPM 用户可写）：

```bash
sudo chown root:www-data /var/www/xingyun/backend
sudo chmod 755 /var/www/xingyun/backend
```

`.env` 关键项（安装向导会自动生成/覆盖）：

| 键 | 说明 |
| --- | --- |
| `APP_NAME` / `APP_URL` | 站点名称与站点地址（如 `https://ios.iocc.uno`） |
| `APP_ENV` / `APP_DEBUG` | 生产环境保持 `production` / `false` |
| `APP_KEY` | 64 位随机十六进制密钥，用于验证码 HMAC；安装向导自动生成，**不要泄露** |
| `INSTALLED` | 安装完成后为 `true`；需同时存在 `storage/install.lock` 才视为已安装 |
| `DB_HOST` / `DB_PORT` / `DB_NAME` / `DB_USER` / `DB_PASS` | 数据库连接 |

---

## 4. 数据库准备

方式 A（推荐）：安装向导自动建库。给安装时填写的数据库账号授予 `CREATE` 权限，向导会执行 `CREATE DATABASE IF NOT EXISTS ... utf8mb4` 并导入 `schema.sql`。

方式 B：手动建库后由向导导入表结构：

```sql
CREATE DATABASE IF NOT EXISTS `xingyun` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'xingyun'@'127.0.0.1' IDENTIFIED BY '请替换为强密码';
GRANT ALL PRIVILEGES ON `xingyun`.* TO 'xingyun'@'127.0.0.1';
FLUSH PRIVILEGES;
```

安装向导会创建全部数据表并写入默认渠道 `default` 与基础设置。

---

## 5. Nginx 配置

```nginx
server {
    listen 80;
    server_name ios.iocc.uno;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl http2;
    server_name ios.iocc.uno;

    ssl_certificate     /etc/letsencrypt/live/ios.iocc.uno/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/ios.iocc.uno/privkey.pem;

    root /var/www/xingyun/backend/public;
    index index.php;
    charset utf-8;

    # 反馈最多 3 张图片，单请求限制 12MB 足够
    client_max_body_size 12m;

    access_log /var/log/nginx/xingyun.access.log;
    error_log  /var/log/nginx/xingyun.error.log;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location ~ \.php$ {
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
        fastcgi_param HTTPS on;
        fastcgi_pass unix:/run/php/php8.2-fpm.sock;
        fastcgi_read_timeout 60s;
    }

    # 兜底：禁止访问隐藏文件与后端敏感目录（站点根已是 public，此为纵深防御）
    location ~ /\. { deny all; }
    location ~* \.(env|sql|lock|md|json|log)$ { deny all; }
}
```

> `/uploads/feedback/YYYYMM/<32位hex>.(jpg|png|webp|gif)` 由 `public/index.php` 读取 `storage/uploads/feedback/` 输出，无需额外 location。

**使用 Apache / 宝塔 Apache 时**：站点根目录同样指向 `backend/public`，开启 `mod_rewrite` 并将站点 `AllowOverride` 设为 `All`；包内已提供 `public/.htaccess`，会自动把 `/install`、`/ioccoi`、`/api` 交给 `public/index.php`。若使用宝塔 Nginx，请在“伪静态”中粘贴上面 `location / { try_files ... }` 对应规则（即 `try_files $uri $uri/ /index.php?$query_string;`），否则访问 `/ioccoi` 会返回 404。

> 说明：`/ioccoi`、`/install`、`/api` 是 `public/index.php` 分发的前缀，不是磁盘上的同名文件夹，压缩包里没有 `ioccoi/` 目录属于正常结构。

检查并重载：

```bash
sudo nginx -t && sudo systemctl reload nginx
```

---

## 6. 可视化安装向导

浏览器访问 `https://你的域名/install`，按 7 步完成：

1. **环境检查**：PHP 版本与扩展、目录可写性（`storage/`、`.env`）。
2. **数据库**：填写主机、端口、库名、账号、密码，可点击“测试连接”；通过后自动建库并导入 `schema.sql`。
3. **管理员**：创建后台单管理员（用户名、邮箱、密码至少 8 位且含字母和数字）。
4. **站点与 API**：站点名称、站点地址（如 `https://ios.iocc.uno`）、API 地址（`https://ios.iocc.uno/api`）、默认渠道。
5. **邮件**：SMTP 配置（主机、端口、加密方式、账号、密码、发件人）；可先选择 `log` 驱动或直接跳过，稍后在后台“邮件设置”中配置。
6. **易支付**：可选，可跳过；填写网关、PID、KEY、支付通道、最低金额，稍后可在后台“易支付设置”修改。
7. **完成**：写入 `storage/install.lock` 与 `.env`（`INSTALLED=true`），安装入口自动锁定。

安全说明：

- 向导所有表单带 CSRF 校验，并对安装步骤做限流。
- 数据库密码只写入 `.env`（权限 600），不写入数据库或日志。
- 安装完成后再次访问 `/install` 会提示已安装并拒绝操作。
- 需要重新安装：删除 `storage/install.lock`，将 `.env` 中 `INSTALLED` 改为 `false` 后重新访问 `/install`（会覆盖管理员与站点设置，请先备份数据库）。

---

## 7. 后台管理

- 地址：`https://你的域名/ioccoi`
- 单管理员登录：用户名/邮箱 + 密码；同一 IP 15 分钟内最多 5 次失败尝试；会话 Cookie `xy_admin` 为 HttpOnly + Secure + SameSite=Lax。
- 页面：仪表盘、应用、应用统计、公告、升级、渠道、用户、邮件、更新日志、使用说明、反馈、易支付订单、易支付设置、系统设置、操作日志。
- 接口权限：管理后台接口默认仅管理员 Token/Cookie 可访问；为支持 App 端同步配置，启用状态的 App 用户 Token 可调用 `POST/PUT/DELETE /api/admin/apps`、`GET/POST/PUT /api/admin/announcements`、`GET/POST/PUT /api/admin/updates` 与 `GET /api/admin/stats/apps`。`GET /api/admin/apps`、公告/升级删除、渠道、用户、设置、日志等仍仅管理员可访问。
- 忘记密码或需要重建管理员：

```bash
cd /var/www/xingyun/backend
sudo -u www-data php bin/create-admin.php <用户名> <邮箱> <密码>
# 或交互式：sudo -u www-data php bin/create-admin.php
```

---

## 8. 邮件与验证码

- 后台“邮件设置”可选择 `smtp`（PHPMailer）或 `log`（写入 `storage/logs/mail.log`，仅用于测试，不真正发信）。
- 验证码规则：6 位数字、5 分钟有效、只存 HMAC 哈希、同一邮箱 60 秒冷却、24 小时最多 10 次、同一 IP 每小时最多 20 次、最多 5 次尝试。
- 注册/重置密码统一由 `/api/auth/send-code` 发送；登录失败统一提示“邮箱或密码错误”，不暴露邮箱是否存在。
- SMTP 建议使用 465 端口 SSL 或 587 端口 STARTTLS，并使用独立发信账号。

---

## 9. 易支付（支持作者）

后台“易支付设置”：

| 配置 | 说明 |
| --- | --- |
| 开关 | 关闭后 App“支持作者”页显示暂未开启 |
| 网关地址 | 易支付站点根地址，如 `https://pay.example.com`（不含 `/submit.php`） |
| PID / KEY | 易支付商户号与密钥（KEY 仅存数据库 settings，接口与日志均脱敏） |
| 支付通道 | 逗号分隔，如 `alipay,wxpay,qqpay` |
| 最低金额 | 默认 1 元 |

回调地址（在易支付商户后台无需单独配置，下单时已携带）：

- 异步通知：`https://你的域名/api/pay/epay/notify`
- 同步返回：`https://你的域名/api/pay/epay/return`

处理逻辑：

- 下单：服务端生成 `XY` 前缀订单号，按易支付标准 MD5 规则签名，返回收银台链接；App 用 `SFSafariViewController` 打开并轮询订单状态。
- 回调：校验签名 → 校验金额与订单金额一致 → 幂等更新为 `paid`（已支付订单重复回调直接返回成功）→ 记录原始回调与时间。
- 支付结果以服务端异步回调为准，客户端只做展示。

---

## 10. 定时任务

建议每小时清理过期数据（验证码、Token、会话、限流计数、超时未支付订单、180 天前日志/事件）：

```cron
0 * * * * www-data cd /var/www/xingyun/backend && /usr/bin/php bin/cleanup.php >> storage/logs/cleanup.log 2>&1
```

---

## 11. 安全加固清单

- 全站 HTTPS，HTTP 301 跳转；定期续期证书。
- `APP_DEBUG=false`，`APP_ENV=production`；`APP_KEY` 不泄露、不入库、不进 Git。
- `.env` 权限 600，属主为 PHP-FPM 用户；`storage/` 不可被 Web 直接访问。
- `storage/install.lock` 存在时 `/install` 自动锁定；上线后确认文件存在。
- 后台路径 `/ioccoi` 可再加一层 Nginx IP 白名单或 Basic Auth（可选）。
- 数据库账号最小权限（仅 `xingyun` 库），仅监听 `127.0.0.1`。
- 日志脱敏：密码、验证码、Token、API Key、易支付 KEY、数据库密码不会写入日志。
- 反馈上传仅允许 jpg/png/webp/gif，按魔数校验并随机重命名，存储目录不在 Web 根内。
- 所有后台写操作带 CSRF 校验；接口按 IP/邮箱/设备限流。
- 定期备份数据库与 `storage/uploads/`。

---

## 12. 备份、升级与排障

备份：

```bash
mysqldump -u xingyun -p --single-transaction xingyun | gzip > xingyun-$(date +%F).sql.gz
tar -czf xingyun-storage-$(date +%F).tar.gz -C /var/www/xingyun/backend storage/uploads
```

升级：

1. 备份数据库与 `storage/`。
2. 覆盖代码（保留 `.env`、`storage/`、`vendor/` 可重新 `composer install`）。
3. 如有 `schema.sql` 变更，按发布说明执行对应 SQL（新增表均为 `CREATE TABLE IF NOT EXISTS`）。
4. `sudo systemctl reload php8.2-fpm`。

排障：

| 现象 | 排查 |
| --- | --- |
| 访问 500 | 查看 `storage/logs/app-YYYY-MM-DD.log`、Nginx/PHP-FPM 日志；确认 `storage/` 可写、`vendor/` 已安装 |
| 安装页提示已安装 | 删除 `storage/install.lock` 并把 `.env` 的 `INSTALLED` 改为 `false`（先备份） |
| 收不到验证码 | 后台邮件设置检查 SMTP；先用 `log` 驱动查看 `storage/logs/mail.log`；检查服务器 25/465/587 出站 |
| 反馈图片上传 413 | 调大 Nginx `client_max_body_size` 与 PHP `upload_max_filesize`/`post_max_size` |
| 易支付回调未生效 | 确认网关可达 `https://域名/api/pay/epay/notify`，KEY 与易支付后台一致；查看 `storage/logs/app-*.log` 中 `epay notify` 记录 |
| 接口返回 429 | 触发了限流（验证码、登录、`/api/app/config` 等），等待窗口重置 |

---

## 13. 本地开发与自动化测试

```bash
cd backend
composer install
# 准备一个可用的 MySQL 账号后：
TEST_DB_ROOT_USER=xy TEST_DB_ROOT_PASS=xxxx php tests/run.php
```

测试脚本会：重置测试库 → 走完 7 步安装向导 → 管理员登录 → 应用/公告/升级 CRUD → 注入客户端 `/api/app/config` 与限流 → 用户注册/登录/重置密码（读取 `storage/logs/mail.log` 验证码）→ 反馈（文字/图片/回复红点/越权）→ 更新日志与使用说明（Markdown/HTML 过滤）→ 易支付下单/验签/回调幂等/金额校验 → App 用户 Token 同步应用/公告/升级 → 用户禁用/恢复 → 系统设置 → 后台全部页面与 CSRF → 退出登录。

本地临时运行（不要用于生产）：

```bash
php -S 127.0.0.1:8088 -t public public/router.php
```

---

## 14. 免责声明

本后台仅用于自用应用管理与学习研究。使用者应确保所管理的应用、证书与分发行为合法合规，并遵守所在地区法律法规及 Apple 相关协议。因使用本软件产生的任何纠纷与损失，由使用者自行承担。
