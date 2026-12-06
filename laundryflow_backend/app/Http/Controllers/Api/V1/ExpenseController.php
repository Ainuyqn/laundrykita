<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Requests\Api\ExpenseRequest;
use App\Models\Expense;
use Carbon\Carbon;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class ExpenseController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $query = Expense::where('outlet_id', $request->user()->outlet_id)
            ->orderByDesc('expense_date');

        if ($request->filled('category')) {
            $query->where('category', $request->query('category'));
        }

        return response()->json([
            'success' => true,
            'data' => $query->get(),
        ]);
    }

    public function store(ExpenseRequest $request): JsonResponse
    {
        $validated = $request->validated();
        $user = $request->user();

        $expense = Expense::create([
            'id' => $validated['id'] ?? null,
            'outlet_id' => $user->outlet_id,
            'title' => $validated['title'],
            'category' => $validated['category'],
            'amount' => $validated['amount'],
            'expense_date' => isset($validated['expense_date'])
                ? Carbon::parse($validated['expense_date'])
                : now(),
            'recorded_by' => $user->id,
            'recorded_by_name' => $user->name,
            'notes' => $validated['notes'] ?? null,
            'sync_status' => 'synced',
            'sync_version' => 1,
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Pengeluaran berhasil dicatat.',
            'data' => $expense,
        ], 201);
    }

    public function update(ExpenseRequest $request, string $id): JsonResponse
    {
        $expense = Expense::where('outlet_id', $request->user()->outlet_id)->findOrFail($id);
        $validated = $request->validated();

        $expense->update([
            'title' => $validated['title'],
            'category' => $validated['category'],
            'amount' => $validated['amount'],
            'expense_date' => isset($validated['expense_date'])
                ? Carbon::parse($validated['expense_date'])
                : $expense->expense_date,
            'notes' => $validated['notes'] ?? null,
            'sync_version' => $expense->sync_version + 1,
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Pengeluaran berhasil diperbarui.',
            'data' => $expense,
        ]);
    }

    public function destroy(Request $request, string $id): JsonResponse
    {
        $expense = Expense::where('outlet_id', $request->user()->outlet_id)->findOrFail($id);
        $expense->delete();

        return response()->json([
            'success' => true,
            'message' => 'Pengeluaran berhasil dihapus.',
        ]);
    }
}
