<?php
/** @var string $title */
/** @var array $columns */
/** @var array $rows */
/** @var string $search */
/** @var callable|null $rowAction */
$hasAction = isset($rowAction) && is_callable($rowAction);
?>
<h1><?= e($title) ?></h1>
<div class="card">
    <?php if ($search !== '' || isset($_GET['q'])): ?>
        <form method="get" style="display:flex;gap:8px;margin-bottom:12px">
            <input type="text" name="q" value="<?= e($search) ?>" placeholder="搜索…" style="max-width:280px">
            <button class="btn secondary" type="submit">搜索</button>
        </form>
    <?php endif; ?>
    <div class="scroll">
        <table>
            <thead>
            <tr>
                <?php foreach ($columns as $col): ?><th><?= e($col['label']) ?></th><?php endforeach; ?>
                <?php if ($hasAction): ?><th>操作</th><?php endif; ?>
            </tr>
            </thead>
            <tbody>
            <?php if (!$rows): ?>
                <tr><td colspan="<?= count($columns) + ($hasAction ? 1 : 0) ?>" class="muted">暂无数据</td></tr>
            <?php endif; ?>
            <?php foreach ($rows as $row): ?>
                <tr>
                    <?php foreach ($columns as $col): $val = $row[$col['key']] ?? ''; ?>
                        <td>
                            <?php if (($col['type'] ?? '') === 'badge'): ?>
                                <span class="badge <?= in_array((string) $val, ['active', 'published', 'paid', '1'], true) ? 'on' : 'warn' ?>"><?= e($val === '' ? '-' : $val) ?></span>
                            <?php elseif (($col['type'] ?? '') === 'code'): ?>
                                <code><?= e($val) ?></code>
                            <?php else: ?>
                                <?= e(mb_strimwidth((string) $val, 0, 60, '…')) ?>
                            <?php endif; ?>
                        </td>
                    <?php endforeach; ?>
                    <?php if ($hasAction): ?><td><?= $rowAction($row) ?></td><?php endif; ?>
                </tr>
            <?php endforeach; ?>
            </tbody>
        </table>
    </div>
</div>
