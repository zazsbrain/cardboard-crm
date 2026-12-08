<?php
declare(strict_types=1);
require __DIR__ . '/../src/bootstrap.php';
require_login();

$p = pipeline();
$stages = $p['stages'];
$leads = leads_all();

$counts = array_fill_keys(array_keys($stages), 0);
foreach ($leads as $l) {
    $counts[stage_of($l)]++;
}

usort($leads, function ($a, $b) {
    $u = (int)!empty($b['urgent']) <=> (int)!empty($a['urgent']);
    if ($u !== 0) {
        return $u;
    }
    $t = fn($l) => strtotime((string)($l['note_updated_at'] ?? $l['last_activity'] ?? $l['updated_at'] ?? $l['created_at'] ?? '')) ?: 0;
    return $t($b) <=> $t($a);
});

function card(array $lead, array $stages): void
{
    $id = (string)$lead['id'];
    $s = stage_of($lead);
    $phone = (string)($lead['phone'] ?? '');
    $note = trim((string)($lead['note'] ?? ''));
    $when = human_time($lead['note_updated_at'] ?? $lead['last_activity'] ?? $lead['updated_at'] ?? null);
    $color = $stages[$s]['color'];
    ?>
  <article class="card<?= !empty($lead['urgent']) ? ' urgent' : '' ?>" id="lead-<?= h($id) ?>" style="--stage:<?= h($color) ?>;--on:<?= h(on_color($color)) ?>"
           data-stage="<?= h($s) ?>" data-id="<?= h($id) ?>" data-name="<?= h($lead['name'] ?? '') ?>" data-note="<?= h($note) ?>">
    <button class="urgentDot" data-action="urgent" title="Mark urgent" aria-label="Toggle urgent"><?= !empty($lead['urgent']) ? '🔴' : '⚪' ?></button>
    <div class="cardTop">
      <select class="stagePill" data-action="status" aria-label="Stage">
        <?php foreach ($stages as $st): ?>
          <option value="<?= h($st['id']) ?>" <?= $st['id'] === $s ? 'selected' : '' ?>><?= h(trim($st['emoji'] . ' ' . strtoupper($st['label']))) ?></option>
        <?php endforeach; ?>
      </select>
      <?php if (!empty($lead['outcome'])): ?><span class="outcome"><?= h($lead['outcome']) ?></span><?php endif; ?>
      <span class="cardTime"><?= h($when) ?></span>
    </div>
    <div class="name"><a href="lead.php?id=<?= urlencode($id) ?>"><?= h($lead['name'] ?? 'Unnamed') ?></a></div>
    <?php if (!empty($lead['company'])): ?><div class="sub"><?= h($lead['company']) ?></div><?php endif; ?>
    <div class="noteBox" data-action="note" role="button" tabindex="0">
      <div class="noteHead"><span>📝 <?= h(cfg()['note_label']) ?></span><span class="pencil">✏️</span></div>
      <div class="noteText"><?= $note !== '' ? nl2br(h($note)) : '<span class="muted">Tap to add the next step.</span>' ?></div>
    </div>
    <?php if ($phone || !empty($lead['email'])): ?>
    <div class="actions">
      <?php if ($phone): ?><a class="btn" href="tel:<?= h(tel($phone)) ?>" title="Call" aria-label="Call"><i>☎</i><b> Call</b></a><a class="btn" href="sms:<?= h(tel($phone)) ?>" title="Text" aria-label="Text"><i>💬</i><b> Text</b></a><?php endif; ?>
      <?php if (!empty($lead['email'])): ?><a class="btn" href="mailto:<?= h($lead['email']) ?>" title="Email" aria-label="Email"><i>✉</i><b> Email</b></a><?php endif; ?>
    </div>
    <?php endif; ?>
  </article>
<?php
}

page_start('Board', 'board');
?>
  <nav class="stagePills" id="stagePills" aria-label="Show or hide columns">
    <?php foreach ($stages as $st): ?>
    <button type="button" class="pill" data-toggle="<?= h($st['id']) ?>" aria-pressed="true" style="--stage:<?= h($st['color']) ?>"><span class="dot" aria-hidden="true"></span><?= h($st['label']) ?> <span class="n"><?= $counts[$st['id']] ?></span></button>
    <?php endforeach; ?>
    <button type="button" class="pill pillAll" data-toggle="all" aria-pressed="true">All <span class="n"><?= count($leads) ?></span></button>
  </nav>
</header>

<main class="columns" id="columns" style="--n:<?= count($stages) ?>">
<div class="colGrid">
  <?php foreach ($stages as $st): ?>
  <section class="column" data-stage="<?= h($st['id']) ?>" style="--stage:<?= h($st['color']) ?>;--on:<?= h(on_color($st['color'])) ?>">
    <h2><span class="colTitle"><?= h(trim($st['emoji'] . ' ' . $st['label'])) ?></span> <span class="count"><?= $counts[$st['id']] ?></span></h2>
    <?php $any = false; foreach ($leads as $l) { if (stage_of($l) === $st['id']) { card($l, $stages); $any = true; } } ?>
    <?php if (!$any): ?><p class="colEmpty">Nothing here</p><?php endif; ?>
  </section>
  <?php endforeach; ?>
</div>
</main>

<div class="shade" id="shade"></div>
<div class="sheet" id="noteSheet" role="dialog" aria-modal="true">
  <div class="sheetTitle">📝 <?= h(cfg()['note_label']) ?> · <span id="sheetName"></span></div>
  <textarea id="noteInput" rows="6" placeholder="What happens next?"></textarea>
  <div class="sheetActions"><button class="ghost" id="noteCancel">Cancel</button><button id="noteSave">Save</button></div>
</div>
<script>window.CRM_REFRESH = <?= max(0, cfg()['auto_refresh_seconds']) ?>;</script>
<?php page_end();
