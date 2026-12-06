<?php

namespace App\Http\Requests\Api;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class StoreOrderRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        return [
            'id' => ['nullable', 'uuid'],
            'order_number' => ['nullable', 'string', 'max:48'],
            'customer_id' => ['required', 'uuid'],
            'items' => ['required', 'array', 'min:1'],
            'items.*.service_id' => ['required', 'uuid'],
            'items.*.weight_kg' => ['nullable', 'numeric', 'min:0'],
            'items.*.quantity' => ['nullable', 'integer', 'min:0'],
            'items.*.notes' => ['nullable', 'string', 'max:255'],
            'additional_fee' => ['nullable', 'integer', 'min:0'],
            'additional_fee_note' => ['nullable', 'string', 'max:255'],
            'discount_amount' => ['nullable', 'integer', 'min:0'],
            'initial_payment_amount' => ['nullable', 'integer', 'min:0'],
            'payment_method' => ['nullable', 'string', Rule::in(['cash', 'transfer', 'qris'])],
            'payment_notes' => ['nullable', 'string', 'max:255'],
            'transaction_date' => ['nullable', 'date'],
            'estimated_completion_at' => ['nullable', 'date'],
            'notes' => ['nullable', 'string', 'max:1000'],
            'device_id' => ['nullable', 'string', 'max:64'],
        ];
    }
}
