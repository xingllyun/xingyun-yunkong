<?php
/** @var string $content */
/** @var string $title */
?>
<!doctype html>
<html lang="zh-CN">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title><?= e($title) ?> · 星云云控后台</title>
    <style>
        :root { --brand: #008577; --bg: #f2f2f7; --card: #fff; --text: #1c1c1e; --muted: #6b6b70; --line: #e5e5ea; --danger: #d70015; }
        @media (prefers-color-scheme: dark) { :root { --bg: #000; --card: #1c1c1e; --text: #f2f2f7; --muted: #98989f; --line: #38383a; } }
        * { box-sizing: border-box; }
        body { margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center; background: var(--bg); color: var(--text); font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif; }
        .box { width: 100%; max-width: 380px; padding: 28px 24px; background: var(--card); border-radius: 16px; box-shadow: 0 12px 40px rgba(0,0,0,.08); margin: 20px; }
        .logo { width: 48px; height: 48px; border-radius: 13px; background: var(--brand); color: #fff; display: flex; align-items: center; justify-content: center; font-size: 22px; font-weight: 600; margin-bottom: 14px; }
        h1 { font-size: 20px; margin: 0 0 4px; }
        p { color: var(--muted); font-size: 13px; margin: 0 0 18px; }
        label { display: block; font-size: 12px; color: var(--muted); margin: 12px 0 5px; }
        input { width: 100%; padding: 10px 12px; border-radius: 10px; border: 1px solid var(--line); background: var(--card); color: var(--text); font-size: 15px; outline: none; }
        input:focus { border-color: var(--brand); box-shadow: 0 0 0 3px rgba(0,133,119,.14); }
        button { width: 100%; margin-top: 20px; padding: 11px; border: 0; border-radius: 10px; background: var(--brand); color: #fff; font-size: 15px; cursor: pointer; }
        .error { background: rgba(215,0,21,.1); color: var(--danger); padding: 9px 12px; border-radius: 9px; font-size: 13px; margin-bottom: 8px; }
        .foot { text-align: center; color: var(--muted); font-size: 12px; margin-top: 18px; }
    </style>
</head>
<body>
<?= $content ?>
</body>
</html>
