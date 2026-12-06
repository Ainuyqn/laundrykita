<?php

namespace App\Services;

use App\Models\Customer;
use App\Models\Expense;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\OrderStatusHistory;
use App\Models\Outlet;
use App\Models\Payment;
use App\Models\Service;
use App\Models\Setting;
use App\Models\SyncLog;
use App\Models\User;
use Carbon\Carbon;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Throwable;

class SyncDomainService
{
    public function __construct(
        private readonly OrderDomainService $orderService
    ) {}

    /**
     * Memproses batch antrean sinkronisasi dari klien mobile secara Idempotent & Conflict-Safe.
     */
    public function processPushBatch(User $user, string $deviceId, array $operations): array
    {
        $results = [];
        $outletId = $user->outlet_id;

        foreach ($operations as $op) {
            $idempotencyKey = $op['idempotency_key'];
            $entityType = $op['entity_type'];
            $entityId = $op['entity_id'];
            $action = $op['action'];
            $payload = $op['payload'] ?? [];

            // 1. Pemeriksaan Idempotensi: cegah duplikasi apabila request yang sama terkirim ulang
            $existingLog = SyncLog::where('idempotency_key', $idempotencyKey)->first();
            if ($existingLog && in_array($existingLog->status, ['synced', 'conflict_resolved'], true)) {
                $results[] = [
                    'idempotency_key' => $idempotencyKey,
                    'entity_type' => $entityType,
                    'entity_id' => $entityId,
                    'status' => 'already_synced',
                ];

                continue;
            }

            try {
                $statusResult = DB::transaction(function () use (
                    $outletId,
                    $deviceId,
                    $idempotencyKey,
                    $entityType,
                    $entityId,
                    $action,
                    $payload
                ) {
                    $outcome = $this->applySingleEntityMutation(
                        $outletId,
                        $entityType,
                        $entityId,
                        $action,
                        $payload
                    );

                    SyncLog::updateOrCreate(
                        ['idempotency_key' => $idempotencyKey],
                        [
                            'outlet_id' => $outletId,
                            'device_id' => $deviceId,
                            'entity_type' => $entityType,
                            'entity_id' => $entityId,
                            'action' => $action,
                            'status' => $outcome,
                            'error_message' => null,
                            'payload_snapshot' => json_encode($payload),
                            'synced_at' => now(),
                        ]
                    );

                    return $outcome;
                });

                $results[] = [
                    'idempotency_key' => $idempotencyKey,
                    'entity_type' => $entityType,
                    'entity_id' => $entityId,
                    'status' => $statusResult,
                ];
            } catch (Throwable $e) {
                Log::warning('Sync push item failed', [
                    'idempotency_key' => $idempotencyKey,
                    'entity_type' => $entityType,
                    'entity_id' => $entityId,
                    'error' => $e->getMessage(),
                ]);

                SyncLog::updateOrCreate(
                    ['idempotency_key' => $idempotencyKey],
                    [
                        'outlet_id' => $outletId,
                        'device_id' => $deviceId,
                        'entity_type' => $entityType,
                        'entity_id' => $entityId,
                        'action' => $action,
                        'status' => 'failed',
                        'error_message' => $e->getMessage(),
                        'payload_snapshot' => json_encode($payload),
                    ]
                );

                $results[] = [
                    'idempotency_key' => $idempotencyKey,
                    'entity_type' => $entityType,
                    'entity_id' => $entityId,
                    'status' => 'failed',
                    'error' => $e->getMessage(),
                ];
            }
        }

        return [
            'server_time' => now()->utc()->toIso8601String(),
            'results' => $results,
        ];
    }

    private function applySingleEntityMutation(
        string $outletId,
        string $entityType,
        string $entityId,
        string $action,
        array $payload
    ): string {
        return match ($entityType) {
            'outlets' => $this->syncOutlet($outletId, $payload),
            'customers' => $this->syncVersionedModel(Customer::class, $outletId, $entityId, $action, $payload, [
                'name', 'phone', 'address', 'notes', 'device_id',
            ]),
            'services' => $this->syncVersionedModel(Service::class, $outletId, $entityId, $action, $payload, [
                'name', 'category', 'unit_type', 'price', 'estimated_hours', 'description', 'is_active', 'device_id',
            ]),
            'orders' => $this->syncOrder($outletId, $entityId, $action, $payload),
            'order_items' => $this->syncOrderItem($entityId, $action, $payload),
            'order_status_histories' => $this->syncStatusHistory($entityId, $payload),
            'payments' => $this->syncPayment($outletId, $entityId, $payload),
            'expenses' => $this->syncVersionedModel(Expense::class, $outletId, $entityId, $action, $payload, [
                'title', 'category', 'amount', 'expense_date', 'recorded_by_name', 'notes', 'device_id',
            ]),
            'settings' => $this->syncSetting($outletId, $entityId, $payload),
            default => 'ignored_unknown_entity',
        };
    }

    private function syncOutlet(string $outletId, array $payload): string
    {
        $outlet = Outlet::find($outletId);
        if (! $outlet) {
            return 'synced';
        }
        $outlet->update([
            'name' => $payload['name'] ?? $outlet->name,
            'address' => $payload['address'] ?? $outlet->address,
            'phone' => $payload['phone'] ?? $outlet->phone,
            'sync_status' => 'synced',
            'sync_version' => max($outlet->sync_version, (int) ($payload['sync_version'] ?? 1)),
        ]);

        return 'synced';
    }

    private function syncVersionedModel(
        string $modelClass,
        string $outletId,
        string $entityId,
        string $action,
        array $payload,
        array $allowedFields
    ): string {
        /** @var Model $existing */
        $existing = $modelClass::withTrashed()->find($entityId);
        $incomingVersion = (int) ($payload['sync_version'] ?? 1);

        if ($action === 'delete' || ! empty($payload['deleted_at'])) {
            if ($existing && ! $existing->trashed()) {
                $existing->delete();
            }

            return 'synced';
        }

        // Resolusi konflik aman berbasis versi: jika server sudah lebih baru, jangan timpa buta
        if ($existing && $existing->sync_version > $incomingVersion) {
            return 'conflict_resolved';
        }

        $attributes = ['outlet_id' => $outletId, 'sync_status' => 'synced', 'sync_version' => $incomingVersion];
        foreach ($allowedFields as $field) {
            if (array_key_exists($field, $payload)) {
                $attributes[$field] = $payload[$field];
            }
        }

        if ($existing) {
            if ($existing->trashed()) {
                $existing->restore();
            }
            $existing->update($attributes);
        } else {
            $attributes['id'] = $entityId;
            $modelClass::create($attributes);
        }

        return 'synced';
    }

    private function syncOrder(string $outletId, string $entityId, string $action, array $payload): string
    {
        $existing = Order::withTrashed()->find($entityId);
        $incomingVersion = (int) ($payload['sync_version'] ?? 1);

        if ($action === 'delete' || ! empty($payload['deleted_at'])) {
            if ($existing && ! $existing->trashed()) {
                $existing->delete();
            }

            return 'synced';
        }

        $orderNumber = $payload['order_number'] ?? ('LK-SYNC-'.substr($entityId, 0, 8));
        // Pencegahan tabrakan order_number apabila 2 perangkat offline memakai nomor urut harian yang sama
        $conflictingNumber = Order::withTrashed()
            ->where('outlet_id', $outletId)
            ->where('order_number', $orderNumber)
            ->where('id', '!=', $entityId)
            ->exists();

        if ($conflictingNumber) {
            $deviceSuffix = strtoupper((string) ($payload['device_id'] ?? substr($entityId, 0, 4)));
            $orderNumber = "{$orderNumber}-{$deviceSuffix}";
        }

        // Jika order sudah ada dengan versi lebih tinggi, jangan menimpa total keuangan secara membabi buta;
        // rekonsiliasi paid_amount dari tabel payments!
        if ($existing && $existing->sync_version > $incomingVersion) {
            $this->reconcileOrderPayments($existing);

            return 'conflict_resolved';
        }

        $validCreatedBy = isset($payload['created_by']) && User::where('id', $payload['created_by'])->exists()
            ? $payload['created_by']
            : null;

        $attrs = [
            'outlet_id' => $outletId,
            'order_number' => $orderNumber,
            'customer_id' => $payload['customer_id'],
            'customer_name_snapshot' => $payload['customer_name_snapshot'] ?? 'Pelanggan',
            'customer_phone_snapshot' => $payload['customer_phone_snapshot'] ?? '',
            'created_by' => $validCreatedBy,
            'created_by_name' => $payload['created_by_name'] ?? 'Kasir',
            'transaction_date' => isset($payload['transaction_date']) ? Carbon::parse($payload['transaction_date']) : now(),
            'estimated_completion_at' => isset($payload['estimated_completion_at']) ? Carbon::parse($payload['estimated_completion_at']) : now()->addHours(48),
            'picked_up_at' => ! empty($payload['picked_up_at']) ? Carbon::parse($payload['picked_up_at']) : null,
            'laundry_status' => $payload['laundry_status'] ?? 'received',
            'subtotal_amount' => (int) ($payload['subtotal_amount'] ?? 0),
            'additional_fee' => (int) ($payload['additional_fee'] ?? 0),
            'additional_fee_note' => $payload['additional_fee_note'] ?? null,
            'discount_amount' => (int) ($payload['discount_amount'] ?? 0),
            'total_amount' => (int) ($payload['total_amount'] ?? 0),
            'paid_amount' => (int) ($payload['paid_amount'] ?? 0),
            'remaining_amount' => (int) ($payload['remaining_amount'] ?? 0),
            'payment_status' => $payload['payment_status'] ?? 'unpaid',
            'notes' => $payload['notes'] ?? null,
            'sync_status' => 'synced',
            'sync_version' => $incomingVersion,
            'device_id' => $payload['device_id'] ?? null,
        ];

        if ($existing) {
            $existing->update($attrs);
            $this->reconcileOrderPayments($existing);
        } else {
            $attrs['id'] = $entityId;
            $created = Order::create($attrs);
            $this->reconcileOrderPayments($created);
        }

        return 'synced';
    }

    private function syncOrderItem(string $entityId, string $action, array $payload): string
    {
        if ($action === 'delete' || ! empty($payload['deleted_at'])) {
            OrderItem::where('id', $entityId)->delete();

            return 'synced';
        }

        OrderItem::updateOrCreate(
            ['id' => $entityId],
            [
                'order_id' => $payload['order_id'],
                'service_id' => $payload['service_id'],
                'service_name_snapshot' => $payload['service_name_snapshot'] ?? 'Layanan',
                'unit_type' => $payload['unit_type'] ?? 'kg',
                'weight_kg' => (float) ($payload['weight_kg'] ?? 0),
                'quantity' => (int) ($payload['quantity'] ?? 0),
                'unit_price' => (int) ($payload['unit_price'] ?? 0),
                'subtotal' => (int) ($payload['subtotal'] ?? 0),
                'notes' => $payload['notes'] ?? null,
                'sync_status' => 'synced',
                'sync_version' => (int) ($payload['sync_version'] ?? 1),
            ]
        );

        return 'synced';
    }

    private function syncStatusHistory(string $entityId, array $payload): string
    {
        $validChangedBy = isset($payload['changed_by']) && User::where('id', $payload['changed_by'])->exists()
            ? $payload['changed_by']
            : null;

        // Append-only berdasarkan UUID
        OrderStatusHistory::firstOrCreate(
            ['id' => $entityId],
            [
                'order_id' => $payload['order_id'],
                'previous_status' => $payload['previous_status'] ?? null,
                'new_status' => $payload['new_status'] ?? 'received',
                'changed_by' => $validChangedBy,
                'changed_by_name' => $payload['changed_by_name'] ?? 'Petugas',
                'notes' => $payload['notes'] ?? null,
                'changed_at' => isset($payload['changed_at']) ? Carbon::parse($payload['changed_at']) : now(),
                'sync_status' => 'synced',
                'device_id' => $payload['device_id'] ?? null,
            ]
        );

        return 'synced';
    }

    private function syncPayment(string $outletId, string $entityId, array $payload): string
    {
        $validReceivedBy = isset($payload['received_by']) && User::where('id', $payload['received_by'])->exists()
            ? $payload['received_by']
            : null;

        // Buku besar pembayaran bersifat Append-Only & Idempotent berdasarkan UUID payment
        $payment = Payment::withTrashed()->firstOrCreate(
            ['id' => $entityId],
            [
                'outlet_id' => $outletId,
                'order_id' => $payload['order_id'],
                'amount' => (int) $payload['amount'],
                'payment_method' => $payload['payment_method'] ?? 'cash',
                'payment_type' => $payload['payment_type'] ?? 'partial',
                'payment_date' => isset($payload['payment_date']) ? Carbon::parse($payload['payment_date']) : now(),
                'received_by' => $validReceivedBy,
                'received_by_name' => $payload['received_by_name'] ?? 'Kasir',
                'notes' => $payload['notes'] ?? null,
                'sync_status' => 'synced',
                'sync_version' => (int) ($payload['sync_version'] ?? 1),
                'device_id' => $payload['device_id'] ?? null,
            ]
        );

        $order = Order::find($payment->order_id);
        if ($order) {
            $this->reconcileOrderPayments($order);
        }

        return 'synced';
    }

    private function syncSetting(string $outletId, string $entityId, array $payload): string
    {
        $key = $payload['setting_key'] ?? null;
        if (! $key) {
            return 'synced';
        }

        Setting::updateOrCreate(
            ['outlet_id' => $outletId, 'setting_key' => $key],
            [
                'id' => Setting::where('outlet_id', $outletId)->where('setting_key', $key)->value('id') ?? $entityId,
                'setting_value' => (string) ($payload['setting_value'] ?? ''),
                'sync_status' => 'synced',
                'sync_version' => (int) ($payload['sync_version'] ?? 1),
            ]
        );

        return 'synced';
    }

    private function reconcileOrderPayments(Order $order): void
    {
        $sumPaid = (int) Payment::where('order_id', $order->id)->sum('amount');
        if ($sumPaid > 0 || $order->payments()->exists()) {
            $remaining = max(0, $order->total_amount - $sumPaid);
            $order->update([
                'paid_amount' => $sumPaid,
                'remaining_amount' => $remaining,
                'payment_status' => $this->orderService->resolvePaymentStatus($order->total_amount, $sumPaid),
            ]);
        }
    }

    /**
     * Mengambil perubahan data pada outlet sejak stempel waktu `$since` (Delta Pull).
     */
    public function pullChanges(User $user, ?string $since): array
    {
        $outletId = $user->outlet_id;
        $sinceDt = $since ? Carbon::parse($since) : null;

        $filterSince = fn ($query) => $sinceDt
            ? $query->where('updated_at', '>=', $sinceDt)
            : $query;

        $orderIdsQuery = Order::withTrashed()->where('outlet_id', $outletId);
        if ($sinceDt) {
            $orderIdsQuery->where('updated_at', '>=', $sinceDt);
        }
        $changedOrderIds = $orderIdsQuery->pluck('id');

        return [
            'server_time' => now()->utc()->toIso8601String(),
            'outlet' => Outlet::find($outletId),
            'customers' => $filterSince(Customer::withTrashed()->where('outlet_id', $outletId))->get(),
            'services' => $filterSince(Service::withTrashed()->where('outlet_id', $outletId))->get(),
            'orders' => $filterSince(Order::withTrashed()->where('outlet_id', $outletId))->get(),
            'order_items' => $sinceDt
                ? OrderItem::withTrashed()->whereIn('order_id', $changedOrderIds)->get()
                : OrderItem::withTrashed()->whereIn('order_id', Order::withTrashed()->where('outlet_id', $outletId)->select('id'))->get(),
            'order_status_histories' => $sinceDt
                ? OrderStatusHistory::whereIn('order_id', $changedOrderIds)->get()
                : OrderStatusHistory::whereIn('order_id', Order::withTrashed()->where('outlet_id', $outletId)->select('id'))->get(),
            'payments' => $filterSince(Payment::withTrashed()->where('outlet_id', $outletId))->get(),
            'expenses' => $filterSince(Expense::withTrashed()->where('outlet_id', $outletId))->get(),
            'settings' => $filterSince(Setting::where('outlet_id', $outletId))->get(),
        ];
    }
}
