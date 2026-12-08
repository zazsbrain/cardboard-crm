<?php
declare(strict_types=1);

/** Twilio is optional. Webhooks answer 404 unless TWILIO_AUTH_TOKEN and PUBLIC_BASE_URL are set. */
function twilio_enabled(): bool
{
    if (cfg()['demo_mode']) {
        return false; // a public demo never talks to Twilio
    }
    return cfg()['twilio_auth_token'] !== '' && cfg()['public_base_url'] !== '';
}

/**
 * Validate X-Twilio-Signature: base64(HMAC-SHA1(token, full URL + sorted POST key/value pairs)).
 * See https://www.twilio.com/docs/usage/security#validating-requests
 */
function twilio_signature_for(string $url, array $post, string $token): string
{
    ksort($post, SORT_STRING);
    $data = $url;
    foreach ($post as $k => $v) {
        $data .= $k . (is_array($v) ? implode('', $v) : $v);
    }
    return base64_encode(hash_hmac('sha1', $data, $token, true));
}

function twilio_request_url(): string
{
    return cfg()['public_base_url'] . ($_SERVER['REQUEST_URI'] ?? '');
}

function require_twilio(): void
{
    if (!twilio_enabled()) {
        http_response_code(404);
        exit('Twilio webhooks are disabled.');
    }
    $sig = $_SERVER['HTTP_X_TWILIO_SIGNATURE'] ?? '';
    $expected = twilio_signature_for(twilio_request_url(), $_POST, cfg()['twilio_auth_token']);
    if ($_SERVER['REQUEST_METHOD'] !== 'POST' || $sig === '' || !hash_equals($expected, $sig)) {
        http_response_code(403);
        exit('Invalid Twilio signature.');
    }
}

function twiml(string $inner = ''): never
{
    header('Content-Type: text/xml; charset=UTF-8');
    echo '<?xml version="1.0" encoding="UTF-8"?><Response>' . $inner . '</Response>';
    exit;
}

function xml(string $s): string
{
    return htmlspecialchars($s, ENT_XML1 | ENT_QUOTES, 'UTF-8');
}
