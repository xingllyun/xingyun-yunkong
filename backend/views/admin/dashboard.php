<?php
/** @var array $stats */
/** @var array $trend */
/** @var array $recentApps */
/** @var array $recentFeedback */
$max = max(1, max(array_column($trend, 'count')));
?>
<h1>仪表盘</h1>
<div class="kv" style="margin-bottom:16px">
    <div class="stat"><span>应用数</span><b><?= (int) $stats['apps'] ?></b></div>
    <div class="stat"><span>App 用户数</span><b><?= (int) $stats['users'] ?></b></div>
    <div class="stat"><span>今日使用人数</span><b><?= (int) $stats['devices_today'] ?></b></div>
    <div class="stat"><span>待处理反馈</span><b><?= (int) $stats['pending_feedbacks'] ?></b></div>
    <div class="stat"><span>已支付订单</span><b><?= (int) $stats['paid_orders'] ?></b></div>
    <div class="stat"><span>累计支持金额（元）</span><b><?= e($stats['revenue']) ?></b></div>
</div>

<div class="split">
    <div class="card">
        <h3 style="margin:0 0 6px;font-size:15px">最近 7 天使用人数</h3>
        <div class="bars">
            <?php foreach ($trend as $item): ?>
                <div title="<?= e($item['date']) ?>：<?= (int) $item['count'] ?>">
                    <i style="height: <?= (int) round($item['count'] / $max * 100) ?>%"></i>
                    <small><?= e(substr($item['date'], 5)) ?></small>
                </div>
            <?php endforeach; ?>
        </div>
    </div>
    <div class="card">
        <h3 style="margin:0 0 10px;font-size:15px">最新反馈</h3>
        <?php if (!$recentFeedback): ?>
            <p class="muted">暂无反馈</p>
        <?php else: ?>
            <?php foreach ($recentFeedback as $fb): ?>
                <div style="padding:8px 0;border-bottom:1px solid var(--line)">
                    <a href="/ioccoi/feedbacks/<?= (int) $fb['id'] ?>"><?= e(mb_strimwidth((string) $fb['content'], 0, 46, '…')) ?></a>
                    <div class="muted" style="font-size:12px"><?= e($fb['user_email'] ?? '') ?> · <?= e($fb['status']) ?> · <?= e($fb['created_at']) ?></div>
                </div>
            <?php endforeach; ?>
        <?php endif; ?>
    </div>
</div>

<div class="card">
    <h3 style="margin:0 0 10px;font-size:15px">应用概览</h3>
    <div class="scroll">
        <table>
            <thead><tr><th>应用</th><th>Bundle ID</th><th>版本</th><th>今日使用人数</th><th>公告</th><th>升级</th></tr></thead>
            <tbody>
            <?php if (!$recentApps): ?>
                <tr><td colspan="6" class="muted">暂无应用。App 首次请求 <code>/api/app/config</code> 时会自动创建，也可以在“应用”页面手动新增。</td></tr>
            <?php endif; ?>
            <?php foreach ($recentApps as $app): ?>
                <tr>
                    <td><?= e($app['name']) ?></td>
                    <td><code><?= e($app['bundle_id']) ?></code></td>
                    <td><?= e($app['version']) ?><?= $app['build'] !== '' ? ' (' . e($app['build']) . ')' : '' ?></td>
                    <td><?= (int) $app['today_users'] ?></td>
                    <td><span class="badge <?= $app['announcement_enabled'] ? 'on' : '' ?>"><?= $app['announcement_enabled'] ? '已启用' : '未启用' ?></span></td>
                    <td><span class="badge <?= $app['update_enabled'] ? 'on' : '' ?>"><?= $app['update_enabled'] ? '已启用' : '未启用' ?></span></td>
                </tr>
            <?php endforeach; ?>
            </tbody>
        </table>
    </div>
</div>
