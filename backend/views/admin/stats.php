<?php
/** @var array $rows */
/** @var string $search */
/** @var string $date */
?>
<h1>应用统计</h1>
<div class="card">
    <p class="muted" style="margin-top:0">统计口径：按天统计唯一 <code>device_id</code>（不是请求次数）。日期：<?= e($date) ?></p>
    <form method="get" style="display:flex;gap:8px;margin-bottom:12px">
        <input type="text" name="q" value="<?= e($search) ?>" placeholder="搜索名称、备注、包名" style="max-width:320px">
        <button class="btn secondary" type="submit">搜索</button>
    </form>
    <div class="scroll">
        <table>
            <thead><tr><th>应用</th><th>Bundle ID</th><th>版本</th><th>备注</th><th>今日使用人数</th><th>累计设备</th></tr></thead>
            <tbody>
            <?php if (!$rows): ?>
                <tr><td colspan="6" class="muted">暂无统计数据。App 首次请求配置接口后会自动出现。</td></tr>
            <?php endif; ?>
            <?php foreach ($rows as $row): ?>
                <tr>
                    <td><?= e($row['name']) ?></td>
                    <td><code><?= e($row['bundle_id']) ?></code></td>
                    <td><?= e($row['version']) ?><?= $row['build'] !== '' ? ' (' . e($row['build']) . ')' : '' ?></td>
                    <td class="muted"><?= $row['remark'] !== '' ? e($row['remark']) : '暂无备注' ?></td>
                    <td><strong><?= (int) $row['today_users'] ?></strong></td>
                    <td><?= (int) $row['total_devices'] ?></td>
                </tr>
            <?php endforeach; ?>
            </tbody>
        </table>
    </div>
</div>
