<?php

namespace App\Services;

use App\Models\Expense;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\Payment;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;

class ReportDomainService
{
    public function generateSummary(string $outletId, string $period = 'monthly', ?string $start = null, ?string $end = null): array
    {
        [$startDt, $endDt] = $this->resolvePeriodRange($period, $start, $end);

        $ordersQuery = Order::where('outlet_id', $outletId)
            ->whereBetween('transaction_date', [$startDt, $endDt]);

        $ordersCount = (clone $ordersQuery)->count();
        $grossOrderValue = (int) (clone $ordersQuery)->sum('total_amount');
        $discountTotal = (int) (clone $ordersQuery)->sum('discount_amount');

        $revenueTotal = (int) Payment::where('outlet_id', $outletId)
            ->whereBetween('payment_date', [$startDt, $endDt])
            ->sum('amount');

        $paymentMethods = Payment::where('outlet_id', $outletId)
            ->whereBetween('payment_date', [$startDt, $endDt])
            ->select('payment_method', DB::raw('COUNT(*) as tx_count'), DB::raw('SUM(amount) as total_amount'))
            ->groupBy('payment_method')
            ->get();

        $expenseTotal = (int) Expense::where('outlet_id', $outletId)
            ->whereBetween('expense_date', [$startDt, $endDt])
            ->sum('amount');

        $receivableOrders = Order::where('outlet_id', $outletId)
            ->whereIn('payment_status', ['unpaid', 'partial'])
            ->get();

        $topServices = OrderItem::query()
            ->join('orders', 'orders.id', '=', 'order_items.order_id')
            ->where('orders.outlet_id', $outletId)
            ->whereNull('orders.deleted_at')
            ->whereBetween('orders.transaction_date', [$startDt, $endDt])
            ->select(
                'order_items.service_id',
                'order_items.service_name_snapshot as service_name',
                'order_items.unit_type',
                DB::raw('COUNT(order_items.id) as usage_count'),
                DB::raw('SUM(order_items.weight_kg) as total_weight_kg'),
                DB::raw('SUM(order_items.quantity) as total_quantity_pcs'),
                DB::raw('SUM(order_items.subtotal) as total_subtotal_amount')
            )
            ->groupBy('order_items.service_id', 'order_items.service_name_snapshot', 'order_items.unit_type')
            ->orderByDesc('usage_count')
            ->orderByDesc('total_subtotal_amount')
            ->limit(10)
            ->get();

        $topCustomers = Order::where('outlet_id', $outletId)
            ->whereBetween('transaction_date', [$startDt, $endDt])
            ->select(
                'customer_id',
                'customer_name_snapshot as customer_name',
                'customer_phone_snapshot as customer_phone',
                DB::raw('COUNT(id) as orders_count'),
                DB::raw('SUM(total_amount) as total_order_amount'),
                DB::raw('SUM(remaining_amount) as total_remaining_amount')
            )
            ->groupBy('customer_id', 'customer_name_snapshot', 'customer_phone_snapshot')
            ->orderByDesc('total_order_amount')
            ->limit(10)
            ->get();

        return [
            'period' => $period,
            'period_start' => $startDt->toIso8601String(),
            'period_end' => $endDt->toIso8601String(),
            'orders_count' => $ordersCount,
            'gross_order_value_total' => $grossOrderValue,
            'discount_total' => $discountTotal,
            'revenue_collected_total' => $revenueTotal,
            'expense_total' => $expenseTotal,
            'net_cashflow' => $revenueTotal - $expenseTotal,
            'receivables_count' => $receivableOrders->count(),
            'receivables_total_amount' => (int) $receivableOrders->sum('remaining_amount'),
            'payment_method_breakdowns' => $paymentMethods,
            'top_services' => $topServices,
            'top_customers' => $topCustomers,
        ];
    }

    private function resolvePeriodRange(string $period, ?string $start, ?string $end): array
    {
        $now = now();

        return match ($period) {
            'daily' => [$now->copy()->startOfDay(), $now->copy()->endOfDay()],
            'weekly' => [$now->copy()->subDays(6)->startOfDay(), $now->copy()->endOfDay()],
            'yearly' => [$now->copy()->startOfYear(), $now->copy()->endOfYear()],
            'custom' => [
                $start ? Carbon::parse($start)->startOfDay() : $now->copy()->startOfMonth(),
                $end ? Carbon::parse($end)->endOfDay() : $now->copy()->endOfDay(),
            ],
            default => [$now->copy()->startOfMonth(), $now->copy()->endOfMonth()],
        };
    }
}
