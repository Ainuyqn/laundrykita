<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Model;

class Setting extends Model
{
    use HasUuids;

    public $incrementing = false;

    protected $keyType = 'string';

    protected $fillable = [
        'id',
        'outlet_id',
        'setting_key',
        'setting_value',
        'sync_status',
        'sync_version',
    ];

    protected function casts(): array
    {
        return [
            'sync_version' => 'integer',
        ];
    }
}
