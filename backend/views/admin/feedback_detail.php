<?php
/** @var array $feedback */

use App\Core\Csrf;

$typeNames = ['bug' => 'Bug', 'feature' => '功能建议', 'other' => '其他'];
$statusNames = ['pending' => '待处理', 'processing' => '处理中', 'replied' => '已回复', 'closed' => '已关闭'];
?>
<p style="margin:0 0 12px"><a href="/ioccoi/feedbacks">← 返回反馈列表</a></p>
<h1>反馈 <?= e($feedback['ticket_no']) ?></h1>
<div class="split">
    <div class="card">
        <div class="muted" style="font-size:12px;margin-bottom:8px">
            <?= e($typeNames[$feedback['type']] ?? $feedback['type']) ?> · <?= e($feedback['user_email'] ?? '') ?> · <?= e($feedback['created_at']) ?>
            · <span class="badge <?= $feedback['status'] === 'replied' ? 'on' : 'warn' ?>"><?= e($statusNames[$feedback['status']] ?? $feedback['status']) ?></span>
        </div>
        <div style="white-space:pre-wrap;line-height:1.7"><?= e($feedback['content']) ?></div>
        <?php if ($feedback['contact'] !== ''): ?>
            <p class="muted" style="margin:12px 0 0">联系方式：<?= e($feedback['contact']) ?></p>
        <?php endif; ?>
        <?php if (!empty($feedback['images'])): ?>
            <div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:12px">
                <?php foreach ($feedback['images'] as $img): ?>
                    <a href="/uploads/<?= e($img['path']) ?>" target="_blank">
                        <img src="/uploads/<?= e($img['path']) ?>" alt="反馈图片" style="width:110px;height:110px;object-fit:cover;border-radius:8px;border:1px solid var(--line)">
                    </a>
                <?php endforeach; ?>
            </div>
        <?php endif; ?>

        <h3 style="font-size:15px;margin:22px 0 8px">沟通记录</h3>
        <?php if (empty($feedback['replies'])): ?>
            <p class="muted">暂无回复</p>
        <?php endif; ?>
        <?php foreach ($feedback['replies'] as $reply): ?>
            <div style="padding:10px 12px;border-radius:10px;background:rgba(0,133,119,.06);margin-bottom:8px">
                <div class="muted" style="font-size:12px"><?= e($reply['admin_name'] ?? '管理员') ?> · <?= e($reply['created_at']) ?></div>
                <div style="white-space:pre-wrap;margin-top:4px"><?= e($reply['content']) ?></div>
            </div>
        <?php endforeach; ?>
    </div>

    <div>
        <div class="card">
            <h3 style="margin:0 0 4px;font-size:15px">回复用户</h3>
            <form method="post" action="/ioccoi/feedbacks/<?= (int) $feedback['id'] ?>">
                <?= Csrf::field() ?>
                <input type="hidden" name="action" value="reply">
                <textarea name="content" maxlength="2000" placeholder="输入回复内容，回复后状态自动变为“已回复”" required></textarea>
                <div class="actions"><button class="btn" type="submit">发送回复</button></div>
            </form>
        </div>
        <div class="card">
            <h3 style="margin:0 0 4px;font-size:15px">修改状态</h3>
            <form method="post" action="/ioccoi/feedbacks/<?= (int) $feedback['id'] ?>">
                <?= Csrf::field() ?>
                <input type="hidden" name="action" value="status">
                <select name="status">
                    <?php foreach ($statusNames as $key => $label): ?>
                        <option value="<?= e($key) ?>" <?= $feedback['status'] === $key ? 'selected' : '' ?>><?= e($label) ?></option>
                    <?php endforeach; ?>
                </select>
                <div class="actions"><button class="btn secondary" type="submit">保存状态</button></div>
            </form>
        </div>
    </div>
</div>
