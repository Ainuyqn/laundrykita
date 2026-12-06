<?php

namespace App\Http\Requests\Api;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class ServiceRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        return [
            'id' => ['nullable', 'uuid'],
            'name' => ['required', 'string', 'min:2', 'max:150'],
            'category' => ['required', 'string', Rule::in(['kiloan', 'satuan', 'express', 'khusus'])],
            'unit_type' => ['required', 'string', Rule::in(['kg', 'pcs'])],
            'price' => ['required', 'integer', 'min:1'],
            'estimated_hours' => ['required', 'integer', 'min:1', 'max:720'],
            'description' => ['nullable', 'string', 'max:500'],
            'is_active' => ['sometimes', 'boolean'],
        ];
    }
}
