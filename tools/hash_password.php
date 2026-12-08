<?php
declare(strict_types=1);
// Prints the admin_password_hash line for config.php.  Usage: php tools/hash_password.php
// (Reads the password from the keyboard; nothing is saved.)
if (PHP_SAPI !== 'cli') { exit; }
fwrite(STDOUT, "New password (min 10 characters): ");
if (function_exists('shell_exec') && stream_isatty(STDIN)) { shell_exec('stty -echo'); }
$pw = rtrim((string)fgets(STDIN), "\r\n");
if (function_exists('shell_exec') && stream_isatty(STDIN)) { shell_exec('stty echo'); }
fwrite(STDOUT, "\n");
if (strlen($pw) < 10) { fwrite(STDERR, "Too short.\n"); exit(1); }
echo "Paste this line into config.php:\n    'admin_password_hash' => '" . password_hash($pw, PASSWORD_DEFAULT) . "',\n";
