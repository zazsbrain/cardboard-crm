<?php
declare(strict_types=1);
// Twilio "A message comes in" webhook (HTTP POST). Optional: disabled unless TWILIO_AUTH_TOKEN is set.
require __DIR__ . '/../../src/bootstrap.php';
require_twilio();

$from = normalize_phone((string)($_POST['From'] ?? ''));
$body = clean_text($_POST['Body'] ?? '', 1600);
$leadId = lead_id_by_phone($from);

$itemId = inbox_add(['type' => 'sms', 'from' => $from, 'body' => $body, 'sid' => clean_text($_POST['MessageSid'] ?? '', 64)]);
if ($leadId) {
    inbox_attach($itemId, $leadId);
    lead_update($leadId, function (array &$l) {
        $l['urgent'] = true; // a new text from a known number flags the card; stage is not changed
    });
}
twiml();
