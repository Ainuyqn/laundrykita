<?php

namespace Database\Seeders;

use App\Models\Outlet;
use App\Models\Service;
use App\Models\Setting;
use App\Models\User;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\Hash;

class DatabaseSeeder extends Seeder
{
    public const DEFAULT_OUTLET_ID = '00000000-0000-4000-8000-000000000001';

    public const DEFAULT_OWNER_ID = '00000000-0000-4000-8000-000000000002';

    public function run(): void
    {
        // 1. Outlet Utama (selaras dengan defaultOutletId di aplikasi mobile)
        $outlet = Outlet::firstOrCreate(
            ['id' => self::DEFAULT_OUTLET_ID],
            [
                'code' => 'OUT-01',
                'name' => 'LaundryKita Utama',
                'address' => 'Jl. Contoh Usaha No. 1',
                'phone' => '081200000000',
                'is_active' => true,
            ]
        );

        // 2. Empat Akun Role Standar (Password ter-hash bcrypt aman)
        User::firstOrCreate(
            ['email' => 'owner@laundrykita.id'],
            [
                'id' => self::DEFAULT_OWNER_ID,
                'outlet_id' => $outlet->id,
                'name' => 'Pemilik Usaha (Owner)',
                'phone' => '081200000001',
                'password' => Hash::make('OwnerPass123!'),
                'role' => User::ROLE_OWNER,
                'is_active' => true,
            ]
        );

        User::firstOrCreate(
            ['email' => 'admin@laundrykita.id'],
            [
                'outlet_id' => $outlet->id,
                'name' => 'Admin Operasional',
                'phone' => '081200000002',
                'password' => Hash::make('AdminPass123!'),
                'role' => User::ROLE_ADMIN,
                'is_active' => true,
            ]
        );

        User::firstOrCreate(
            ['email' => 'kasir@laundrykita.id'],
            [
                'outlet_id' => $outlet->id,
                'name' => 'Kasir Outlet',
                'phone' => '081200000003',
                'password' => Hash::make('KasirPass123!'),
                'role' => User::ROLE_KASIR,
                'is_active' => true,
            ]
        );

        User::firstOrCreate(
            ['email' => 'operator@laundrykita.id'],
            [
                'outlet_id' => $outlet->id,
                'name' => 'Operator Workshop',
                'phone' => '081200000004',
                'password' => Hash::make('OperatorPass123!'),
                'role' => User::ROLE_OPERATOR,
                'is_active' => true,
            ]
        );

        // 3. Katalog 11 Layanan Standar
        $services = [
            ['Cuci Reguler', 'kiloan', 'kg', 7000, 48, 'Cuci bersih, kering, dan lipat rapi reguler.'],
            ['Cuci Express', 'express', 'kg', 12000, 6, 'Layanan prioritas selesai 6 jam.'],
            ['Cuci Kering', 'kiloan', 'kg', 5500, 24, 'Cuci dan pengeringan tanpa setrika.'],
            ['Cuci dan Setrika', 'kiloan', 'kg', 8000, 48, 'Paket lengkap cuci, kering, setrika uap, dan parfum.'],
            ['Setrika Saja', 'kiloan', 'kg', 5000, 24, 'Jasa setrika uap rapi dan lipat plastik.'],
            ['Laundry Kiloan Hemat', 'kiloan', 'kg', 6000, 72, 'Paket kiloan ekonomis 3 hari.'],
            ['Laundry Satuan (Kemeja/Jas)', 'satuan', 'pcs', 15000, 48, 'Pencucian khusus pakaian satuan gantung hanger.'],
            ['Selimut', 'satuan', 'pcs', 20000, 48, 'Cuci higienis selimut tebal per potong.'],
            ['Bed Cover', 'satuan', 'pcs', 30000, 48, 'Cuci mendalam bed cover lengkap kemasan plastik.'],
            ['Karpet', 'khusus', 'pcs', 45000, 72, 'Pencucian karpet rumah tangga per lembar.'],
            ['Sepatu', 'khusus', 'pcs', 25000, 48, 'Deep cleaning sepatu per pasang.'],
        ];

        foreach ($services as [$name, $cat, $unit, $price, $hours, $desc]) {
            Service::firstOrCreate(
                ['outlet_id' => $outlet->id, 'name' => $name],
                [
                    'category' => $cat,
                    'unit_type' => $unit,
                    'price' => $price,
                    'estimated_hours' => $hours,
                    'description' => $desc,
                    'is_active' => true,
                ]
            );
        }

        // 4. Pengaturan Awal
        $settings = [
            'business_name' => 'LaundryKita Utama',
            'business_address' => 'Jl. Contoh Usaha No. 1',
            'business_phone' => '081200000000',
            'receipt_footer' => 'Terima kasih telah mempercayakan pakaian Anda kepada kami.',
            'strict_status_transition' => 'false',
        ];

        foreach ($settings as $key => $val) {
            Setting::firstOrCreate(
                ['outlet_id' => $outlet->id, 'setting_key' => $key],
                ['setting_value' => $val]
            );
        }
    }
}
