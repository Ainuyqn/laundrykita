<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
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
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class SystemControlController extends Controller
{
    public function overview(Request $request): JsonResponse
    {
        $owner = $request->user();
        $outletId = $owner->outlet_id;

        return response()->json([
            'success' => true,
            'data' => [
                'security_mode' => 'OWNER_ONLY',
                'public_registration' => false,
                'active_tokens_count' => $owner->tokens()->count(),
                'table_counts' => [
                    'outlets' => Outlet::count(),
                    'users' => User::count(),
                    'customers' => Customer::withTrashed()->where('outlet_id', $outletId)->count(),
                    'services' => Service::withTrashed()->where('outlet_id', $outletId)->count(),
                    'orders' => Order::withTrashed()->where('outlet_id', $outletId)->count(),
                    'order_items' => OrderItem::withTrashed()->count(),
                    'order_status_histories' => OrderStatusHistory::count(),
                    'payments' => Payment::withTrashed()->where('outlet_id', $outletId)->count(),
                    'expenses' => Expense::withTrashed()->where('outlet_id', $outletId)->count(),
                    'settings' => Setting::where('outlet_id', $outletId)->count(),
                    'sync_logs' => SyncLog::where('outlet_id', $outletId)->count(),
                ],
                'recent_sync_logs' => SyncLog::where('outlet_id', $outletId)
                    ->orderByDesc('updated_at')
                    ->limit(20)
                    ->get(),
            ],
        ]);
    }
}
