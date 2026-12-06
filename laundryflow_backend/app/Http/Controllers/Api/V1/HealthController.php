<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;

class HealthController extends Controller
{
    public function __invoke(): JsonResponse
    {
        return response()->json([
            'success' => true,
            'service' => 'LaundryKita REST API',
            'version' => '1.0.0',
            'server_time' => now()->utc()->toIso8601String(),
        ]);
    }
}
