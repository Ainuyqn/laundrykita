<?php

namespace App\Services;

use App\Models\Customer;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\OrderStatusHistory;
use App\Models\Payment;
use App\Models\Service;
use App\Models\User;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;
use InvalidArgumentException;

class OrderDomainService
{
    public const STATUS_STEPS = [
        'received' => 1,
        'queued' => 2,
        'washing' => 3,
        'drying' => 4,
        'ironing' => 5,
        'packing' => 6,
        'ready_for_pickup' => 7,
        'picked_up' => 8,
        'completed' => 9,
    ];

    public function generateOrderNumber(string $outletId, Carbon $date, ?string $deviceCode = null): string
    {
        $dateToken = $date->format('Ymd');
        $prefix = $deviceCode
            ? "LK-{$dateToken}-".strtoupper($deviceCode).'-'
            : "LK-{$dateToken}-";

        $count = Order::withTrashed()
            ->where('outlet_id', $outletId)
            ->where('order_number', 'like', "{$prefix}%")
            ->count();

        do {
            $count++;
            $candidate = $prefix.str_pad((string) $count, 4, '0', STR_PAD_LEFT);
        } while (Order::withTrashed()->where('outlet_id', $outletId)->where('order_number', $candidate)->exists());

        return $candidate;
    }

    public function createOrder(User $staff, array $data): Order
    {
        return DB::transaction(function () use ($staff, $data) {
            $outletId = $staff->outlet_id;
            $customer = Customer::where('outlet_id', $outletId)
                ->findOrFail($data['customer_id']);

            $servicesSubtotal = 0;
            $maxHours = 24;
            $preparedItems = [];

            foreach ($data['items'] as $rawItem) {
                $service = Service::where('outlet_id', $outletId)
                    ->findOrFail($rawItem['service_id']);

                $weightKg = (float) ($rawItem['weight_kg'] ?? 0);
                $quantity = (int) ($rawItem['quantity'] ?? 0);

                if ($service->unit_type === 'kg') {
                    if ($weightKg <= 0) {
                        throw new InvalidArgumentException("Berat untuk layanan {$service->name} harus lebih dari 0 kg.");
                    }
                    $subtotal = (int) round($weightKg * $service->price);
                } else {
                    if ($quantity <= 0) {
                        throw new InvalidArgumentException("Jumlah barang untuk layanan {$service->name} minimal 1 pcs.");
                    }
                    $subtotal = $quantity * $service->price;
                }

                $servicesSubtotal += $subtotal;
                $maxHours = max($maxHours, $service->estimated_hours);

                $preparedItems[] = [
                    'service_id' => $service->id,
                    'service_name_snapshot' => $service->name,
                    'unit_type' => $service->unit_type,
                    'weight_kg' => $service->unit_type === 'kg' ? $weightKg : 0,
                    'quantity' => $quantity,
                    'unit_price' => $service->price,
                    'subtotal' => $subtotal,
                    'notes' => $rawItem['notes'] ?? null,
                ];
            }

            $additionalFee = (int) ($data['additional_fee'] ?? 0);
            $discountAmount = (int) ($data['discount_amount'] ?? 0);

            if ($discountAmount > ($servicesSubtotal + $additionalFee)) {
                throw new InvalidArgumentException('Diskon tidak boleh melebihi total layanan ditambah biaya tambahan.');
            }

            $grandTotal = max(0, $servicesSubtotal + $additionalFee - $discountAmount);
            $initialPay = min((int) ($data['initial_payment_amount'] ?? 0), $grandTotal);
            $remaining = max(0, $grandTotal - $initialPay);
            $paymentStatus = $this->resolvePaymentStatus($grandTotal, $initialPay);

            $txDate = isset($data['transaction_date'])
                ? Carbon::parse($data['transaction_date'])
                : now();
            $estDate = isset($data['estimated_completion_at'])
                ? Carbon::parse($data['estimated_completion_at'])
                : $txDate->copy()->addHours($maxHours);

            $orderNumber = $data['order_number'] ?? $this->generateOrderNumber($outletId, $txDate, $data['device_id'] ?? null);

            $order = Order::create([
                'id' => $data['id'] ?? null,
                'outlet_id' => $outletId,
                'order_number' => $orderNumber,
                'customer_id' => $customer->id,
                'customer_name_snapshot' => $customer->name,
                'customer_phone_snapshot' => $customer->phone,
                'created_by' => $staff->id,
                'created_by_name' => $staff->name,
                'transaction_date' => $txDate,
                'estimated_completion_at' => $estDate,
                'laundry_status' => 'received',
                'subtotal_amount' => $servicesSubtotal,
                'additional_fee' => $additionalFee,
                'additional_fee_note' => $data['additional_fee_note'] ?? null,
                'discount_amount' => $discountAmount,
                'total_amount' => $grandTotal,
                'paid_amount' => $initialPay,
                'remaining_amount' => $remaining,
                'payment_status' => $paymentStatus,
                'notes' => $data['notes'] ?? null,
                'sync_status' => 'synced',
                'sync_version' => 1,
                'device_id' => $data['device_id'] ?? 'SERVER',
            ]);

            foreach ($preparedItems as $itemData) {
                $itemData['order_id'] = $order->id;
                OrderItem::create($itemData);
            }

            OrderStatusHistory::create([
                'order_id' => $order->id,
                'previous_status' => null,
                'new_status' => 'received',
                'changed_by' => $staff->id,
                'changed_by_name' => $staff->name,
                'notes' => 'Pesanan diterima',
                'changed_at' => $txDate,
                'sync_status' => 'synced',
            ]);

            if ($initialPay > 0) {
                Payment::create([
                    'outlet_id' => $outletId,
                    'order_id' => $order->id,
                    'amount' => $initialPay,
                    'payment_method' => $data['payment_method'] ?? 'cash',
                    'payment_type' => $remaining === 0 ? 'full' : 'dp',
                    'payment_date' => $txDate,
                    'received_by' => $staff->id,
                    'received_by_name' => $staff->name,
                    'notes' => $data['payment_notes'] ?? 'Pembayaran awal transaksi',
                    'sync_status' => 'synced',
                ]);
            }

            return $order->load(['items', 'statusHistories', 'payments']);
        });
    }

    public function updateOrderDetails(Order $order, array $data): Order
    {
        return DB::transaction(function () use ($order, $data) {
            $additionalFee = (int) ($data['additional_fee'] ?? $order->additional_fee);
            $discountAmount = (int) ($data['discount_amount'] ?? $order->discount_amount);

            if ($discountAmount > ($order->subtotal_amount + $additionalFee)) {
                throw new InvalidArgumentException('Diskon tidak boleh melebihi total layanan ditambah biaya tambahan.');
            }

            $newGrandTotal = max(1, $order->subtotal_amount + $additionalFee - $discountAmount);
            // Jangan pernah menghapus riwayat pembayaran: hitung ulang dari tabel payments!
            $actualPaid = (int) Payment::where('order_id', $order->id)->sum('amount');
            $newRemaining = max(0, $newGrandTotal - $actualPaid);

            $order->update([
                'additional_fee' => $additionalFee,
                'additional_fee_note' => array_key_exists('additional_fee_note', $data)
                    ? $data['additional_fee_note']
                    : $order->additional_fee_note,
                'discount_amount' => $discountAmount,
                'total_amount' => $newGrandTotal,
                'paid_amount' => $actualPaid,
                'remaining_amount' => $newRemaining,
                'payment_status' => $this->resolvePaymentStatus($newGrandTotal, $actualPaid),
                'estimated_completion_at' => isset($data['estimated_completion_at'])
                    ? Carbon::parse($data['estimated_completion_at'])
                    : $order->estimated_completion_at,
                'notes' => array_key_exists('notes', $data) ? $data['notes'] : $order->notes,
                'sync_version' => $order->sync_version + 1,
            ]);

            return $order->fresh(['items', 'statusHistories', 'payments']);
        });
    }

    public function updateStatus(Order $order, User $staff, string $newStatus, ?string $notes = null): Order
    {
        if (! array_key_exists($newStatus, self::STATUS_STEPS)) {
            throw new InvalidArgumentException('Status proses laundry tidak valid.');
        }
        if ($order->laundry_status === 'completed') {
            throw new InvalidArgumentException('Pesanan yang sudah Selesai tidak dapat diubah lagi.');
        }

        return DB::transaction(function () use ($order, $staff, $newStatus, $notes) {
            $prevStatus = $order->laundry_status;
            $pickedUpAt = in_array($newStatus, ['picked_up', 'completed'], true)
                ? ($order->picked_up_at ?? now())
                : $order->picked_up_at;

            $order->update([
                'laundry_status' => $newStatus,
                'picked_up_at' => $pickedUpAt,
                'sync_version' => $order->sync_version + 1,
            ]);

            OrderStatusHistory::create([
                'order_id' => $order->id,
                'previous_status' => $prevStatus,
                'new_status' => $newStatus,
                'changed_by' => $staff->id,
                'changed_by_name' => $staff->name,
                'notes' => $notes,
                'changed_at' => now(),
                'sync_status' => 'synced',
            ]);

            return $order->fresh(['items', 'statusHistories', 'payments']);
        });
    }

    public function resolvePaymentStatus(int $total, int $paid): string
    {
        if ($paid <= 0 && $total > 0) {
            return 'unpaid';
        }
        if ($paid >= $total) {
            return 'paid';
        }

        return 'partial';
    }
}
