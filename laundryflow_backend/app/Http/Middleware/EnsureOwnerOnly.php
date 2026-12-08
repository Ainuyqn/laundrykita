<?php

namespace App\Http\Middleware;

use App\Models\User;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

class EnsureOwnerOnly
{
    public function handle(Request $request, Closure $next): Response
    {
        $user = $request->user();

        if (! $user || ! $user->is_active) {
            return response()->json([
                'success' => false,
                'message' => 'Autentikasi Owner diperlukan atau sesi sudah tidak aktif.',
            ], 401);
        }

        if ($user->role !== User::ROLE_OWNER) {
            return response()->json([
                'success' => false,
                'message' => 'Akses ditolak. Sistem ini dikunci khusus untuk Pemilik Utama (Owner Only).',
            ], 403);
        }

        return $next($request);
    }
}
