<?php
/** @var int $step */
/** @var string|null $error */
/** @var string|null $success */
/** @var bool $finished */
/** @var array $checks */
/** @var array $data */

use App\Core\Csrf;

$db = $data['db'] ?? ['host' => '127.0.0.1', 'port' => '3306', 'name' => '', 'user' => '', 'pass' => ''];
$mail = $data['mail'] ?? ['host' => '', 'port' => 465, 'user' => '', 'secure' => 'ssl', 'from' => '', 'fromName' => '星云云控'];
$epay = $data['epay'] ?? ['gateway' => '', 'pid' => '', 'channels' => ['alipay', 'wxpay', 'qqpay'], 'minAmount' => 1];
$defaultSite = (is_https() ? 'https' : 'http') . '://' . ($_SERVER['HTTP_HOST'] ?? 'localhost');
$defaultSite = rtrim($defaultSite, '/');
$adminUsername = $data['username'] ?? '';
$adminEmail = $data['email'] ?? '';
$siteName = $data['site_name'] ?? '星云云控';
$siteUrl = $data['site_url'] ?? $defaultSite;
$apiUrl = $data['api_url'] ?? ($siteUrl . '/api');
?>
<?php if ($error): ?><div class="alert error"><?= e($error) ?></div><?php endif; ?>
<?php if ($success): ?><div class="alert success"><?= e($success) ?></div><?php endif; ?>

<?php if ($finished): ?>
    <div class="done-icon">✓</div>
    <h2>安装完成</h2>
    <p class="sub">星云云控已成功安装，安装入口已自动锁定（<code>storage/install.lock</code>）。</p>
    <div class="checks">
        <div class="check"><span>后台管理地址</span><code><?= e(rtrim($siteUrl, '/') . '/ioccoi') ?></code></div>
        <div class="check"><span>API 地址</span><code><?= e(rtrim($apiUrl, '/')) ?></code></div>
        <div class="check"><span>注入客户端配置</span><code><?= e(rtrim($apiUrl, '/')) ?>/app/config</code></div>
    </div>
    <div class="actions">
        <span></span>
        <a class="btn primary" href="/ioccoi">进入管理后台</a>
    </div>

<?php elseif ($step === 1): ?>
    <h2>环境检查</h2>
    <p class="sub">请确认服务器满足以下运行条件，全部通过后继续。</p>
    <div class="checks">
        <?php foreach ($checks as $check): ?>
            <div class="check">
                <div>
                    <?= e($check['label']) ?>
                    <small><?= e($check['detail']) ?></small>
                </div>
                <div class="<?= $check['ok'] ? 'ok' : 'bad' ?>"><?= $check['ok'] ? '通过' : '未通过' ?></div>
            </div>
        <?php endforeach; ?>
    </div>
    <form method="post" action="/install">
        <?= Csrf::field() ?>
        <input type="hidden" name="step" value="1">
        <div class="actions">
            <span></span>
            <button class="btn primary" type="submit" name="action" value="next">下一步</button>
        </div>
    </form>

<?php elseif ($step === 2): ?>
    <h2>数据库配置</h2>
    <p class="sub">填写 MySQL 8 / MariaDB 连接信息，数据库不存在时会自动创建。</p>
    <form method="post" action="/install">
        <?= Csrf::field() ?>
        <input type="hidden" name="step" value="2">
        <div class="row">
            <div>
                <label>数据库主机</label>
                <input type="text" name="db_host" value="<?= e($db['host']) ?>" required>
            </div>
            <div style="max-width:140px">
                <label>端口</label>
                <input type="text" name="db_port" value="<?= e($db['port']) ?>" required>
            </div>
        </div>
        <label>数据库名</label>
        <input type="text" name="db_name" value="<?= e($db['name']) ?>" placeholder="xingyun" required>
        <div class="row">
            <div>
                <label>用户名</label>
                <input type="text" name="db_user" value="<?= e($db['user']) ?>" required autocomplete="off">
            </div>
            <div>
                <label>密码</label>
                <input type="password" name="db_pass" value="" autocomplete="new-password" placeholder="请输入数据库密码">
            </div>
        </div>
        <label>表前缀</label>
        <input type="text" value="" disabled placeholder="v1 固定为空（数据表使用完整表名）">
        <div class="hint">数据库密码只会写入 <code>.env</code>（权限 600），不会显示在页面或日志中。</div>
        <div class="actions">
            <button class="btn secondary" type="submit" name="action" value="back">上一步</button>
            <div>
                <button class="btn link" type="submit" name="action" value="test">测试连接</button>
                <button class="btn primary" type="submit" name="action" value="next">下一步</button>
            </div>
        </div>
    </form>

<?php elseif ($step === 3): ?>
    <h2>创建管理员</h2>
    <p class="sub">后台为单管理员模式，后续不再开放前台注册。</p>
    <form method="post" action="/install">
        <?= Csrf::field() ?>
        <input type="hidden" name="step" value="3">
        <label>管理员用户名</label>
        <input type="text" name="username" value="<?= e($adminUsername) ?>" placeholder="3-32 位字母、数字或下划线" required>
        <label>管理员邮箱</label>
        <input type="email" name="email" value="<?= e($adminEmail) ?>" required>
        <div class="row">
            <div>
                <label>密码</label>
                <input type="password" name="password" placeholder="至少 8 位，含字母和数字" required>
            </div>
            <div>
                <label>确认密码</label>
                <input type="password" name="password_confirm" required>
            </div>
        </div>
        <div class="actions">
            <button class="btn secondary" type="submit" name="action" value="back">上一步</button>
            <button class="btn primary" type="submit" name="action" value="next">下一步</button>
        </div>
    </form>

<?php elseif ($step === 4): ?>
    <h2>站点与 API 配置</h2>
    <p class="sub">站点地址用于拼接反馈图片链接、支付回调地址，请填写公网可访问的地址。</p>
    <form method="post" action="/install">
        <?= Csrf::field() ?>
        <input type="hidden" name="step" value="4">
        <label>站点名称</label>
        <input type="text" name="site_name" value="<?= e($siteName) ?>" required>
        <label>站点地址</label>
        <input type="url" name="site_url" value="<?= e($siteUrl) ?>" placeholder="https://ios.iocc.uno" required>
        <label>API 地址</label>
        <input type="url" name="api_url" value="<?= e($apiUrl) ?>" placeholder="https://ios.iocc.uno/api" required>
        <div class="actions">
            <button class="btn secondary" type="submit" name="action" value="back">上一步</button>
            <button class="btn primary" type="submit" name="action" value="next">下一步</button>
        </div>
    </form>

<?php elseif ($step === 5): ?>
    <h2>邮件配置（可跳过）</h2>
    <p class="sub">用于发送注册验证码、重置密码验证码，使用 PHPMailer + SMTP。部署前请先执行 <code>composer install</code>。</p>
    <form method="post" action="/install">
        <?= Csrf::field() ?>
        <input type="hidden" name="step" value="5">
        <div class="row">
            <div>
                <label>SMTP 主机</label>
                <input type="text" name="mail_host" value="<?= e($mail['host']) ?>" placeholder="smtp.example.com">
            </div>
            <div style="max-width:140px">
                <label>端口</label>
                <input type="number" name="mail_port" value="<?= e((string) $mail['port']) ?>">
            </div>
            <div style="max-width:140px">
                <label>加密方式</label>
                <select name="mail_secure">
                    <?php foreach (['ssl' => 'SSL', 'tls' => 'TLS', '' => '无'] as $val => $label): ?>
                        <option value="<?= e($val) ?>" <?= $mail['secure'] === $val ? 'selected' : '' ?>><?= e($label) ?></option>
                    <?php endforeach; ?>
                </select>
            </div>
        </div>
        <div class="row">
            <div>
                <label>SMTP 账号</label>
                <input type="text" name="mail_user" value="<?= e($mail['user']) ?>" autocomplete="off">
            </div>
            <div>
                <label>SMTP 密码 / 授权码</label>
                <input type="password" name="mail_pass" value="" autocomplete="new-password">
            </div>
        </div>
        <div class="row">
            <div>
                <label>发件邮箱</label>
                <input type="email" name="mail_from" value="<?= e($mail['from']) ?>" placeholder="noreply@example.com">
            </div>
            <div>
                <label>发件人名称</label>
                <input type="text" name="mail_from_name" value="<?= e($mail['fromName']) ?>">
            </div>
        </div>
        <label>测试收件邮箱（可选）</label>
        <input type="email" name="test_to" value="" placeholder="填写后点击“发送测试邮件”">
        <div class="actions">
            <button class="btn secondary" type="submit" name="action" value="back">上一步</button>
            <div>
                <button class="btn link" type="submit" name="action" value="skip" formnovalidate>跳过</button>
                <button class="btn link" type="submit" name="action" value="test" formnovalidate>发送测试邮件</button>
                <button class="btn primary" type="submit" name="action" value="next">下一步</button>
            </div>
        </div>
    </form>

<?php elseif ($step === 6): ?>
    <h2>易支付配置（可跳过）</h2>
    <p class="sub">用于“支持作者”功能，密钥仅保存在服务端，不会下发给 App。</p>
    <form method="post" action="/install">
        <?= Csrf::field() ?>
        <input type="hidden" name="step" value="6">
        <label>易支付接口地址</label>
        <input type="url" name="epay_gateway" value="<?= e($epay['gateway']) ?>" placeholder="https://pay.example.com">
        <div class="row">
            <div>
                <label>PID</label>
                <input type="text" name="epay_pid" value="<?= e($epay['pid']) ?>">
            </div>
            <div>
                <label>商户密钥</label>
                <input type="password" name="epay_key" value="" autocomplete="new-password">
            </div>
            <div style="max-width:140px">
                <label>最低金额</label>
                <input type="number" name="epay_min_amount" value="<?= e((string) $epay['minAmount']) ?>" step="0.01" min="0.01">
            </div>
        </div>
        <label>支付通道</label>
        <div style="display:flex;gap:18px;padding-top:4px">
            <?php foreach (['alipay' => '支付宝', 'wxpay' => '微信', 'qqpay' => 'QQ'] as $type => $label): ?>
                <label style="display:flex;align-items:center;gap:6px;margin:0;color:var(--text);font-size:15px">
                    <input type="checkbox" name="epay_channels[]" value="<?= e($type) ?>" <?= in_array($type, $epay['channels'], true) ? 'checked' : '' ?>>
                    <?= e($label) ?>
                </label>
            <?php endforeach; ?>
        </div>
        <div class="actions">
            <button class="btn secondary" type="submit" name="action" value="back">上一步</button>
            <div>
                <button class="btn link" type="submit" name="action" value="skip" formnovalidate>跳过</button>
                <button class="btn primary" type="submit" name="action" value="next">下一步</button>
            </div>
        </div>
    </form>

<?php elseif ($step === 7): ?>
    <h2>完成安装</h2>
    <p class="sub">点击“完成安装”后将写入 <code>storage/install.lock</code> 并锁定安装入口，之后访问 <code>/install</code> 会直接跳转到后台登录页。</p>
    <div class="checks">
        <div class="check"><span>环境检查</span><span class="ok">已完成</span></div>
        <div class="check"><span>数据库连接与数据表</span><span class="ok">已完成</span></div>
        <div class="check"><span>管理员账号</span><span class="ok">已创建</span></div>
        <div class="check"><span>站点与 API 地址</span><span class="ok">已保存</span></div>
        <div class="check"><span>邮件 / 易支付</span><span class="ok">已配置或已跳过</span></div>
    </div>
    <form method="post" action="/install">
        <?= Csrf::field() ?>
        <input type="hidden" name="step" value="7">
        <div class="actions">
            <span></span>
            <button class="btn primary" type="submit" name="action" value="next">完成安装</button>
        </div>
    </form>
<?php endif; ?>
