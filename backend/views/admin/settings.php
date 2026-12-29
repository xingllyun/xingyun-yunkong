<?php
/** @var string $page */
/** @var array $values */

use App\Core\Csrf;
?>
<h1><?= e($title) ?></h1>

<?php if ($page === 'email'): ?>
    <div class="split">
        <div class="card">
            <form method="post" action="/ioccoi/email">
                <?= Csrf::field() ?>
                <input type="hidden" name="action" value="save">
                <label class="check"><input type="checkbox" name="mail_enabled" value="1" <?= $values['mail_enabled'] ? 'checked' : '' ?>> 启用邮件服务（关闭后注册验证码无法发送）</label>
                <label>发送驱动</label>
                <select name="mail_driver">
                    <option value="smtp" <?= $values['mail_driver'] === 'smtp' ? 'selected' : '' ?>>SMTP（PHPMailer，生产环境）</option>
                    <option value="log" <?= $values['mail_driver'] === 'log' ? 'selected' : '' ?>>log（仅本地调试，验证码写入 storage/logs/mail.log）</option>
                </select>
                <div class="grid">
                    <div>
                        <label>SMTP 主机</label>
                        <input type="text" name="mail_host" value="<?= e($values['mail_host']) ?>" placeholder="smtp.example.com">
                    </div>
                    <div>
                        <label>端口</label>
                        <input type="number" name="mail_port" value="<?= (int) $values['mail_port'] ?>">
                    </div>
                </div>
                <div class="grid">
                    <div>
                        <label>加密方式</label>
                        <select name="mail_secure">
                            <?php foreach (['ssl' => 'SSL', 'tls' => 'TLS', '' => '无'] as $val => $label): ?>
                                <option value="<?= e($val) ?>" <?= $values['mail_secure'] === $val ? 'selected' : '' ?>><?= e($label) ?></option>
                            <?php endforeach; ?>
                        </select>
                    </div>
                    <div>
                        <label>SMTP 账号</label>
                        <input type="text" name="mail_user" value="<?= e($values['mail_user']) ?>" autocomplete="off">
                    </div>
                </div>
                <label>SMTP 密码 / 授权码（留空表示不修改）</label>
                <input type="password" name="mail_pass" value="" autocomplete="new-password" placeholder="<?= $values['mail_pass_set'] ? '已设置，留空保持不变' : '未设置' ?>">
                <div class="grid">
                    <div>
                        <label>发件邮箱</label>
                        <input type="email" name="mail_from" value="<?= e($values['mail_from']) ?>">
                    </div>
                    <div>
                        <label>发件人名称</label>
                        <input type="text" name="mail_from_name" value="<?= e($values['mail_from_name']) ?>">
                    </div>
                </div>
                <div class="actions"><button class="btn" type="submit">保存设置</button></div>
            </form>
        </div>
        <div class="card">
            <h3 style="margin:0 0 4px;font-size:15px">发送测试邮件</h3>
            <p class="muted" style="margin-top:0">先保存设置，再填写收件邮箱测试。部署前请确认已在 backend 目录执行 <code>composer install</code>。</p>
            <form method="post" action="/ioccoi/email">
                <?= Csrf::field() ?>
                <input type="hidden" name="action" value="test">
                <label>收件邮箱</label>
                <input type="email" name="test_to" required placeholder="you@example.com">
                <div class="actions"><button class="btn secondary" type="submit">发送测试邮件</button></div>
            </form>
        </div>
    </div>

<?php elseif ($page === 'epay'): ?>
    <div class="split">
        <div class="card">
            <form method="post" action="/ioccoi/epay">
                <?= Csrf::field() ?>
                <label class="check"><input type="checkbox" name="epay_enabled" value="1" <?= $values['epay_enabled'] ? 'checked' : '' ?>> 启用“支持作者”易支付</label>
                <label>易支付网关地址</label>
                <input type="url" name="epay_gateway" value="<?= e($values['epay_gateway']) ?>" placeholder="https://pay.example.com">
                <div class="grid">
                    <div>
                        <label>PID</label>
                        <input type="text" name="epay_pid" value="<?= e($values['epay_pid']) ?>">
                    </div>
                    <div>
                        <label>最低金额（元）</label>
                        <input type="number" name="epay_min_amount" value="<?= e((string) $values['epay_min_amount']) ?>" step="0.01" min="0.01">
                    </div>
                </div>
                <label>商户密钥（留空表示不修改）</label>
                <input type="password" name="epay_key" value="" autocomplete="new-password" placeholder="<?= $values['epay_key_set'] ? '已设置，留空保持不变' : '未设置' ?>">
                <label>支付通道</label>
                <div style="display:flex;gap:16px">
                    <?php foreach (['alipay' => '支付宝', 'wxpay' => '微信', 'qqpay' => 'QQ'] as $type => $label): ?>
                        <label class="check" style="margin-top:0">
                            <input type="checkbox" name="epay_channels[]" value="<?= e($type) ?>" <?= in_array($type, $values['epay_channels'], true) ? 'checked' : '' ?>>
                            <?= e($label) ?>
                        </label>
                    <?php endforeach; ?>
                </div>
                <div class="actions"><button class="btn" type="submit">保存设置</button></div>
            </form>
        </div>
        <div class="card">
            <h3 style="margin:0 0 10px;font-size:15px">回调地址</h3>
            <label>异步回调 notify_url</label>
            <input type="text" value="<?= e($values['notify_url']) ?>" readonly>
            <label>同步返回 return_url</label>
            <input type="text" value="<?= e($values['return_url']) ?>" readonly>
            <p class="muted" style="font-size:12px;line-height:1.7">请确保这两个地址公网可访问。回调会校验签名、PID、金额与订单状态，重复回调不会重复入账。<br>查看订单请前往 <a href="/ioccoi/orders">易支付订单</a>。</p>
        </div>
    </div>

<?php else: ?>
    <div class="card" style="max-width:680px">
        <form method="post" action="/ioccoi/settings">
            <?= Csrf::field() ?>
            <label>站点名称</label>
            <input type="text" name="site_name" value="<?= e($values['site_name']) ?>">
            <label>站点地址</label>
            <input type="url" name="site_url" value="<?= e($values['site_url']) ?>" placeholder="https://ios.iocc.uno">
            <label>API 地址</label>
            <input type="url" name="api_url" value="<?= e($values['api_url']) ?>" placeholder="https://ios.iocc.uno/api">
            <label>GitHub 地址（App 侧边栏“GitHub”入口）</label>
            <input type="url" name="github_url" value="<?= e($values['github_url']) ?>" placeholder="https://github.com/your-name/xingyun-yunkong">
            <label>版权信息</label>
            <input type="text" name="copyright" value="<?= e($values['copyright']) ?>">
            <label class="check"><input type="checkbox" name="register_enabled" value="1" <?= $values['register_enabled'] ? 'checked' : '' ?>> 开放 App 邮箱注册</label>
            <div class="actions"><button class="btn" type="submit">保存设置</button></div>
        </form>
    </div>
<?php endif; ?>
