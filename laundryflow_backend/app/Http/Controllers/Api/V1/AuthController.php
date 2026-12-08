<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Requests\Api\LoginRequest;
use App\Models\Outlet;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Validation\Rules\Password;

class AuthController extends Controller
{
    private const MAX_LOGIN_ATTEMPTS = 5;

    private const LOCKOUT_DECAY_SECONDS = 300;

    /**
     * Memeriksa apakah akun tunggal Pemilik Utama (Owner) sudah diinisialisasi.
     * Tidak mengekspos data sensitif apa pun.
     */
    public function ownerStatus(): JsonResponse
    {
        $ownerInitialized = User::where('role', User::ROLE_OWNER)
            ->whereNull('deleted_at')
            ->exists();

        return response()->json([
            'success' => true,
            'data' => [
                'owner_only_mode' => true,
                'owner_initialized' => $ownerInitialized,
                'public_registration_enabled' => false,
            ],
        ]);
    }

    /**
     * Inisialisasi Satu-Kali Akun Pemilik Utama (Owner).
     * Otomatis terkunci permanen setelah 1 akun Owner terdaftar.
     */
    public function setupOwner(Request $request): JsonResponse
    {
        if (User::withTrashed()->exists()) {
            return response()->json([
                'success' => false,
                'message' => 'Setup ditolak. Akun Pemilik Utama (Owner) sudah terdaftar dan sistem dikunci permanen tanpa pendaftaran akun baru.',
            ], 403);
        }

        $validated = $request->validate([
            'name' => ['required', 'string', 'min:2', 'max:150'],
            'email' => ['required', 'email', 'max:150'],
            'phone' => ['nullable', 'string', 'max:32'],
            'password' => ['required', 'string', Password::min(8)->mixedCase()->numbers()],
            'business_name' => ['nullable', 'string', 'min:2', 'max:150'],
            'device_name' => ['nullable', 'string', 'max:100'],
        ]);

        [$owner, $outlet, $token] = DB::transaction(function () use ($validated) {
            if (User::withTrashed()->lockForUpdate()->exists()) {
                abort(403, 'Akun Owner sudah terdaftar.');
            }

            $outlet = Outlet::firstOrCreate(
                ['id' => DatabaseSeeder::DEFAULT_OUTLET_ID],
                [
                    'code' => 'OUT-01',
                    'name' => $validated['business_name'] ?? 'LaundryKita Utama',
                    'address' => 'Jl. Contoh Usaha No. 1',
                    'phone' => $validated['phone'] ?? '081200000000',
                    'is_active' => true,
                ]
            );

            if (! empty($validated['business_name'])) {
                $outlet->update(['name' => $validated['business_name']]);
            }

            $owner = User::create([
                'id' => DatabaseSeeder::DEFAULT_OWNER_ID,
                'outlet_id' => $outlet->id,
                'name' => trim($validated['name']),
                'email' => strtolower(trim($validated['email'])),
                'phone' => $validated['phone'] ?? null,
                'password' => Hash::make($validated['password']),
                'role' => User::ROLE_OWNER,
                'is_active' => true,
            ]);

            $deviceName = $validated['device_name'] ?? 'LaundryKita-Owner';
            $plainToken = $owner->createToken($deviceName, ['owner:*'])->plainTextToken;

            return [$owner, $outlet, $plainToken];
        });

        return response()->json([
            'success' => true,
            'message' => 'Akun Pemilik Utama (Owner) berhasil diaktifkan dan sistem telah dikunci.',
            'data' => [
                'token' => $token,
                'user' => $owner,
                'outlet' => $outlet,
            ],
        ], 201);
    }

    /**
     * Login Khusus Owner dengan Pembatasan Percobaan Login (Rate Limiting Anti Brute-Force).
     */
    public function login(LoginRequest $request): JsonResponse
    {
        $normalizedEmail = strtolower(trim($request->validated('email')));
        $throttleKey = 'owner-login|'.$request->ip().'|'.$normalizedEmail;

        if (RateLimiter::tooManyAttempts($throttleKey, self::MAX_LOGIN_ATTEMPTS)) {
            $seconds = RateLimiter::availableIn($throttleKey);

            return response()->json([
                'success' => false,
                'message' => "Terlalu banyak percobaan login gagal. Coba lagi dalam {$seconds} detik.",
                'retry_after_seconds' => $seconds,
            ], 429);
        }

        $user = User::with('outlet')
            ->whereRaw('LOWER(email) = ?', [$normalizedEmail])
            ->first();

        if (! $user || ! $user->is_active || ! Hash::check($request->validated('password'), $user->password)) {
            RateLimiter::hit($throttleKey, self::LOCKOUT_DECAY_SECONDS);
            $remaining = max(0, self::MAX_LOGIN_ATTEMPTS - RateLimiter::attempts($throttleKey));

            return response()->json([
                'success' => false,
                'message' => 'Email atau password Owner tidak sesuai.',
                'remaining_attempts' => $remaining,
            ], 401);
        }

        if ($user->role !== User::ROLE_OWNER) {
            RateLimiter::hit($throttleKey, self::LOCKOUT_DECAY_SECONDS);

            return response()->json([
                'success' => false,
                'message' => 'Akses ditolak. Hanya Pemilik Utama (Owner) yang diizinkan masuk.',
            ], 403);
        }

        RateLimiter::clear($throttleKey);

        $deviceName = $request->validated('device_name') ?? 'LaundryKita-Owner';
        $token = $user->createToken($deviceName, ['owner:*'])->plainTextToken;

        return response()->json([
            'success' => true,
            'message' => 'Autentikasi Owner berhasil.',
            'data' => [
                'token' => $token,
                'user' => $user,
                'outlet' => $user->outlet,
            ],
        ]);
    }

    public function me(Request $request): JsonResponse
    {
        $user = $request->user()->load('outlet');

        return response()->json([
            'success' => true,
            'data' => [
                'user' => $user,
                'outlet' => $user->outlet,
                'active_tokens_count' => $user->tokens()->count(),
            ],
        ]);
    }

    /**
     * Memperbarui profil Pemilik Utama (Owner).
     */
    public function updateProfile(Request $request): JsonResponse
    {
        $owner = $request->user();
        $validated = $request->validate([
            'name' => ['required', 'string', 'min:2', 'max:150'],
            'email' => ['required', 'email', 'max:150', 'unique:users,email,'.$owner->id],
            'phone' => ['nullable', 'string', 'max:32'],
        ]);

        $owner->update([
            'name' => trim($validated['name']),
            'email' => strtolower(trim($validated['email'])),
            'phone' => $validated['phone'] ?? null,
            'sync_version' => $owner->sync_version + 1,
        ]);

        return response()->json([
            'success' => true,
            'message' => 'Profil Owner berhasil diperbarui.',
            'data' => $owner->fresh('outlet'),
        ]);
    }

    /**
     * Mengganti password Owner secara aman & mencabut seluruh token sesi lama.
     */
    public function updatePassword(Request $request): JsonResponse
    {
        $owner = $request->user();
        $validated = $request->validate([
            'current_password' => ['required', 'string'],
            'new_password' => ['required', 'string', Password::min(8)->mixedCase()->numbers()],
            'device_name' => ['nullable', 'string', 'max:100'],
        ]);

        if (! Hash::check($validated['current_password'], $owner->password)) {
            return response()->json([
                'success' => false,
                'message' => 'Password saat ini tidak sesuai.',
            ], 422);
        }

        $owner->update([
            'password' => Hash::make($validated['new_password']),
            'sync_version' => $owner->sync_version + 1,
        ]);

        // Cabut seluruh sesi/token sebelumnya demi keamanan penuh
        $owner->tokens()->delete();
        $freshToken = $owner->createToken(
            $validated['device_name'] ?? 'LaundryKita-Owner',
            ['owner:*']
        )->plainTextToken;

        return response()->json([
            'success' => true,
            'message' => 'Password Owner diperbarui dan seluruh sesi lama telah dicabut.',
            'data' => [
                'token' => $freshToken,
            ],
        ]);
    }

    /**
     * Logout & invalidasi token/sesi Owner.
     */
    public function logout(Request $request): JsonResponse
    {
        $revokeAll = (bool) $request->boolean('revoke_all', false);
        if ($revokeAll) {
            $request->user()->tokens()->delete();
        } else {
            $request->user()->currentAccessToken()?->delete();
        }

        if ($request->hasSession()) {
            $request->session()->invalidate();
            $request->session()->regenerateToken();
        }

        return response()->json([
            'success' => true,
            'message' => $revokeAll
                ? 'Seluruh sesi perangkat Owner berhasil dicabut.'
                : 'Sesi Owner berhasil diakhiri.',
        ]);
    }
}
