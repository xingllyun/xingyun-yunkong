<?php
/** @var string|null $error */

use App\Core\Csrf;
?>
<div class="box">
    <div class="logo">星</div>
    <h1>星云云控</h1>
    <p>管理后台 · 请使用管理员账号登录</p>
    <?php if ($error): ?><div class="error"><?= e($error) ?></div><?php endif; ?>
    <form method="post" action="/ioccoi/login">
        <?= Csrf::field() ?>
        <label>用户名或邮箱</label>
        <input type="text" name="username" autocomplete="username" required autofocus>
        <label>密码</label>
        <input type="password" name="password" autocomplete="current-password" required>
        <button type="submit">登录</button>
    </form>
    <div class="foot">© 2026 星云云络（IOCC）科技 版权所有</div>
</div>
