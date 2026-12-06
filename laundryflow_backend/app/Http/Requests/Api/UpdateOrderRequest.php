<?php

namespace App\Http\Requests\Api;

use Illuminate\Foundation\Http\FormRequest;

class UpdateOrderRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        return [
            'additional_fee' => ['sometimes', 'integer', 'min:0'],
            'additional_fee_note' => ['nullable', 'string', 'max:255'],
            'discount_amount' => ['sometimes', 'integer', 'min:0'],
            'estimated_completion_at' => ['sometimes', 'date'],
            'notes' => ['nullable', 'string', 'max:1000'],
        ];
    }
}
