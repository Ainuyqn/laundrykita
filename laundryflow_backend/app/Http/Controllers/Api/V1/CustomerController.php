<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Requests\Api\CustomerRequest;
use App\Models\Customer;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class CustomerController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $outletId = $request->user()->outlet_id;
        $search = trim((string) $request->query('search', ''));

        $query = Customer::where('outlet_id', $outletId)
            ->withCount('orders')
            ->withSum('orders as total_transactions_amount', 'total_amount')
            ->orderBy('name');

        if ($search !== '') {
            $query->where(function ($q) use ($search) {
                $q->where('name', 'like', "%{$search}%")
                    ->orWhere('phone', 'like', "%{$search}%")
                    ->orWhere('address', 'like', "%{$search}%");
            });
        }

        return response()->json([
            'success' => true,
            'data' => $query->get(),
        ]);
    }

    public function store(CustomerRequest $request): JsonResponse
    {
        $outletId = $request->user()->outlet_id;
        $validated = $request->validated();

        $duplicate = Customer::where('outlet_id', $outletId)
            ->where('phone', $validated['phone'])
            ->exists();

        if ($duplicate) {
            return response()->json([
                'success' => false,
                'message' => 'Nomor HP pelanggan sudah terdaftar di outlet ini.',
            ], 422);
        }

        $customer = Customer::create([
            'id' => $validated['id'] ?? null,
            'outlet_id' => $outletId,
            'name' => $validated['name'],
            'phone' => $validated['phone'],
            'address' => $validated['address'] ?? null,
            'notes' => $validated['notes'] ?? null,
            'sync_status' => 'synced',
            'sync_version' => 1,
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Pelanggan berhasil ditambahkan.',
            'data' => $customer,
        ], 201);
    }

    public function show(Request $request, string $id): JsonResponse
    {
        $customer = Customer::where('outlet_id', $request->user()->outlet_id)
            ->with(['orders' => fn ($q) => $q->orderByDesc('transaction_date')])
            ->findOrFail($id);

        return response()->json([
            'success' => true,
            'data' => $customer,
        ]);
    }

    public function update(CustomerRequest $request, string $id): JsonResponse
    {
        $outletId = $request->user()->outlet_id;
        $customer = Customer::where('outlet_id', $outletId)->findOrFail($id);
        $validated = $request->validated();

        $duplicate = Customer::where('outlet_id', $outletId)
            ->where('phone', $validated['phone'])
            ->where('id', '!=', $customer->id)
            ->exists();

        if ($duplicate) {
            return response()->json([
                'success' => false,
                'message' => 'Nomor HP sudah digunakan oleh pelanggan lain.',
            ], 422);
        }

        $customer->update([
            'name' => $validated['name'],
            'phone' => $validated['phone'],
            'address' => $validated['address'] ?? null,
            'notes' => $validated['notes'] ?? null,
            'sync_version' => $customer->sync_version + 1,
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Pelanggan berhasil diperbarui.',
            'data' => $customer,
        ]);
    }

    public function destroy(Request $request, string $id): JsonResponse
    {
        $customer = Customer::where('outlet_id', $request->user()->outlet_id)->findOrFail($id);

        if ($customer->orders()->exists()) {
            return response()->json([
                'success' => false,
                'message' => 'Pelanggan yang sudah memiliki riwayat pesanan tidak dapat dihapus.',
            ], 422);
        }

        $customer->delete();

        return response()->json([
            'success' => true,
            'message' => 'Pelanggan berhasil dihapus.',
        ]);
    }
}
