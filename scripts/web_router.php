<?php
// Router ringan untuk Flutter Web + SQLite WASM (menjamin MIME application/wasm & rute SPA GoRouter)
$docRoot = __DIR__ . '/../laundryflow_mobile/build/web';
$uriPath = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
$fullPath = realpath($docRoot . $uriPath);

if ($uriPath !== '/' && $fullPath !== false && str_starts_with($fullPath, realpath($docRoot)) && is_file($fullPath)) {
    $ext = strtolower(pathinfo($fullPath, PATHINFO_EXTENSION));
    $customMimes = [
        'wasm' => 'application/wasm',
        'js'   => 'application/javascript; charset=utf-8',
        'mjs'  => 'application/javascript; charset=utf-8',
        'json' => 'application/json; charset=utf-8',
        'css'  => 'text/css; charset=utf-8',
        'svg'  => 'image/svg+xml',
        'otf'  => 'font/otf',
        'ttf'  => 'font/ttf',
    ];
    if (isset($customMimes[$ext])) {
        header('Content-Type: ' . $customMimes[$ext]);
        header('Cache-Control: no-cache');
        readfile($fullPath);
        return true;
    }
    return false;
}

header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: no-cache');
readfile($docRoot . '/index.html');
return true;
