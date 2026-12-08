<?php
declare(strict_types=1);
require __DIR__ . '/../src/bootstrap.php';
require_admin(); // demo visitors get 403

$c = cfg();
$leads = leads_all();
page_start('Status', 'status');
?>
</header>
<main class="wrap narrow">
  <div class="panel">
    <h1>Status</h1>
    <p>Read-only overview for the administrator. Settings live in <code>config.php</code>.</p>
    <table class="statusTable">
      <tr><td>Pipeline</td><td><?= h($c['pipeline']) ?></td></tr>
      <tr><td><?= h($c['record_word']) ?>s</td><td><?= count($leads) ?></td></tr>
      <tr><td>Inbox items</td><td><?= count(inbox_items()) ?></td></tr>
      <tr><td>Demo mode</td><td><?= $c['demo_mode'] ? 'ON (public demo, data is reset nightly)' : 'off' ?></td></tr>
      <tr><td>Twilio webhooks</td><td><?= twilio_enabled() ? 'on' : 'off' ?></td></tr>
      <tr><td>Data folder writable</td><td><?= is_writable($c['data_dir']) ? 'yes' : 'NO' ?></td></tr>
      <tr><td>PHP</td><td><?= h(PHP_VERSION) ?></td></tr>
    </table>
  </div>
</main>
<?php page_end();
