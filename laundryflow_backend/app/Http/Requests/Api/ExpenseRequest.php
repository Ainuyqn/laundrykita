<?php

namespace App\Http\Requests\Api;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class ExpenseRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        return [
            'id' => ['nullable', 'uuid'],
            'title' => ['required', 'string', 'min:2', 'max:150'],
            'category' => [
                'required',
                'string',
                Rule::in([
                    'detergen', 'pewangi', 'plastik', 'listrik', 'air',
                    'gaji', 'sewa', 'perawatan_mesin', 'transportasi', 'lainnya',
                ]),
            ],
            'amount' => ['required', 'integer', 'min:1'],
            'expense_date' => ['nullable', 'date'],
            'notes' => ['nullable', 'string', 'max:500'],
        ];
    }
}
