<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Requests\Api\StorePaymentRequest;
use App\Http\Resources\OrderResource;
use App\Models\Order;
use App\Models\Payment;
use App\Services\PaymentDomainService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use InvalidArgumentException;

class PaymentController extends Controller
{
    public function __construct(
        private readonly PaymentDomainService $paymentService
    ) {}

    public function index(Request $request): JsonResponse
    {
        $query = Payment::where('outlet_id', $request->user()->outlet_id)
            ->with('order:id,order_number,customer_name_snapshot,total_amount,remaining_amount,payment_status')
            ->orderByDesc('payment_date');

        if ($request->filled('payment_method')) {
            $query->where('payment_method', $request->query('payment_method'));
        }

        return response()->json([
            'success' => true,
            'data' => $query->get(),
        ]);
    }

    public function unpaid(Request $request): JsonResponse
    {
        $orders = Order::where('outlet_id', $request->user()->outlet_id)
            ->whereIn('payment_status', ['unpaid', 'partial'])
            ->orderByDesc('remaining_amount')
            ->get();

        return response()->json([
            'success' => true,
            'data' => OrderResource::collection($orders),
        ]);
    }

    public function store(StorePaymentRequest $request): JsonResponse
    {
        $validated = $request->validated();
        $order = Order::where('outlet_id', $request->user()->outlet_id)
            ->findOrFail($validated['order_id']);

        try {
            $result = $this->paymentService->recordPayment($order, $request->user(), $validated);

            return response()->json([
                'success' => true,
                'message' => 'Pembayaran berhasil dicatat.',
                'data' => [
                    'payment' => $result['payment'],
                    'order' => new OrderResource($result['order']),
                    'change_amount' => $result['change_amount'],
                ],
            ], 201);
        } catch (InvalidArgumentException $e) {
            return response()->json([
                'success' => false,
                'message' => $e->getMessage(),
            ], 422);
        }
    }
}
