<?php
/** @var string $title */
/** @var string $content */
/** @var int $step */
$steps = ['环境检查', '数据库配置', '创建管理员', '站点与 API', '邮件配置', '易支付', '完成'];
$active = min(max(1, (int) $step), 7);
?>
<!doctype html>
<html lang="zh-CN">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title><?= e($title) ?> · 星云云控</title>
    <style>
        :root { --brand: #008577; --bg: #f2f2f7; --card: #ffffff; --text: #1c1c1e; --muted: #6b6b70; --line: #e5e5ea; --danger: #d70015; --ok: #34c759; }
        @media (prefers-color-scheme: dark) {
            :root { --bg: #000000; --card: #1c1c1e; --text: #f2f2f7; --muted: #98989f; --line: #38383a; }
        }
        * { box-sizing: border-box; }
        body { margin: 0; background: var(--bg); color: var(--text); font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", Arial, sans-serif; font-size: 15px; line-height: 1.6; }
        .wrap { max-width: 720px; margin: 0 auto; padding: 32px 16px 48px; }
        .brand { display: flex; align-items: center; gap: 12px; margin-bottom: 20px; }
        .brand-logo { width: 40px; height: 40px; border-radius: 11px; background: var(--brand); color: #fff; display: flex; align-items: center; justify-content: center; font-weight: 700; font-size: 18px; }
        .brand h1 { font-size: 19px; margin: 0; font-weight: 600; }
        .brand p { margin: 0; color: var(--muted); font-size: 13px; }
        .progress { display: flex; gap: 6px; margin-bottom: 20px; }
        .progress span { flex: 1; height: 4px; border-radius: 2px; background: var(--line); }
        .progress span.on { background: var(--brand); }
        .card { background: var(--card); border-radius: 14px; padding: 24px; box-shadow: 0 1px 0 rgba(0,0,0,.04), 0 12px 32px rgba(0,0,0,.05); }
        h2 { font-size: 20px; margin: 0 0 4px; }
        .sub { color: var(--muted); font-size: 13px; margin: 0 0 18px; }
        label { display: block; font-size: 13px; color: var(--muted); margin: 14px 0 6px; }
        input[type=text], input[type=password], input[type=email], input[type=number], input[type=url], select, textarea {
            width: 100%; padding: 10px 12px; border-radius: 10px; border: 1px solid var(--line); background: var(--card); color: var(--text); font-size: 15px; outline: none;
        }
        input:focus, select:focus, textarea:focus { border-color: var(--brand); box-shadow: 0 0 0 3px rgba(0,133,119,.14); }
        .row { display: flex; gap: 12px; }
        .row > div { flex: 1; }
        .hint { color: var(--muted); font-size: 12px; margin-top: 4px; }
        .alert { border-radius: 10px; padding: 10px 12px; margin-bottom: 14px; font-size: 14px; }
        .alert.error { background: rgba(215,0,21,.1); color: var(--danger); }
        .alert.success { background: rgba(52,199,89,.12); color: #1f8a3d; }
        .check { display: flex; justify-content: space-between; padding: 10px 0; border-bottom: 1px solid var(--line); font-size: 14px; }
        .check:last-child { border-bottom: 0; }
        .check .ok { color: #1f8a3d; }
        .check .bad { color: var(--danger); }
        .check small { display: block; color: var(--muted); font-size: 12px; }
        .actions { display: flex; justify-content: space-between; align-items: center; margin-top: 22px; gap: 12px; }
        .btn { border: 0; border-radius: 10px; padding: 10px 20px; font-size: 15px; cursor: pointer; text-decoration: none; display: inline-block; }
        .btn.primary { background: var(--brand); color: #fff; }
        .btn.secondary { background: transparent; color: var(--muted); border: 1px solid var(--line); }
        .btn.link { background: transparent; color: var(--brand); padding: 10px 4px; }
        .checks { display: grid; gap: 2px; }
        .done-icon { width: 56px; height: 56px; border-radius: 50%; background: var(--brand); color: #fff; display: flex; align-items: center; justify-content: center; font-size: 28px; margin-bottom: 14px; }
        .footer { text-align: center; color: var(--muted); font-size: 12px; margin-top: 22px; }
        code { background: rgba(127,127,127,.15); padding: 1px 6px; border-radius: 5px; font-size: 13px; }
    </style>
</head>
<body>
<div class="wrap">
    <div class="brand">
        <div class="brand-logo">星</div>
        <div>
            <h1>星云云控 · 安装向导</h1>
            <p>iOS 云注入 · 远程公告 · 应用升级 · 自动签名</p>
        </div>
    </div>
    <div class="progress">
        <?php for ($i = 1; $i <= 7; $i++): ?>
            <span class="<?= $i <= $active ? 'on' : '' ?>" title="<?= e($steps[$i - 1]) ?>"></span>
        <?php endfor; ?>
    </div>
    <div class="card"><?= $content ?></div>
    <div class="footer">© 2026 星云云络（IOCC）科技 版权所有 · 星云云控</div>
</div>
</body>
</html>
