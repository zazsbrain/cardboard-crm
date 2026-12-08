<?php
declare(strict_types=1);
require __DIR__ . '/../src/bootstrap.php';
start_session();
require_csrf($_POST);
$_SESSION = [];
session_destroy();
header('Location: login.php');
