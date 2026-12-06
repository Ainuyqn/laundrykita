<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Requests\Api\SyncPushRequest;
use App\Services\SyncDomainService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class SyncController extends Controller
{
    public function __construct(
        private readonly SyncDomainService $syncService
    ) {}

    public function push(SyncPushRequest $request): JsonResponse
    {
        $validated = $request->validated();
        $result = $this->syncService->processPushBatch(
            $request->user(),
            $validated['device_id'],
            $validated['operations']
        );

        return response()->json([
            'success' => true,
            'message' => 'Batch sinkronisasi berhasil diproses.',
            'data' => $result,
        ]);
    }

    public function pull(Request $request): JsonResponse
    {
        $since = $request->query('since');
        $data = $this->syncService->pullChanges($request->user(), $since);

        return response()->json([
            'success' => true,
            'data' => $data,
        ]);
    }
}
