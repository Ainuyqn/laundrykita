<?php

namespace App\Services;

use App\Models\Order;
use App\Models\Payment;
use App\Models\User;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;
use InvalidArgumentException;

class PaymentDomainService
{
    public function __construct(
        private readonly OrderDomainService $orderService
    ) {}

    public function recordPayment(Order $order, User $staff, array $data): array
    {
        return DB::transaction(function () use ($order, $staff, $data) {
            $currentPaid = (int) Payment::where('order_id', $order->id)->sum('amount');
            $currentRemaining = max(0, $order->total_amount - $currentPaid);

            if ($currentRemaining <= 0) {
                throw new InvalidArgumentException("Pesanan {$order->order_number} sudah berstatus Lunas.");
            }

            $tendered = (int) $data['amount'];
            $recorded = min($tendered, $currentRemaining);
            $change = max(0, $tendered - $currentRemaining);
            $newPaid = $currentPaid + $recorded;
            $newRemaining = max(0, $order->total_amount - $newPaid);

            $paymentType = $data['payment_type'] ?? match (true) {
                $currentPaid === 0 && $newRemaining === 0 => 'full',
                $currentPaid === 0 && $newRemaining > 0 => 'dp',
                $newRemaining === 0 => 'settlement',
                default => 'partial',
            };

            $payment = Payment::create([
                'id' => $data['id'] ?? null,
                'outlet_id' => $order->outlet_id,
                'order_id' => $order->id,
                'amount' => $recorded,
                'payment_method' => $data['payment_method'],
                'payment_type' => $paymentType,
                'payment_date' => isset($data['payment_date'])
                    ? Carbon::parse($data['payment_date'])
                    : now(),
                'received_by' => $staff->id,
                'received_by_name' => $staff->name,
                'notes' => $data['notes'] ?? null,
                'sync_status' => 'synced',
            ]);

            $order->update([
                'paid_amount' => $newPaid,
                'remaining_amount' => $newRemaining,
                'payment_status' => $this->orderService->resolvePaymentStatus($order->total_amount, $newPaid),
                'sync_version' => $order->sync_version + 1,
            ]);

            return [
                'payment' => $payment,
                'order' => $order->fresh(['items', 'statusHistories', 'payments']),
                'change_amount' => $change,
            ];
        });
    }
}
