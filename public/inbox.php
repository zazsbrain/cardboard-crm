<?php
declare(strict_types=1);
require __DIR__ . '/../src/bootstrap.php';
require_login();

$items = inbox_items();
$leads = leads_all();
usort($leads, fn($a, $b) => strcasecmp((string)$a['name'], (string)$b['name']));

page_start('Inbox', 'inbox');
?>
</header>
<main class="wrap">
  <h1>Inbox</h1>
  <p class="muted">Texts and voicemails from numbers that are not on a record yet. Known numbers go straight to their timeline.</p>
  <?php if (!$items): ?><p class="panel">All caught up. 🎉</p><?php endif; ?>
  <?php foreach ($items as $i): ?>
  <article class="panel item">
    <div class="eventTop"><span><?= $i['type'] === 'voicemail' ? '📞 Voicemail' : '💬 Text' ?> · <a href="tel:<?= h(tel((string)$i['from'])) ?>"><?= h($i['from']) ?></a></span><span><?= h(human_time($i['time'])) ?></span></div>
    <div class="eventBody"><?= nl2br(h($i['body'] ?? '')) ?></div>
    <?php if (!empty($i['recording_url']) && preg_match('#^https://#', (string)$i['recording_url'])): ?><audio controls preload="none" src="<?= h($i['recording_url']) ?>"></audio><?php endif; ?>
    <div class="row">
      <form method="post" action="save.php" class="row">
        <?= csrf_field() ?><input type="hidden" name="action" value="attach"><input type="hidden" name="item_id" value="<?= h($i['id']) ?>">
        <select name="lead_id" required><option value="">Attach to…</option>
          <?php foreach ($leads as $l): ?><option value="<?= h($l['id']) ?>"><?= h($l['name']) ?></option><?php endforeach; ?>
        </select>
        <button type="submit">Attach</button>
      </form>
      <form method="post" action="save.php" class="row">
        <?= csrf_field() ?><input type="hidden" name="action" value="create_from_item"><input type="hidden" name="item_id" value="<?= h($i['id']) ?>">
        <input name="name" placeholder="New record name">
        <button type="submit">Create new</button>
      </form>
    </div>
  </article>
  <?php endforeach; ?>
</main>
<?php page_end();
