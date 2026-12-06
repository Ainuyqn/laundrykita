<?php

namespace Database\Factories;

use App\Models\Outlet;
use App\Models\User;
use Illuminate\Database\Eloquent\Factories\Factory;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;

/**
 * @extends Factory<User>
 */
class UserFactory extends Factory
{
    protected static ?string $password;

    public function definition(): array
    {
        $outlet = Outlet::first() ?? Outlet::create([
            'code' => 'OUT-'.strtoupper(Str::random(4)),
            'name' => 'LaundryKita Test Outlet',
            'is_active' => true,
        ]);

        return [
            'outlet_id' => $outlet->id,
            'name' => fake()->name(),
            'email' => fake()->unique()->safeEmail(),
            'email_verified_at' => now(),
            'password' => static::$password ??= Hash::make('password'),
            'role' => User::ROLE_OWNER,
            'is_active' => true,
            'remember_token' => Str::random(10),
        ];
    }
}
