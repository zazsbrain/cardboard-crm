<?php
declare(strict_types=1);
/**
 * Unit tests for follow-up dates (no server needed).
 * Usage: php tests/followup_unit_test.php      Prints one line per check, then PASS or FAIL (exit code 0 or 1).
 * Covers: date validation, overdue / due today / upcoming, backward compatibility for records without
 * followup_at, and the demo seed's relative dates (run in a throwaway data folder that is removed afterwards).
 */
require __DIR__ . '/../src/followup.php';

$pass = 0; $fail = 0;
function check(bool $ok, string $what): void
{
    global $pass, $fail;
    echo ($ok ? 'PASS  ' : 'FAIL  ') . $what . "\n";
    $ok ? $pass++ : $fail++;
}

// ---- validation ----
foreach (['2026-12-09', '2028-02-29', '2026-01-01', '2026-12-31', '0001-01-01'] as $d) {
    check(followup_parse($d) === $d, "valid date accepted: $d");
}
check(followup_parse(null) === '', 'null clears');
check(followup_parse('') === '', 'empty string clears');
foreach (['2026-02-30', '2026-02-29', '2027-02-29', '2026-13-01', '2026-00-10', '2026-04-31', '2026-12-32', '2026-1-5', '26-12-09',
          '2026/12/09', ' 2026-12-09', '2026-12-09 ', "2026-12-09\n", '2026-12-09T00:00', 'tomorrow', '12/09/2026', '20261209', 'null'] as $d) {
    check(followup_parse($d) === null, 'invalid date rejected: ' . json_encode($d));
}
foreach ([20261209, 1.5, true, false, ['2026-12-09'], new stdClass()] as $d) {
    check(followup_parse($d) === null, 'non-string rejected: ' . json_encode($d));
}

// ---- overdue / due today / upcoming ----
$today = '2026-12-11';
$cases = [
    ['2026-12-09', 'overdue', -2, 'Overdue · Dec 9', '2 days overdue'],
    ['2026-12-10', 'overdue', -1, 'Overdue · Dec 10', '1 day overdue'],
    ['2026-12-11', 'today', 0, 'Due today', 'Due today'],
    ['2026-12-12', 'upcoming', 1, 'Follow-up · Dec 12', 'Due tomorrow'],
    ['2026-12-16', 'upcoming', 5, 'Follow-up · Dec 16', 'Due in 5 days'],
    ['2027-01-03', 'upcoming', 23, 'Follow-up · Jan 3, 2027', 'Due in 23 days'],
    ['2025-12-31', 'overdue', -345, 'Overdue · Dec 31, 2025', '345 days overdue'],
];
foreach ($cases as [$date, $state, $days, $text, $title]) {
    $i = followup_info($date, $today);
    check($i && $i['state'] === $state && $i['days'] === $days && $i['text'] === $text && $i['title'] === $title, "$date vs $today => $state, $text");
}
check(followup_days('2026-03-09', '2026-03-07') === 2, 'day count is right across the US daylight-saving change');
check(followup_days('2026-11-02', '2026-10-31') === 2, 'day count is right across the fall daylight-saving change');

// ---- backward compatibility: records without followup_at ----
check(followup_info(null, $today) === null, 'no followup_at => no badge');
check(followup_info('', $today) === null, 'empty followup_at => no badge');
check(followup_info('2026-02-30', $today) === null, 'a bad value that was hand-edited into the file is ignored, not fatal');
check(followup_info(12345, $today) === null, 'a non-string value in the file is ignored');
$leads = [
    ['id' => 'a', 'name' => 'Old record, no follow-up key'],
    ['id' => 'b', 'followup_at' => '2026-12-09'],
    ['id' => 'c', 'followup_at' => '2026-12-11'],
    ['id' => 'd', 'followup_at' => '2026-12-20'],
    ['id' => 'e', 'followup_at' => ''],
    ['id' => 'f', 'followup_at' => 'garbage'],
    ['id' => 'g', 'followup_at' => null],
];
check(followup_due_count($leads, $today) === 2, 'due count = overdue + due today only (2 of 7)');
check(followup_due_count([], $today) === 0, 'due count of an empty board is 0');
$json = json_encode(['leads' => [['id' => 'x', 'name' => 'Legacy']]]);
$back = json_decode($json, true)['leads'][0];
check(!array_key_exists('followup_at', $back) && followup_info($back['followup_at'] ?? null, $today) === null, 'a legacy record round-trips through JSON with no followup_at');

// ---- demo seed: relative dates, in a throwaway folder ----
$root = dirname(__DIR__);
$tmp = sys_get_temp_dir() . '/cbcrm_fu_' . bin2hex(random_bytes(4));
mkdir($tmp . '/data', 0700, true);
foreach (['care-placement', 'rainbow-sales'] as $preset) {
    $cfg = $tmp . '/config_' . $preset . '.php';
    file_put_contents($cfg, "<?php\n\$c = require " . var_export($root . '/config.example.php', true) . ";\n\$c['data_dir'] = " . var_export($tmp . '/data_' . $preset, true) . ";\n\$c['pipeline'] = " . var_export($preset, true) . ";\n\$c['timezone'] = 'America/Los_Angeles';\nreturn \$c;\n");
    $cmd = 'CRM_CONFIG=' . escapeshellarg($cfg) . ' ' . escapeshellarg(PHP_BINARY) . ' ' . escapeshellarg($root . '/tools/seed_demo.php') . ' ' . escapeshellarg($preset) . ' 2>&1';
    exec($cmd, $out, $code);
    check($code === 0, "seed_demo.php $preset runs");
    $file = $tmp . '/data_' . $preset . '/leads.json';
    $leads = is_file($file) ? (json_decode((string)file_get_contents($file), true)['leads'] ?? []) : [];
    $t = (new DateTimeImmutable('now', new DateTimeZone('America/Los_Angeles')))->format('Y-m-d');
    $offsets = [];
    foreach ($leads as $l) {
        if (isset($l['followup_at'])) {
            check(followup_parse($l['followup_at']) === $l['followup_at'], "$preset: {$l['id']} followup_at is a valid date");
            $offsets[] = followup_days($l['followup_at'], $t);
        }
    }
    sort($offsets);
    check(in_array(-2, $offsets, true) && in_array(-1, $offsets, true), "$preset: seed has overdue follow-ups at -2 and -1 days");
    check(in_array(0, $offsets, true), "$preset: seed has a follow-up due today");
    check(in_array(2, $offsets, true) && in_array(5, $offsets, true), "$preset: seed has upcoming follow-ups at +2 and +5 days");
    check(count($offsets) < count($leads), "$preset: at least one seeded record has no follow-up (backward compatible)");
    check(followup_due_count($leads, $t) === 3, "$preset: Due count on the seeded board is 3");
}
// clean up the throwaway folder
$it = new RecursiveIteratorIterator(new RecursiveDirectoryIterator($tmp, FilesystemIterator::SKIP_DOTS), RecursiveIteratorIterator::CHILD_FIRST);
foreach ($it as $f) { $f->isDir() ? rmdir($f->getPathname()) : unlink($f->getPathname()); }
rmdir($tmp);
check(!is_dir($tmp), 'throwaway data folder removed');

echo "\nPASSED=$pass FAILED=$fail\n" . ($fail === 0 ? "PASS\n" : "FAIL\n");
exit($fail === 0 ? 0 : 1);
