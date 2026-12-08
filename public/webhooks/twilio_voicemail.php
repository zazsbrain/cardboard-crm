<?php
declare(strict_types=1);
// Called by the <Record> verb when a caller leaves a voicemail.
require __DIR__ . '/../../src/bootstrap.php';
require_twilio();

$from = normalize_phone((string)($_POST['From'] ?? ''));
$url = (string)($_POST['RecordingUrl'] ?? '');
$url = preg_match('#^https://api\.twilio\.com/#', $url) ? $url . '.mp3' : '';
$secs = (int)($_POST['RecordingDuration'] ?? 0);

$itemId = inbox_add([
    'type' => 'voicemail',
    'from' => $from,
    'body' => 'Voicemail' . ($secs ? " ({$secs}s)" : ''),
    'recording_url' => $url,
    'sid' => clean_text($_POST['RecordingSid'] ?? '', 64),
]);
if ($leadId = lead_id_by_phone($from)) {
    inbox_attach($itemId, $leadId);
    lead_update($leadId, function (array &$l) {
        $l['urgent'] = true;
    });
}
twiml('<Say>Thank you. Goodbye.</Say><Hangup/>');
