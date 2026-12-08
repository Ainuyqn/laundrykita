<?php

use Illuminate\Support\Facades\Route;

// Tidak ada halaman publik maupun registrasi pengguna umum (Owner-Only API Backend).
Route::get('/', function () {
    return response()->json([
        'service' => 'LaundryKita Owner-Only Backend API',
        'status' => 'active',
        'public_access' => false,
    ]);
});
