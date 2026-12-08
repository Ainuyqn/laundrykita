<?php

namespace Tests\Feature;

use App\Models\Customer;
use App\Models\Outlet;
use App\Models\Service;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Hash;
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

    private function createTestOwner(): User
    {
        $outlet = Outlet::firstOrFail();

        return User::create([
            'id' => DatabaseSeeder::DEFAULT_OWNER_ID,
            'outlet_id' => $outlet->id,
            'name' => 'Pemilik Utama Test',
            'email' => 'owner@laundrykita.id',
            'password' => Hash::make('StrongVault#2026'),
            'role' => User::ROLE_OWNER,
            'is_active' => true,
        ]);
    }

    public function test_one_time_owner_setup_locks_further_registration_and_blocks_non_owner(): void
    {
        $this->getJson('/api/v1/health')
            ->assertOk()
            ->assertJsonPath('success', true);

        // 1. Sebelum setup: owner_initialized = false
        $this->getJson('/api/v1/auth/owner-status')
            ->assertOk()
            ->assertJsonPath('data.owner_only_mode', true)
            ->assertJsonPath('data.owner_initialized', false)
            ->assertJsonPath('data.public_registration_enabled', false);

        // 2. Endpoint tanpa token wajib ditolak 401
        $this->getJson('/api/v1/reports/summary')->assertStatus(401);
        $this->getJson('/api/v1/system/overview')->assertStatus(401);

        // 3. Setup Owner pertama kali dengan password kuat berhasil (201)
        $setupRes = $this->postJson('/api/v1/auth/setup-owner', [
            'name' => 'Mohamad Owner',
            'email' => 'owner@laundrykita.id',
            'password' => 'StrongVault#2026',
            'business_name' => 'LaundryKita Pusat',
        ])->assertCreated();

        $ownerToken = $setupRes->json('data.token');
        $this->assertNotEmpty($ownerToken);

        // 4. Percobaan pendaftaran akun kedua WAJIB DITOLAK PERMANEN (403)
        $this->postJson('/api/v1/auth/setup-owner', [
            'name' => 'Penyusup Kedua',
            'email' => 'intruder@laundrykita.id',
            'password' => 'Intruder#2026',
        ])->assertStatus(403);

        // Endpoint tambah user publik/staf tidak boleh ada (404)
        $this->withToken($ownerToken)
            ->postJson('/api/v1/users', ['email' => 'staff@laundrykita.id'])
            ->assertStatus(404);

        // 5. Jika ada row non-owner di tabel, middleware EnsureOwnerOnly wajib memblokir (403)
        $legacyNonOwner = User::create([
            'outlet_id' => Outlet::firstOrFail()->id,
            'name' => 'Legacy Non Owner',
            'email' => 'legacy@laundrykita.id',
            'password' => Hash::make('Legacy#2026'),
            'role' => 'operator',
            'is_active' => true,
        ]);
        $legacyToken = $legacyNonOwner->createToken('legacy')->plainTextToken;

        $this->app['auth']->forgetGuards();
        $this->withToken($legacyToken)
            ->getJson('/api/v1/customers')
            ->assertStatus(403);

        // 6. Owner memiliki akses penuh ke seluruh endpoint & pusat kendali sistem
        $this->app['auth']->forgetGuards();
        $this->withToken($ownerToken)
            ->getJson('/api/v1/system/overview')
            ->assertOk()
            ->assertJsonPath('data.security_mode', 'OWNER_ONLY');
    }

    public function test_login_rate_limiting_password_rotation_and_token_invalidation(): void
    {
        $this->createTestOwner();

        // 1. 5x percobaan password salah -> 401, percobaan ke-6 -> 429 Too Many Requests
        for ($i = 0; $i < 5; $i++) {
            $this->postJson('/api/v1/auth/login', [
                'email' => 'owner@laundrykita.id',
                'password' => 'WrongPass123!',
            ])->assertStatus(401);
        }

        $this->postJson('/api/v1/auth/login', [
            'email' => 'owner@laundrykita.id',
            'password' => 'WrongPass123!',
        ])->assertStatus(429);

        // 2. Login dari IP berbeda / setelah reset berhasil & rotasi password mencabut token lama
        $owner = User::where('email', 'owner@laundrykita.id')->firstOrFail();
        $oldToken = $owner->createToken('old-device')->plainTextToken;

        $rotateRes = $this->withToken($oldToken)
            ->putJson('/api/v1/auth/password', [
                'current_password' => 'StrongVault#2026',
                'new_password' => 'NewUltraVault#2027',
            ])->assertOk();

        $newToken = $rotateRes->json('data.token');
        $this->assertNotEmpty($newToken);

        // Token lama harus sudah tidak berlaku (401)
        $this->app['auth']->forgetGuards();
        $this->withToken($oldToken)
            ->getJson('/api/v1/auth/me')
            ->assertStatus(401);

        // Token baru aktif, dan logout mencabutnya
        $this->app['auth']->forgetGuards();
        $this->withToken($newToken)
            ->postJson('/api/v1/auth/logout')
            ->assertOk();

        $this->app['auth']->forgetGuards();
        $this->withToken($newToken)
            ->getJson('/api/v1/auth/me')
            ->assertStatus(401);
    }

    public function test_end_to_end_customer_order_status_payment_expense_and_report_api(): void
    {
        $owner = $this->createTestOwner();
        $cuciReguler = Service::where('name', 'Cuci Reguler')->firstOrFail();

        $custRes = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/customers', [
                'name' => 'Bapak Hendra',
                'phone' => '081234567899',
                'address' => 'Jl. Sudirman No. 12',
            ])->assertCreated();
        $customerId = $custRes->json('data.id');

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

        $this->actingAs($owner, 'sanctum')
            ->patchJson("/api/v1/orders/{$orderId}/status", [
                'new_status' => 'washing',
                'notes' => 'Masuk mesin cuci #1',
            ])->assertOk()
            ->assertJsonPath('data.laundry_status', 'washing')
            ->assertJsonPath('data.payment_status', 'partial');

        $this->actingAs($owner, 'sanctum')
            ->putJson("/api/v1/orders/{$orderId}", [
                'additional_fee' => 10000,
                'discount_amount' => 10000,
                'notes' => 'Diskon member',
            ])->assertOk()
            ->assertJsonPath('data.total_amount', 35000)
            ->assertJsonPath('data.paid_amount', 15000)
            ->assertJsonPath('data.remaining_amount', 20000);

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/payments', [
                'order_id' => $orderId,
                'amount' => 50000,
                'payment_method' => 'cash',
            ])->assertCreated()
            ->assertJsonPath('data.change_amount', 30000)
            ->assertJsonPath('data.order.payment_status', 'paid')
            ->assertJsonPath('data.order.remaining_amount', 0);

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
        $owner = $this->createTestOwner();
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
                        'created_by_name' => 'Owner',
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
                        'received_by_name' => 'Owner',
                    ],
                ],
            ],
        ];

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/sync/push', $batchPayload)
            ->assertOk()
            ->assertJsonPath('data.results.0.status', 'synced')
            ->assertJsonPath('data.results.3.status', 'synced');

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/v1/sync/push', $batchPayload)
            ->assertOk()
            ->assertJsonPath('data.results.0.status', 'already_synced')
            ->assertJsonPath('data.results.3.status', 'already_synced');

        $this->assertEquals(1, Customer::where('id', $custUuid)->count());

        $pullRes = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/v1/sync/pull')
            ->assertOk();
        $this->assertNotEmpty($pullRes->json('data.orders'));
    }
}
