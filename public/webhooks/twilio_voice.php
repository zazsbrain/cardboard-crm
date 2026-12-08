<?php
declare(strict_types=1);
// Twilio "A call comes in" webhook. Rings FORWARD_TO_NUMBER (if set), then takes a voicemail.
require __DIR__ . '/../../src/bootstrap.php';
require_twilio();

$c = cfg();
$xml = '';
if ($c['forward_to_number'] !== '') {
    $caller = $c['twilio_number'] !== '' ? ' callerId="' . xml($c['twilio_number']) . '"' : '';
    $xml .= '<Dial timeout="20"' . $caller . '><Number>' . xml($c['forward_to_number']) . '</Number></Dial>';
}
$xml .= '<Say voice="' . xml($c['voice_name']) . '">' . xml($c['voice_greeting']) . '</Say>';
$xml .= '<Record maxLength="180" playBeep="true" trim="trim-silence" method="POST" action="' . xml($c['public_base_url'] . '/webhooks/twilio_voicemail.php') . '"/>';
twiml($xml);
