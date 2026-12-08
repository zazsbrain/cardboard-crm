<?php
declare(strict_types=1);
require __DIR__ . '/../src/bootstrap.php';
start_session();

$error = '';
$setupNeeded = cfg()['admin_password_hash'] === '' && !demo_enabled();

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    require_csrf($_POST);
    if (($_POST['action'] ?? '') === 'demo') {
        $error = demo_login();
    } elseif (attempt_login(clean_text($_POST['user'] ?? '', 100), (string)($_POST['password'] ?? ''))) {
        header('Location: index.php');
        exit;
    } else {
        $error = $setupNeeded ? 'Login is not set up yet.' : 'Wrong user name or password.';
    }
    if ($error === '' && is_logged_in()) {
        header('Location: index.php');
        exit;
    }
}
if (is_logged_in()) {
    header('Location: index.php');
    exit;
}
page_start('Log in');
?>
</header>
<main class="wrap narrow">
  <form class="panel" method="post" action="login.php">
    <h1>Log in</h1>
    <?php if ($setupNeeded): ?>
      <p class="warn">No password is set. Run <code>php tools/hash_password.php</code> and put the result in <code>config.php</code> as <code>admin_password_hash</code>.</p>
    <?php endif; ?>
    <?php if ($error): ?><p class="error"><?= h($error) ?></p><?php endif; ?>
    <?= csrf_field() ?>
    <label>User<input name="user" autocomplete="username" autocapitalize="none" required></label>
    <label>Password<input name="password" type="password" autocomplete="current-password" required></label>
    <button type="submit">Log in</button>
  </form>
  <?php if (demo_enabled()): ?>
  <form class="panel demoPanel" method="post" action="login.php">
    <h2>Just looking?</h2>
    <p>Open the live demo with made-up data. No password needed.</p>
    <?= csrf_field() ?>
    <input type="hidden" name="action" value="demo">
    <button type="submit" class="demoBtn">Try the demo</button>
  </form>
  <?php endif; ?>
</main>
<?php page_end();
