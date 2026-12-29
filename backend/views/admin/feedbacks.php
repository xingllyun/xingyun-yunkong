<?php
/** @var array $rows */
/** @var string $status */
$tabs = ['' => '全部', 'pending' => '待处理', 'processing' => '处理中', 'replied' => '已回复', 'closed' => '已关闭'];
$typeNames = ['bug' => 'Bug', 'feature' => '功能建议', 'other' => '其他'];
?>
<h1>问题反馈</h1>
<div class="card">
    <div class="tabs">
        <?php foreach ($tabs as $key => $label): ?>
            <a class="<?= $status === $key ? 'on' : '' ?>" href="/ioccoi/feedbacks<?= $key === '' ? '' : '?status=' . $key ?>"><?= e($label) ?></a>
        <?php endforeach; ?>
    </div>
    <div class="scroll">
        <table>
            <thead><tr><th>ID</th><th>单号</th><th>用户</th><th>类型</th><th>内容</th><th>状态</th><th>回复</th><th>时间</th></tr></thead>
            <tbody>
            <?php if (!$rows): ?>
                <tr><td colspan="8" class="muted">暂无反馈</td></tr>
            <?php endif; ?>
            <?php foreach ($rows as $row): ?>
                <tr>
                    <td><?= (int) $row['id'] ?></td>
                    <td><a href="/ioccoi/feedbacks/<?= (int) $row['id'] ?>"><code><?= e($row['ticket_no']) ?></code></a></td>
                    <td><?= e($row['user_email'] ?? '') ?></td>
                    <td><?= e($typeNames[$row['type']] ?? $row['type']) ?></td>
                    <td><a href="/ioccoi/feedbacks/<?= (int) $row['id'] ?>"><?= e(mb_strimwidth((string) $row['content'], 0, 44, '…')) ?></a></td>
                    <td><span class="badge <?= $row['status'] === 'replied' ? 'on' : 'warn' ?>"><?= e($row['status']) ?></span></td>
                    <td><?= (int) $row['reply_count'] ?></td>
                    <td><?= e($row['created_at']) ?></td>
                </tr>
            <?php endforeach; ?>
            </tbody>
        </table>
    </div>
</div>
