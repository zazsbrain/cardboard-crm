<?php
declare(strict_types=1);

/** Environment variable or ''. Used so secrets can stay out of config.php if you prefer. */
function env(string $key): string
{
    $v = getenv($key);
    return $v === false ? '' : $v;
}
