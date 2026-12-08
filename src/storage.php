<?php
declare(strict_types=1);

/** JSON file storage with an exclusive lock and atomic replace. Files live in CRM_DATA_DIR. */
function data_path(string $name): string
{
    return cfg()['data_dir'] . '/' . basename($name) . '.json';
}

function store_read(string $name, array $default = []): array
{
    $file = data_path($name);
    if (!is_file($file)) {
        return $default;
    }
    $fh = fopen($file, 'r');
    if (!$fh) {
        return $default;
    }
    flock($fh, LOCK_SH);
    $raw = stream_get_contents($fh);
    flock($fh, LOCK_UN);
    fclose($fh);
    $d = json_decode((string)$raw, true);
    return is_array($d) ? $d : $default;
}

/** Read-modify-write under one lock. $fn receives the data by reference. */
function store_update(string $name, array $default, callable $fn): mixed
{
    $dir = cfg()['data_dir'];
    if (!is_dir($dir) && !mkdir($dir, 0770, true) && !is_dir($dir)) {
        throw new RuntimeException('Cannot create data directory');
    }
    $lock = fopen($dir . '/.' . basename($name) . '.lock', 'c');
    flock($lock, LOCK_EX);
    try {
        $data = store_read_unlocked(data_path($name), $default);
        $result = $fn($data);
        $tmp = data_path($name) . '.tmp' . bin2hex(random_bytes(4));
        file_put_contents($tmp, json_encode($data, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE));
        chmod($tmp, 0660);
        rename($tmp, data_path($name));
        return $result;
    } finally {
        flock($lock, LOCK_UN);
        fclose($lock);
    }
}

function store_read_unlocked(string $file, array $default): array
{
    if (!is_file($file)) {
        return $default;
    }
    $d = json_decode((string)file_get_contents($file), true);
    return is_array($d) ? $d : $default;
}

/** Refuse to run if the data directory sits inside the public web root. */
function assert_data_outside_webroot(): void
{
    $data = realpath(cfg()['data_dir']) ?: cfg()['data_dir'];
    $pub = realpath(APP_ROOT . '/public') ?: APP_ROOT . '/public';
    if (str_starts_with($data . '/', $pub . '/')) {
        http_response_code(500);
        exit('Refusing to run: CRM_DATA_DIR must be outside the public web root.');
    }
}
