<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\SoftDeletes;

class Service extends Model
{
    use HasUuids, SoftDeletes;

    public $incrementing = false;

    protected $keyType = 'string';

    protected $fillable = [
        'id',
        'outlet_id',
        'name',
        'category',
        'unit_type',
        'price',
        'estimated_hours',
        'description',
        'is_active',
        'sync_status',
        'sync_version',
        'device_id',
    ];

    protected function casts(): array
    {
        return [
            'price' => 'integer',
            'estimated_hours' => 'integer',
            'is_active' => 'boolean',
            'sync_version' => 'integer',
        ];
    }

    public function outlet(): BelongsTo
    {
        return $this->belongsTo(Outlet::class);
    }
}
