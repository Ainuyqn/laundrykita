<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Services\ReportDomainService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class ReportController extends Controller
{
    public function __construct(
        private readonly ReportDomainService $reportService
    ) {}

    public function summary(Request $request): JsonResponse
    {
        $period = (string) $request->query('period', 'monthly');
        $start = $request->query('start_date');
        $end = $request->query('end_date');

        $summary = $this->reportService->generateSummary(
            $request->user()->outlet_id,
            $period,
            $start,
            $end
        );

        return response()->json([
            'success' => true,
            'data' => $summary,
        ]);
    }
}
