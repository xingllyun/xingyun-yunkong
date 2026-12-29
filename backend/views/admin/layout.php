<?php
/** @var string $content */
/** @var string $title */
/** @var array|null $flash */
/** @var array $admin */
/** @var string $currentPage */
$nav = [
    '' => '仪表盘', 'apps' => '应用', 'announcements' => '公告', 'updates' => '升级', 'stats' => '统计',
    'channels' => '渠道', 'users' => '用户', 'changelogs' => '更新日志', 'help' => '使用说明',
    'feedbacks' => '反馈', 'orders' => '订单', 'email' => '邮件', 'epay' => '易支付', 'settings' => '设置', 'logs' => '日志',
];
?>
<!doctype html>
<html lang="zh-CN">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title><?= e($title) ?> · 星云云控后台</title>
    <style>
        :root { --brand: #008577; --bg: #f2f2f7; --card: #ffffff; --text: #1c1c1e; --muted: #6b6b70; --line: #e5e5ea; --danger: #d70015; }
        @media (prefers-color-scheme: dark) { :root { --bg: #000; --card: #1c1c1e; --text: #f2f2f7; --muted: #98989f; --line: #38383a; } }
        * { box-sizing: border-box; }
        body { margin: 0; background: var(--bg); color: var(--text); font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", Arial, sans-serif; font-size: 14px; line-height: 1.55; }
        a { color: var(--brand); text-decoration: none; }
        header { background: var(--card); border-bottom: 1px solid var(--line); position: sticky; top: 0; z-index: 10; }
        .head { max-width: 1180px; margin: 0 auto; padding: 10px 16px; display: flex; align-items: center; gap: 14px; }
        .logo { display: flex; align-items: center; gap: 8px; font-weight: 600; font-size: 15px; white-space: nowrap; }
        .logo i { width: 26px; height: 26px; border-radius: 7px; background: var(--brand); color: #fff; display: inline-flex; align-items: center; justify-content: center; font-style: normal; font-size: 13px; }
        nav { display: flex; gap: 2px; overflow-x: auto; flex: 1; scrollbar-width: none; }
        nav::-webkit-scrollbar { display: none; }
        nav a { padding: 6px 10px; border-radius: 8px; color: var(--muted); white-space: nowrap; font-size: 13px; }
        nav a.on, nav a:hover { background: rgba(0,133,119,.1); color: var(--brand); }
        .who { color: var(--muted); font-size: 12px; white-space: nowrap; display: flex; align-items: center; gap: 8px; }
        main { max-width: 1180px; margin: 0 auto; padding: 20px 16px 48px; }
        h1 { font-size: 21px; margin: 0 0 14px; }
        .card { background: var(--card); border-radius: 12px; padding: 18px; margin-bottom: 16px; box-shadow: 0 1px 2px rgba(0,0,0,.04); }
        .flash { padding: 10px 14px; border-radius: 10px; margin-bottom: 14px; font-size: 13px; }
        .flash.success { background: rgba(52,199,89,.12); color: #1f8a3d; }
        .flash.error { background: rgba(215,0,21,.1); color: var(--danger); }
        table { width: 100%; border-collapse: collapse; }
        th, td { text-align: left; padding: 9px 8px; border-bottom: 1px solid var(--line); vertical-align: top; font-size: 13px; }
        th { color: var(--muted); font-weight: 500; white-space: nowrap; }
        tr:last-child td { border-bottom: 0; }
        .scroll { overflow-x: auto; }
        code { background: rgba(127,127,127,.14); padding: 1px 5px; border-radius: 4px; font-size: 12px; }
        .badge { display: inline-block; padding: 1px 7px; border-radius: 999px; font-size: 11px; background: rgba(127,127,127,.15); color: var(--muted); }
        .badge.on { background: rgba(52,199,89,.16); color: #1f8a3d; }
        .badge.warn { background: rgba(255,149,0,.16); color: #c26a00; }
        label { display: block; font-size: 12px; color: var(--muted); margin: 12px 0 4px; }
        input[type=text], input[type=password], input[type=email], input[type=number], input[type=url], input[type=date], select, textarea {
            width: 100%; padding: 8px 10px; border-radius: 8px; border: 1px solid var(--line); background: var(--card); color: var(--text); font-size: 13px; font-family: inherit; outline: none;
        }
        textarea { min-height: 110px; resize: vertical; line-height: 1.5; }
        input:focus, select:focus, textarea:focus { border-color: var(--brand); box-shadow: 0 0 0 3px rgba(0,133,119,.12); }
        .grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 0 14px; }
        .grid-3 { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 0 14px; }
        .check { display: flex; align-items: center; gap: 7px; font-size: 13px; color: var(--text); margin-top: 10px; }
        .check input { width: auto; }
        .btn { display: inline-block; border: 0; border-radius: 8px; padding: 7px 14px; font-size: 13px; cursor: pointer; background: var(--brand); color: #fff; }
        .btn.secondary { background: transparent; border: 1px solid var(--line); color: var(--muted); }
        .btn.danger { background: rgba(215,0,21,.1); color: var(--danger); }
        .btn.small { padding: 4px 10px; font-size: 12px; }
        .actions { display: flex; gap: 8px; align-items: center; margin-top: 16px; flex-wrap: wrap; }
        .inline { display: inline; }
        .row-actions { display: flex; gap: 6px; white-space: nowrap; }
        .muted { color: var(--muted); }
        .kv { display: grid; grid-template-columns: repeat(3, 1fr); gap: 12px; }
        .stat { background: var(--card); border-radius: 12px; padding: 14px 16px; }
        .stat b { display: block; font-size: 24px; font-weight: 600; margin-top: 2px; }
        .stat span { color: var(--muted); font-size: 12px; }
        .bars { display: flex; align-items: flex-end; gap: 10px; height: 120px; padding-top: 10px; }
        .bars div { flex: 1; display: flex; flex-direction: column; justify-content: flex-end; align-items: center; gap: 4px; height: 100%; }
        .bars i { display: block; width: 100%; max-width: 36px; background: var(--brand); border-radius: 5px 5px 0 0; min-height: 3px; opacity: .85; }
        .bars small { color: var(--muted); font-size: 10px; white-space: nowrap; }
        .split { display: grid; grid-template-columns: minmax(0, 1.5fr) minmax(0, 1fr); gap: 16px; align-items: start; }
        .tabs { display: flex; gap: 6px; flex-wrap: wrap; margin-bottom: 12px; }
        .tabs a { padding: 4px 10px; border-radius: 999px; background: rgba(127,127,127,.1); color: var(--muted); font-size: 12px; }
        .tabs a.on { background: var(--brand); color: #fff; }
        footer { text-align: center; color: var(--muted); font-size: 12px; padding: 20px 0 32px; }
        @media (max-width: 820px) {
            .grid, .grid-3, .split, .kv { grid-template-columns: 1fr; }
            .head { flex-wrap: wrap; }
            nav { order: 3; flex-basis: 100%; }
        }
    </style>
</head>
<body>
<header>
    <div class="head">
        <div class="logo"><i>星</i>星云云控</div>
        <nav>
            <?php foreach ($nav as $key => $label): ?>
                <a class="<?= $currentPage === $key ? 'on' : '' ?>" href="/ioccoi<?= $key === '' ? '' : '/' . $key ?>"><?= e($label) ?></a>
            <?php endforeach; ?>
        </nav>
        <div class="who">
            <span><?= e($admin['username'] ?? '') ?></span>
            <a href="/ioccoi/logout">退出</a>
        </div>
    </div>
</header>
<main>
    <?php if ($flash): ?>
        <div class="flash <?= e($flash['type']) ?>"><?= e($flash['text']) ?></div>
    <?php endif; ?>
    <?= $content ?>
</main>
<footer>© 2026 星云云络（IOCC）科技 版权所有 · 星云云控</footer>
</body>
</html>
