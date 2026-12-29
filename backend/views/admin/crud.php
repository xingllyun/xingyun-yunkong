<?php
/** @var array $config */
/** @var array $rows */
/** @var array|null $editRow */
/** @var array $apps */
/** @var string $page */

use App\Core\Csrf;

$isEdit = $editRow !== null;
$valueOf = static function (array $field) use ($editRow): string {
    $name = $field['name'];
    if ($editRow !== null && array_key_exists($name, $editRow)) {
        return (string) $editRow[$name];
    }
    return (string) ($field['default'] ?? '');
};
$checked = static function (array $field) use ($editRow): bool {
    $name = $field['name'];
    if ($editRow !== null && array_key_exists($name, $editRow)) {
        return (int) $editRow[$name] === 1;
    }
    return !empty($field['default']);
};
?>
<div class="split">
    <div class="card">
        <h1 style="margin-bottom:10px"><?= e($config['title']) ?></h1>
        <div class="scroll">
            <table>
                <thead>
                <tr>
                    <?php foreach ($config['columns'] as $col): ?><th><?= e($col['label']) ?></th><?php endforeach; ?>
                    <th>操作</th>
                </tr>
                </thead>
                <tbody>
                <?php if (!$rows): ?>
                    <tr><td colspan="<?= count($config['columns']) + 1 ?>" class="muted">暂无数据</td></tr>
                <?php endif; ?>
                <?php foreach ($rows as $row): ?>
                    <tr>
                        <?php foreach ($config['columns'] as $col): $val = $row[$col['key']] ?? ''; ?>
                            <td>
                                <?php if (($col['type'] ?? '') === 'badge'): ?>
                                    <?php if (is_bool($val) || in_array((string) $val, ['0', '1'], true)): ?>
                                        <span class="badge <?= ((int) $val) === 1 ? 'on' : '' ?>"><?= ((int) $val) === 1 ? '是' : '否' ?></span>
                                    <?php else: ?>
                                        <span class="badge <?= in_array((string) $val, ['published', 'active', 'paid'], true) ? 'on' : 'warn' ?>"><?= e($val) ?></span>
                                    <?php endif; ?>
                                <?php elseif (($col['type'] ?? '') === 'code'): ?>
                                    <code><?= e($val) ?></code>
                                <?php else: ?>
                                    <?= e(mb_strimwidth((string) $val, 0, 40, '…')) ?>
                                <?php endif; ?>
                            </td>
                        <?php endforeach; ?>
                        <td>
                            <div class="row-actions">
                                <a class="btn small secondary" href="/ioccoi/<?= e($page) ?>?edit=<?= (int) $row['id'] ?>">编辑</a>
                                <form class="inline" method="post" action="/ioccoi/<?= e($page) ?>" onsubmit="return confirm('确定删除这条记录吗？')">
                                    <?= Csrf::field() ?>
                                    <input type="hidden" name="action" value="delete">
                                    <input type="hidden" name="id" value="<?= (int) $row['id'] ?>">
                                    <button class="btn small danger" type="submit">删除</button>
                                </form>
                            </div>
                        </td>
                    </tr>
                <?php endforeach; ?>
                </tbody>
            </table>
        </div>
    </div>

    <div class="card">
        <h3 style="margin:0 0 4px;font-size:15px"><?= $isEdit ? '编辑' . e($config['singular']) . ' #' . (int) $editRow['id'] : '新增' . e($config['singular']) ?></h3>
        <?php if ($isEdit): ?><p class="muted" style="margin:0 0 6px"><a href="/ioccoi/<?= e($page) ?>">取消编辑，新增一条</a></p><?php endif; ?>
        <form method="post" action="/ioccoi/<?= e($page) ?>">
            <?= Csrf::field() ?>
            <input type="hidden" name="action" value="save">
            <input type="hidden" name="id" value="<?= $isEdit ? (int) $editRow['id'] : 0 ?>">
            <?php foreach ($config['fields'] as $field):
                $type = $field['type'] ?? 'text';
                $name = $field['name'];
                $val = $valueOf($field);
                ?>
                <?php if ($type === 'checkbox'): ?>
                    <label class="check">
                        <input type="checkbox" name="<?= e($name) ?>" value="1" <?= $checked($field) ? 'checked' : '' ?>>
                        <?= e($field['label']) ?>
                    </label>
                <?php elseif ($type === 'select_app'): ?>
                    <label><?= e($field['label']) ?></label>
                    <select name="<?= e($name) ?>" required>
                        <option value="">请选择应用</option>
                        <?php foreach ($apps as $app): ?>
                            <option value="<?= (int) $app['id'] ?>" <?= $val === (string) $app['id'] ? 'selected' : '' ?>>
                                <?= e($app['name']) ?> · <?= e($app['bundle_id']) ?>
                            </option>
                        <?php endforeach; ?>
                    </select>
                <?php elseif ($type === 'select'): ?>
                    <label><?= e($field['label']) ?></label>
                    <select name="<?= e($name) ?>">
                        <?php foreach ($field['options'] as $optVal => $optLabel): ?>
                            <option value="<?= e($optVal) ?>" <?= $val === (string) $optVal ? 'selected' : '' ?>><?= e($optLabel) ?></option>
                        <?php endforeach; ?>
                    </select>
                <?php elseif ($type === 'textarea'): ?>
                    <label><?= e($field['label']) ?></label>
                    <textarea name="<?= e($name) ?>" <?= !empty($field['required']) ? 'required' : '' ?>><?= e($val) ?></textarea>
                <?php elseif ($type === 'color'): ?>
                    <label><?= e($field['label']) ?></label>
                    <div style="display:flex;gap:8px;align-items:center">
                        <input type="color" name="<?= e($name) ?>" value="<?= e($val !== '' ? $val : '#008577') ?>" style="width:44px;height:34px;padding:2px">
                        <input type="text" value="<?= e($val) ?>" readonly style="flex:1">
                    </div>
                <?php else: ?>
                    <label><?= e($field['label']) ?></label>
                    <input type="<?= in_array($type, ['number', 'date'], true) ? $type : 'text' ?>" name="<?= e($name) ?>" value="<?= e($val) ?>" <?= !empty($field['required']) ? 'required' : '' ?>>
                <?php endif; ?>
            <?php endforeach; ?>
            <div class="actions">
                <button class="btn" type="submit"><?= $isEdit ? '保存修改' : '创建' ?></button>
                <?php if ($isEdit): ?><a class="btn secondary" href="/ioccoi/<?= e($page) ?>">取消</a><?php endif; ?>
            </div>
        </form>
    </div>
</div>
