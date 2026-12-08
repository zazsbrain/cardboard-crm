<?php
declare(strict_types=1);

const LEADS = 'leads';
const INBOX = 'inbox';

function leads_all(): array
{
    return store_read(LEADS, ['leads' => []])['leads'] ?? [];
}

function lead_find(string $id): ?array
{
    foreach (leads_all() as $l) {
        if ((string)($l['id'] ?? '') === $id) {
            return $l;
        }
    }
    return null;
}

/** Apply $fn to one lead inside a locked update. Returns false when the id is unknown. */
function lead_update(string $id, callable $fn): bool
{
    return (bool)store_update(LEADS, ['leads' => []], function (array &$db) use ($id, $fn) {
        foreach ($db['leads'] as &$lead) {
            if ((string)($lead['id'] ?? '') === $id) {
                $fn($lead);
                $lead['updated_at'] = date('c');
                return true;
            }
        }
        return false;
    });
}

function lead_create(array $fields): string
{
    $id = 'lead_' . date('Ymd_His') . '_' . bin2hex(random_bytes(3));
    $now = date('c');
    $lead = [
        'id'         => $id,
        'name'       => clean_text($fields['name'] ?? '') ?: 'New ' . cfg()['record_word'],
        'phone'      => clean_text($fields['phone'] ?? ''),
        'email'      => clean_text($fields['email'] ?? ''),
        'status'     => pipeline()['default'],
        'urgent'     => false,
        'note'       => '',
        'contacts'   => [],
        'timeline'   => [],
        'created_at' => $now,
        'updated_at' => $now,
    ];
    store_update(LEADS, ['leads' => []], function (array &$db) use ($lead) {
        $db['leads'][] = $lead;
    });
    return $id;
}

function timeline_add(array &$lead, string $type, string $body, array $extra = []): void
{
    $lead['timeline'][] = array_merge([
        'id'   => bin2hex(random_bytes(6)),
        'type' => $type,
        'time' => date('c'),
        'body' => $body,
    ], $extra);
    $lead['last_activity'] = date('c');
}

function normalize_phone(string $p): string
{
    $d = preg_replace('/\D+/', '', $p) ?? '';
    if (strlen($d) === 10) {
        return '+1' . $d;
    }
    if (strlen($d) === 11 && $d[0] === '1') {
        return '+' . $d;
    }
    return $d === '' ? '' : '+' . $d;
}

function lead_phones(array $lead): array
{
    $out = [];
    if (!empty($lead['phone'])) {
        $out[] = normalize_phone((string)$lead['phone']);
    }
    foreach ($lead['contacts'] ?? [] as $c) {
        if (!empty($c['phone'])) {
            $out[] = normalize_phone((string)$c['phone']);
        }
    }
    return array_values(array_filter($out));
}

function lead_id_by_phone(string $phone): ?string
{
    $n = normalize_phone($phone);
    if ($n === '') {
        return null;
    }
    foreach (leads_all() as $l) {
        if (in_array($n, lead_phones($l), true)) {
            return (string)$l['id'];
        }
    }
    return null;
}

function clean_text(mixed $s, int $max = 5000): string
{
    $s = trim((string)$s);
    return mb_substr($s, 0, $max);
}

/** Inbox items: texts and voicemails that are not yet attached to a lead. */
function inbox_add(array $item): string
{
    $item['id'] = 'item_' . date('Ymd_His') . '_' . bin2hex(random_bytes(3));
    $item['time'] = $item['time'] ?? date('c');
    $item['attached_to'] = $item['attached_to'] ?? null;
    store_update(INBOX, ['items' => []], function (array &$db) use ($item) {
        $db['items'][] = $item;
    });
    return $item['id'];
}

function inbox_items(bool $unattachedOnly = true): array
{
    $items = store_read(INBOX, ['items' => []])['items'] ?? [];
    if ($unattachedOnly) {
        $items = array_values(array_filter($items, fn($i) => empty($i['attached_to'])));
    }
    usort($items, fn($a, $b) => strcmp((string)$b['time'], (string)$a['time']));
    return $items;
}

/** Attach an inbox item to a lead: copies it onto the lead timeline and removes it from the inbox view. */
function inbox_attach(string $itemId, string $leadId): bool
{
    $item = null;
    store_update(INBOX, ['items' => []], function (array &$db) use ($itemId, $leadId, &$item) {
        foreach ($db['items'] as &$i) {
            if ($i['id'] === $itemId) {
                $i['attached_to'] = $leadId;
                $i['attached_at'] = date('c');
                $item = $i;
            }
        }
    });
    if (!$item) {
        return false;
    }
    return lead_update($leadId, function (array &$lead) use ($item) {
        $label = $item['type'] === 'voicemail' ? 'Voicemail' : 'Text';
        timeline_add($lead, $label, (string)($item['body'] ?? ''), [
            'from'  => $item['from'] ?? '',
            'audio' => $item['recording_url'] ?? '',
            'time'  => $item['time'],
        ]);
        $from = normalize_phone((string)($item['from'] ?? ''));
        if ($from !== '' && !in_array($from, lead_phones($lead), true)) {
            if (empty($lead['phone'])) {
                $lead['phone'] = $from;
            } else {
                $lead['contacts'][] = ['name' => '', 'role' => 'Contact', 'phone' => $from];
            }
        }
    });
}
