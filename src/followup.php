<?php
declare(strict_types=1);

/**
 * Follow-up dates. A record may carry an optional 'followup_at' (YYYY-MM-DD, in the CRM's own
 * time zone). Records without it keep working: no migration, nothing to fill in.
 * Pure functions only, so tests/followup_unit_test.php can load this file on its own.
 */

/**
 * Validate a follow-up date from a request.
 * Returns 'YYYY-MM-DD' for a real calendar date, '' to clear (null or empty string), or null when invalid.
 */
function followup_parse(mixed $v): ?string
{
    if ($v === null || $v === '') {
        return '';
    }
    if (!is_string($v) || !preg_match('/^\d{4}-\d{2}-\d{2}$/D', $v)) {
        return null;
    }
    $d = DateTime::createFromFormat('!Y-m-d', $v, new DateTimeZone('UTC'));
    $err = DateTime::getLastErrors();
    if (!$d || ($err && ($err['warning_count'] || $err['error_count'])) || $d->format('Y-m-d') !== $v) {
        return null; // for example 2026-02-30 or 2026-13-01
    }
    return $v;
}

/** Whole days from $today to $date (negative = in the past). Both must be valid YYYY-MM-DD. */
function followup_days(string $date, string $today): int
{
    $utc = new DateTimeZone('UTC');
    $a = new DateTimeImmutable($today . ' 00:00:00', $utc);
    $b = new DateTimeImmutable($date . ' 00:00:00', $utc);
    return (int)$a->diff($b)->format('%r%a');
}

/** 'Dec 9', or 'Dec 9, 2027' when the year is not the current one. */
function followup_short(string $date, string $today): string
{
    $d = new DateTimeImmutable($date . ' 00:00:00', new DateTimeZone('UTC'));
    return $d->format(substr($date, 0, 4) === substr($today, 0, 4) ? 'M j' : 'M j, Y');
}

/**
 * What to show for a follow-up date. Returns null when the date is empty or not valid
 * (a hand-edited bad value is simply ignored), else
 * ['state' => 'overdue'|'today'|'upcoming', 'days' => int, 'date' => string, 'text' => string, 'title' => string].
 */
function followup_info(mixed $date, string $today): ?array
{
    $date = followup_parse($date);
    if ($date === null || $date === '') {
        return null;
    }
    $days = followup_days($date, $today);
    $short = followup_short($date, $today);
    if ($days < 0) {
        $n = -$days;
        return ['state' => 'overdue', 'days' => $days, 'date' => $date, 'text' => 'Overdue · ' . $short,
                'title' => $n . ($n === 1 ? ' day' : ' days') . ' overdue'];
    }
    if ($days === 0) {
        return ['state' => 'today', 'days' => 0, 'date' => $date, 'text' => 'Due today', 'title' => 'Due today'];
    }
    return ['state' => 'upcoming', 'days' => $days, 'date' => $date, 'text' => 'Follow-up · ' . $short,
            'title' => $days === 1 ? 'Due tomorrow' : 'Due in ' . $days . ' days'];
}

/** How many records are overdue or due today. */
function followup_due_count(array $leads, string $today): int
{
    $n = 0;
    foreach ($leads as $l) {
        $i = followup_info($l['followup_at'] ?? null, $today);
        if ($i && $i['state'] !== 'upcoming') {
            $n++;
        }
    }
    return $n;
}
