<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

class Order extends Model
{
    use HasUuids, SoftDeletes;

    public $incrementing = false;

    protected $keyType = 'string';

    protected $fillable = [
        'id',
        'outlet_id',
        'order_number',
        'customer_id',
        'customer_name_snapshot',
        'customer_phone_snapshot',
        'created_by',
        'created_by_name',
        'transaction_date',
        'estimated_completion_at',
        'picked_up_at',
        'laundry_status',
        'subtotal_amount',
        'additional_fee',
        'additional_fee_note',
        'discount_amount',
        'total_amount',
        'paid_amount',
        'remaining_amount',
        'payment_status',
        'notes',
        'sync_status',
        'sync_version',
        'device_id',
    ];

    protected function casts(): array
    {
        return [
            'transaction_date' => 'datetime',
            'estimated_completion_at' => 'datetime',
            'picked_up_at' => 'datetime',
            'subtotal_amount' => 'integer',
            'additional_fee' => 'integer',
            'discount_amount' => 'integer',
            'total_amount' => 'integer',
            'paid_amount' => 'integer',
            'remaining_amount' => 'integer',
            'sync_version' => 'integer',
        ];
    }

    public function outlet(): BelongsTo
    {
        return $this->belongsTo(Outlet::class);
    }

    public function customer(): BelongsTo
    {
        return $this->belongsTo(Customer::class);
    }

    public function items(): HasMany
    {
        return $this->hasMany(OrderItem::class);
    }

    public function statusHistories(): HasMany
    {
        return $this->hasMany(OrderStatusHistory::class)->orderByDesc('changed_at');
    }

    public function payments(): HasMany
    {
        return $this->hasMany(Payment::class)->orderBy('payment_date');
    }
}
