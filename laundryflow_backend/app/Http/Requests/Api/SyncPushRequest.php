<?php

namespace App\Http\Requests\Api;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class SyncPushRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        return [
            'device_id' => ['required', 'string', 'max:64'],
            'operations' => ['required', 'array', 'max:100'],
            'operations.*.idempotency_key' => ['required', 'string', 'max:64'],
            'operations.*.entity_type' => [
                'required',
                'string',
                Rule::in([
                    'outlets', 'customers', 'services', 'orders',
                    'order_items', 'order_status_histories', 'payments',
                    'expenses', 'settings',
                ]),
            ],
            'operations.*.entity_id' => ['required', 'uuid'],
            'operations.*.action' => ['required', 'string', Rule::in(['upsert', 'delete'])],
            'operations.*.payload' => ['required', 'array'],
        ];
    }
}
