<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Requests\Api\StoreOrderRequest;
use App\Http\Requests\Api\UpdateOrderRequest;
use App\Http\Requests\Api\UpdateOrderStatusRequest;
use App\Http\Resources\OrderResource;
use App\Models\Order;
use App\Services\OrderDomainService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use InvalidArgumentException;

class OrderController extends Controller
{
    public function __construct(
        private readonly OrderDomainService $orderService
    ) {}

    public function index(Request $request): JsonResponse
    {
        $query = Order::where('outlet_id', $request->user()->outlet_id)
            ->orderByDesc('transaction_date');

        if ($request->filled('laundry_status')) {
            $query->where('laundry_status', $request->query('laundry_status'));
        }
        if ($request->filled('payment_status')) {
            $query->where('payment_status', $request->query('payment_status'));
        }
        if ($request->filled('search')) {
            $kw = trim((string) $request->query('search'));
            $query->where(function ($q) use ($kw) {
                $q->where('order_number', 'like', "%{$kw}%")
                    ->orWhere('customer_name_snapshot', 'like', "%{$kw}%")
                    ->orWhere('customer_phone_snapshot', 'like', "%{$kw}%");
            });
        }

        return response()->json([
            'success' => true,
            'data' => OrderResource::collection($query->get()),
        ]);
    }

    public function store(StoreOrderRequest $request): JsonResponse
    {
        try {
            $order = $this->orderService->createOrder($request->user(), $request->validated());

            return response()->json([
                'success' => true,
                'message' => 'Transaksi laundry berhasil disimpan.',
                'data' => new OrderResource($order),
            ], 201);
        } catch (InvalidArgumentException $e) {
            return response()->json([
                'success' => false,
                'message' => $e->getMessage(),
            ], 422);
        }
    }

    public function show(Request $request, string $id): JsonResponse
    {
        $order = Order::where('outlet_id', $request->user()->outlet_id)
            ->with(['items', 'statusHistories', 'payments'])
            ->findOrFail($id);

        return response()->json([
            'success' => true,
            'data' => new OrderResource($order),
        ]);
    }

    public function update(UpdateOrderRequest $request, string $id): JsonResponse
    {
        $order = Order::where('outlet_id', $request->user()->outlet_id)->findOrFail($id);

        try {
            $updated = $this->orderService->updateOrderDetails($order, $request->validated());

            return response()->json([
                'success' => true,
                'message' => 'Pesanan berhasil diperbarui tanpa menghapus riwayat pembayaran.',
                'data' => new OrderResource($updated),
            ]);
        } catch (InvalidArgumentException $e) {
            return response()->json([
                'success' => false,
                'message' => $e->getMessage(),
            ], 422);
        }
    }

    public function updateStatus(UpdateOrderStatusRequest $request, string $id): JsonResponse
    {
        $order = Order::where('outlet_id', $request->user()->outlet_id)->findOrFail($id);

        try {
            $updated = $this->orderService->updateStatus(
                $order,
                $request->user(),
                $request->validated('new_status'),
                $request->validated('notes')
            );

            return response()->json([
                'success' => true,
                'message' => 'Status proses laundry berhasil diperbarui.',
                'data' => new OrderResource($updated),
            ]);
        } catch (InvalidArgumentException $e) {
            return response()->json([
                'success' => false,
                'message' => $e->getMessage(),
            ], 422);
        }
    }
}
