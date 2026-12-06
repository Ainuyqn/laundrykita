<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Requests\Api\ServiceRequest;
use App\Models\OrderItem;
use App\Models\Service;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class ServiceController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $query = Service::where('outlet_id', $request->user()->outlet_id)
            ->orderByDesc('is_active')
            ->orderBy('category')
            ->orderBy('name');

        if ($request->boolean('only_active')) {
            $query->where('is_active', true);
        }
        if ($request->filled('category')) {
            $query->where('category', $request->query('category'));
        }

        return response()->json([
            'success' => true,
            'data' => $query->get(),
        ]);
    }

    public function store(ServiceRequest $request): JsonResponse
    {
        $validated = $request->validated();
        $service = Service::create([
            'id' => $validated['id'] ?? null,
            'outlet_id' => $request->user()->outlet_id,
            'name' => $validated['name'],
            'category' => $validated['category'],
            'unit_type' => $validated['unit_type'],
            'price' => $validated['price'],
            'estimated_hours' => $validated['estimated_hours'],
            'description' => $validated['description'] ?? null,
            'is_active' => $validated['is_active'] ?? true,
            'sync_status' => 'synced',
            'sync_version' => 1,
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Layanan berhasil ditambahkan.',
            'data' => $service,
        ], 201);
    }

    public function update(ServiceRequest $request, string $id): JsonResponse
    {
        $service = Service::where('outlet_id', $request->user()->outlet_id)->findOrFail($id);
        $validated = $request->validated();

        $service->update([
            'name' => $validated['name'],
            'category' => $validated['category'],
            'unit_type' => $validated['unit_type'],
            'price' => $validated['price'],
            'estimated_hours' => $validated['estimated_hours'],
            'description' => $validated['description'] ?? null,
            'is_active' => $validated['is_active'] ?? $service->is_active,
            'sync_version' => $service->sync_version + 1,
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Layanan berhasil diperbarui.',
            'data' => $service,
        ]);
    }

    public function destroy(Request $request, string $id): JsonResponse
    {
        $service = Service::where('outlet_id', $request->user()->outlet_id)->findOrFail($id);

        if (OrderItem::where('service_id', $service->id)->exists()) {
            return response()->json([
                'success' => false,
                'message' => 'Layanan sudah pernah digunakan pada transaksi. Nonaktifkan layanan jika tidak ingin ditampilkan.',
            ], 422);
        }

        $service->delete();

        return response()->json([
            'success' => true,
            'message' => 'Layanan berhasil dihapus.',
        ]);
    }
}
