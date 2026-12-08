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
use App\Http\Controllers\Api\V1\SystemControlController;
use Illuminate\Support\Facades\Route;

Route::prefix('v1')->group(function () {
    // Endpoint pemeriksaan kesehatan & gerbang autentikasi tunggal Owner
    Route::get('/health', HealthController::class);
    Route::get('/auth/owner-status', [AuthController::class, 'ownerStatus']);
    Route::post('/auth/setup-owner', [AuthController::class, 'setupOwner']);
    Route::post('/auth/login', [AuthController::class, 'login']);

    // SELURUH endpoint aplikasi dikunci khusus untuk 1 Pemilik Utama (Owner Only)
    Route::middleware(['auth:sanctum', 'owner.only'])->group(function () {
        Route::get('/auth/me', [AuthController::class, 'me']);
        Route::put('/auth/profile', [AuthController::class, 'updateProfile']);
        Route::put('/auth/password', [AuthController::class, 'updatePassword']);
        Route::post('/auth/logout', [AuthController::class, 'logout']);

        // Pusat Kendali Sistem & Database Owner
        Route::get('/system/overview', [SystemControlController::class, 'overview']);

        // Pelanggan
        Route::get('/customers', [CustomerController::class, 'index']);
        Route::get('/customers/{id}', [CustomerController::class, 'show']);
        Route::post('/customers', [CustomerController::class, 'store']);
        Route::put('/customers/{id}', [CustomerController::class, 'update']);
        Route::delete('/customers/{id}', [CustomerController::class, 'destroy']);

        // Layanan & Harga
        Route::get('/services', [ServiceController::class, 'index']);
        Route::post('/services', [ServiceController::class, 'store']);
        Route::put('/services/{id}', [ServiceController::class, 'update']);
        Route::delete('/services/{id}', [ServiceController::class, 'destroy']);

        // Pesanan & Status Proses Laundry 9 Tahap
        Route::get('/orders', [OrderController::class, 'index']);
        Route::get('/orders/{id}', [OrderController::class, 'show']);
        Route::post('/orders', [OrderController::class, 'store']);
        Route::put('/orders/{id}', [OrderController::class, 'update']);
        Route::patch('/orders/{id}/status', [OrderController::class, 'updateStatus']);

        // Pembayaran & Piutang
        Route::get('/payments', [PaymentController::class, 'index']);
        Route::get('/payments/unpaid', [PaymentController::class, 'unpaid']);
        Route::post('/payments', [PaymentController::class, 'store']);

        // Pengeluaran Operasional
        Route::get('/expenses', [ExpenseController::class, 'index']);
        Route::post('/expenses', [ExpenseController::class, 'store']);
        Route::put('/expenses/{id}', [ExpenseController::class, 'update']);
        Route::delete('/expenses/{id}', [ExpenseController::class, 'destroy']);

        // Laporan Keuangan & Analitik
        Route::get('/reports/summary', [ReportController::class, 'summary']);

        // Sinkronisasi Offline-First (Idempotent Push & Delta Pull)
        Route::post('/sync/push', [SyncController::class, 'push']);
        Route::get('/sync/pull', [SyncController::class, 'pull']);
    });
});
