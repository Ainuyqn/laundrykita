<?php

use App\Http\Controllers\Api\V1\AuthController;
use App\Http\Controllers\Api\V1\CustomerController;
use App\Http\Controllers\Api\V1\ExpenseController;
use App\Http\Controllers\Api\V1\HealthController;
use App\Http\Controllers\Api\V1\OrderController;
use App\Http\Controllers\Api\V1\PaymentController;
use App\Http\Controllers\Api\V1\ReportController;
use App\Http\Controllers\Api\V1\ServiceController;
use App\Http\Controllers\Api\V1\SyncController;
use Illuminate\Support\Facades\Route;

Route::prefix('v1')->group(function () {
    // Endpoint publik cek kesehatan server & login Sanctum
    Route::get('/health', HealthController::class);
    Route::post('/auth/login', [AuthController::class, 'login']);

    // Endpoint terproteksi Laravel Sanctum + Role RBAC
    Route::middleware('auth:sanctum')->group(function () {
        Route::get('/auth/me', [AuthController::class, 'me']);
        Route::post('/auth/logout', [AuthController::class, 'logout']);

        // Pengelolaan Pengguna (Khusus Owner)
        Route::middleware('role:owner')->group(function () {
            Route::get('/users', [AuthController::class, 'listUsers']);
            Route::post('/users', [AuthController::class, 'storeUser']);
        });

        // Pelanggan (Lihat: semua role; Tambah/Edit: owner, admin, kasir; Hapus: owner, admin)
        Route::get('/customers', [CustomerController::class, 'index']);
        Route::get('/customers/{id}', [CustomerController::class, 'show']);
        Route::post('/customers', [CustomerController::class, 'store'])->middleware('role:owner,admin,kasir');
        Route::put('/customers/{id}', [CustomerController::class, 'update'])->middleware('role:owner,admin,kasir');
        Route::delete('/customers/{id}', [CustomerController::class, 'destroy'])->middleware('role:owner,admin');

        // Layanan & Harga (Lihat: semua role; Kelola: owner, admin)
        Route::get('/services', [ServiceController::class, 'index']);
        Route::post('/services', [ServiceController::class, 'store'])->middleware('role:owner,admin');
        Route::put('/services/{id}', [ServiceController::class, 'update'])->middleware('role:owner,admin');
        Route::delete('/services/{id}', [ServiceController::class, 'destroy'])->middleware('role:owner,admin');

        // Pesanan & Status Proses Laundry
        Route::get('/orders', [OrderController::class, 'index']);
        Route::get('/orders/{id}', [OrderController::class, 'show']);
        Route::post('/orders', [OrderController::class, 'store'])->middleware('role:owner,admin,kasir');
        Route::put('/orders/{id}', [OrderController::class, 'update'])->middleware('role:owner,admin,kasir');
        Route::patch('/orders/{id}/status', [OrderController::class, 'updateStatus']);

        // Pembayaran & Piutang (Owner, Admin, Kasir)
        Route::get('/payments', [PaymentController::class, 'index'])->middleware('role:owner,admin,kasir');
        Route::get('/payments/unpaid', [PaymentController::class, 'unpaid'])->middleware('role:owner,admin,kasir');
        Route::post('/payments', [PaymentController::class, 'store'])->middleware('role:owner,admin,kasir');

        // Pengeluaran Operasional
        Route::get('/expenses', [ExpenseController::class, 'index']);
        Route::post('/expenses', [ExpenseController::class, 'store'])->middleware('role:owner,admin,kasir');
        Route::put('/expenses/{id}', [ExpenseController::class, 'update'])->middleware('role:owner,admin');
        Route::delete('/expenses/{id}', [ExpenseController::class, 'destroy'])->middleware('role:owner,admin');

        // Laporan Keuangan & Analitik (Khusus Owner & Admin)
        Route::get('/reports/summary', [ReportController::class, 'summary'])->middleware('role:owner,admin');

        // Sinkronisasi Offline-First (Idempotent Push & Delta Pull)
        Route::post('/sync/push', [SyncController::class, 'push']);
        Route::get('/sync/pull', [SyncController::class, 'pull']);
    });
});
