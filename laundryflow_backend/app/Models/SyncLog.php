<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Model;

class SyncLog extends Model
{
    use HasUuids;

    public $incrementing = false;

    protected $keyType = 'string';

    protected $fillable = [
        'id',
        'outlet_id',
        'device_id',
        'entity_type',
        'entity_id',
        'action',
        'idempotency_key',
        'status',
        'retry_count',
        'error_message',
        'payload_snapshot',
        'synced_at',
    ];

    protected function casts(): array
    {
        return [
            'retry_count' => 'integer',
            'synced_at' => 'datetime',
        ];
    }
}
