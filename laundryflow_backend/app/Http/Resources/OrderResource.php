<?php

namespace App\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

class OrderResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'outlet_id' => $this->outlet_id,
            'order_number' => $this->order_number,
            'customer_id' => $this->customer_id,
            'customer_name_snapshot' => $this->customer_name_snapshot,
            'customer_phone_snapshot' => $this->customer_phone_snapshot,
            'created_by' => $this->created_by,
            'created_by_name' => $this->created_by_name,
            'transaction_date' => $this->transaction_date?->toIso8601String(),
            'estimated_completion_at' => $this->estimated_completion_at?->toIso8601String(),
            'picked_up_at' => $this->picked_up_at?->toIso8601String(),
            'laundry_status' => $this->laundry_status,
            'subtotal_amount' => $this->subtotal_amount,
            'additional_fee' => $this->additional_fee,
            'additional_fee_note' => $this->additional_fee_note,
            'discount_amount' => $this->discount_amount,
            'total_amount' => $this->total_amount,
            'paid_amount' => $this->paid_amount,
            'remaining_amount' => $this->remaining_amount,
            'payment_status' => $this->payment_status,
            'notes' => $this->notes,
            'sync_status' => $this->sync_status,
            'sync_version' => $this->sync_version,
            'items' => $this->whenLoaded('items'),
            'status_histories' => $this->whenLoaded('statusHistories'),
            'payments' => $this->whenLoaded('payments'),
            'created_at' => $this->created_at?->toIso8601String(),
            'updated_at' => $this->updated_at?->toIso8601String(),
        ];
    }
}
