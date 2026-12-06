<?php

namespace App\Http\Requests\Api;

use App\Services\OrderDomainService;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class UpdateOrderStatusRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        return [
            'new_status' => ['required', 'string', Rule::in(array_keys(OrderDomainService::STATUS_STEPS))],
            'notes' => ['nullable', 'string', 'max:500'],
        ];
    }
}
