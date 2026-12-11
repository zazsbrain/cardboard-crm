<?php
declare(strict_types=1);
/**
 * Restore the seeded demo data (and clear demo rate-limit counters).
 * Usage:  php tools/reset_demo.php
 * Meant for the nightly cron job of a PUBLIC DEMO site (see README, "Public demo mode").
 * It REPLACES every record in CRM_DATA_DIR, so it refuses to run unless 'demo_mode' => true.
 */
if (PHP_SAPI !== 'cli') { exit; }
require_once __DIR__ . '/../src/bootstrap.php';

if (!demo_enabled()) {
    fwrite(STDERR, "Refusing to reset: demo_mode is off in config.php. This script replaces ALL data and is only for a demo site.\n");
    exit(1);
}
$argv = [__FILE__, '--force']; // seed_demo.php uses the pipeline set in config.php and dates the follow-ups from today
echo date('c') . ' reset_demo: ';
require __DIR__ . '/seed_demo.php';
store_update(RATELIMIT, [], function (array &$d) { $d = []; });
