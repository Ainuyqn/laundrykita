<?php

namespace Tests\Feature;

use App\Models\Customer;
use App\Models\Service;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class LaundryFlowApiTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    public function test_health_and_sanctum_login_and_rbac_protection(): void
    {
        $this->getJson('/api/v1/health')
            ->assertOk()
            ->assertJsonPath('success', true);

        // Login sebagai Owner
        $loginRes = $this->postJson('/api/v1/auth/login', [
            'email' => 'owner@laundrykita.id',
            'password' => 'OwnerPass123!',
            'device_name' => 'pixel-test',
        ])->assertOk();

        $ownerToken = $loginRes->json('data.token');
        $this->assertNotEmpty($ownerToken);

        // Login sebagai Operator -> tidak boleh akses laporan keuangan (403)
        $opLogin = $this->postJson('/api/v1/auth/login', [
            'email' => 'operator@laundrykita.id',
            'password' => 'OperatorPass123!',
        ])->assertOk();
        $opToken = $opLogin->json('data.token');

        $this->withToken($opToken)
            ->getJson('/api/v1/reports/summary')
            ->assertStatus(403);

        // Bersihkan cache guard antar simulasi request berbeda dalam satu metode test
        $this->app['auth']->forgetGuards();

        $this->withToken($ownerToken)
            ->getJson('/api/v1/reports/summary')
            ->assertOk();
    }

    public function test_end_to_end_customer_order_status_payment_expense_and_report_api(): void
    {
        $owner = User::where('email', 'owner@laundrykita.id')->firstOrFail();
        $cuciReguler = Service::where('name', 'Cuci Reguler')->firstOrFail(); // Rp7.000/kg

        // 1. Tambah pelanggan
        $custRes = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/customers', [
                'name' => 'Bapak Hendra',
                'phone' => '081234567899',
                'address' => 'Jl. Sudirman No. 12',
            ])->assertCreated();
        $customerId = $custRes->json('data.id');

        // 2. Buat transaksi: (5 kg x 7.000) + 10.000 - 5.000 = Rp40.000, DP Rp15.000 -> Sisa Rp25.000
        $orderRes = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/orders', [
                'customer_id' => $customerId,
                'items' => [
                    ['service_id' => $cuciReguler->id, 'weight_kg' => 5],
                ],
                'additional_fee' => 10000,
                'additional_fee_note' => 'Antar-Jemput',
                'discount_amount' => 5000,
                'initial_payment_amount' => 15000,
                'payment_method' => 'qris',
            ])->assertCreated();

        $orderId = $orderRes->json('data.id');
        $this->assertEquals(40000, $orderRes->json('data.total_amount'));
        $this->assertEquals(25000, $orderRes->json('data.remaining_amount'));
        $this->assertEquals('partial', $orderRes->json('data.payment_status'));

        // 3. Ubah status pengerjaan ke Proses Pencucian (status pembayaran tetap partial!)
        $this->actingAs($owner, 'sanctum')
            ->patchJson("/api/v1/orders/{$orderId}/status", [
                'new_status' => 'washing',
                'notes' => 'Masuk mesin cuci #1',
            ])->assertOk()
            ->assertJsonPath('data.laundry_status', 'washing')
            ->assertJsonPath('data.payment_status', 'partial');

        // 4. Edit catatan & diskon order -> riwayat pembayaran DP Rp15.000 TIDAK TERHAPUS!
        $this->actingAs($owner, 'sanctum')
            ->putJson("/api/v1/orders/{$orderId}", [
                'additional_fee' => 10000,
                'discount_amount' => 10000, // Total baru Rp35.000, Sisa Rp20.000
                'notes' => 'Diskon member',
            ])->assertOk()
            ->assertJsonPath('data.total_amount', 35000)
            ->assertJsonPath('data.paid_amount', 15000)
            ->assertJsonPath('data.remaining_amount', 20000);

        // 5. Pelunasan Tunai Rp50.000 -> tercatat Rp20.000, kembalian Rp30.000, status paid
        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/payments', [
                'order_id' => $orderId,
                'amount' => 50000,
                'payment_method' => 'cash',
            ])->assertCreated()
            ->assertJsonPath('data.change_amount', 30000)
            ->assertJsonPath('data.order.payment_status', 'paid')
            ->assertJsonPath('data.order.remaining_amount', 0);

        // 6. Catat pengeluaran Rp12.000 & cek Laporan
        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/expenses', [
                'title' => 'Pewangi Laundry 1L',
                'category' => 'pewangi',
                'amount' => 12000,
            ])->assertCreated();

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/v1/reports/summary?period=daily')
            ->assertOk()
            ->assertJsonPath('data.revenue_collected_total', 35000)
            ->assertJsonPath('data.expense_total', 12000)
            ->assertJsonPath('data.net_cashflow', 23000);
    }

    public function test_idempotent_offline_sync_push_and_delta_pull(): void
    {
        $owner = User::where('email', 'owner@laundrykita.id')->firstOrFail();
        $cuciExpress = Service::where('name', 'Cuci Express')->firstOrFail();

        $custUuid = (string) Str::uuid();
        $orderUuid = (string) Str::uuid();
        $itemUuid = (string) Str::uuid();
        $payUuid = (string) Str::uuid();
        $idemCust = (string) Str::uuid();
        $idemOrder = (string) Str::uuid();
        $idemItem = (string) Str::uuid();
        $idemPay = (string) Str::uuid();

        $batchPayload = [
            'device_id' => 'K1',
            'operations' => [
                [
                    'idempotency_key' => $idemCust,
                    'entity_type' => 'customers',
                    'entity_id' => $custUuid,
                    'action' => 'upsert',
                    'payload' => [
                        'name' => 'Pelanggan Offline',
                        'phone' => '081900001122',
                        'sync_version' => 1,
                    ],
                ],
                [
                    'idempotency_key' => $idemOrder,
                    'entity_type' => 'orders',
                    'entity_id' => $orderUuid,
                    'action' => 'upsert',
                    'payload' => [
                        'order_number' => 'LK-20261126-K1-0001',
                        'customer_id' => $custUuid,
                        'customer_name_snapshot' => 'Pelanggan Offline',
                        'customer_phone_snapshot' => '081900001122',
                        'created_by_name' => 'Kasir Offline',
                        'transaction_date' => now()->toIso8601String(),
                        'estimated_completion_at' => now()->addHours(6)->toIso8601String(),
                        'laundry_status' => 'received',
                        'subtotal_amount' => 24000,
                        'total_amount' => 24000,
                        'paid_amount' => 24000,
                        'remaining_amount' => 0,
                        'payment_status' => 'paid',
                        'sync_version' => 1,
                        'device_id' => 'K1',
                    ],
                ],
                [
                    'idempotency_key' => $idemItem,
                    'entity_type' => 'order_items',
                    'entity_id' => $itemUuid,
                    'action' => 'upsert',
                    'payload' => [
                        'order_id' => $orderUuid,
                        'service_id' => $cuciExpress->id,
                        'service_name_snapshot' => $cuciExpress->name,
                        'unit_type' => 'kg',
                        'weight_kg' => 2.0,
                        'unit_price' => 12000,
                        'subtotal' => 24000,
                    ],
                ],
                [
                    'idempotency_key' => $idemPay,
                    'entity_type' => 'payments',
                    'entity_id' => $payUuid,
                    'action' => 'upsert',
                    'payload' => [
                        'order_id' => $orderUuid,
                        'amount' => 24000,
                        'payment_method' => 'cash',
                        'payment_type' => 'full',
                        'payment_date' => now()->toIso8601String(),
                        'received_by_name' => 'Kasir Offline',
                    ],
                ],
            ],
        ];

        // Push pertama -> semua status 'synced'
        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/sync/push', $batchPayload)
            ->assertOk()
            ->assertJsonPath('data.results.0.status', 'synced')
            ->assertJsonPath('data.results.3.status', 'synced');

        // Push ulang dengan idempotency_key yang sama (simulasi retry jaringan) -> tidak menggandakan data!
        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/sync/push', $batchPayload)
            ->assertOk()
            ->assertJsonPath('data.results.0.status', 'already_synced')
            ->assertJsonPath('data.results.3.status', 'already_synced');

        $this->assertEquals(1, Customer::where('id', $custUuid)->count());

        // Delta Pull mengambil data yang telah tersinkron
        $pullRes = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/v1/sync/pull')
            ->assertOk();
        $this->assertNotEmpty($pullRes->json('data.orders'));
    }
}
