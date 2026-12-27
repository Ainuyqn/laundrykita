import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_constants.dart';
import '../../models/models.dart';
import '../database_tables.dart';

/// Seeder data master awal saat database SQLite pertama kali dibuat di perangkat.
/// Catatan Penting: Tidak menyuntikkan data transaksi/keuangan dummy!
/// Hanya menyiapkan Outlet Utama, akun Owner lokal ter-hash untuk bootstrap offline,
/// katalog 11 layanan standar yang dapat diedit admin, serta pengaturan awal aplikasi.
class InitialLocalSeeder {
  InitialLocalSeeder._();

  static const String defaultOutletId = '00000000-0000-4000-8000-000000000001';
  static const String defaultOwnerUserId =
      '00000000-0000-4000-8000-000000000002';

  /// Penanda kriptografis bahwa akun tunggal Owner belum diaktifkan.
  /// Tidak menyimpan password default apa pun di source code!
  /// Login selalu ditolak hingga Owner menyetel password kuat melalui Aktivasi Satu-Kali.
  static const String uninitializedPasswordMarker = 'UNINITIALIZED_OWNER_VAULT';

  static Future<void> seed(DatabaseExecutor db) async {
    const uuid = Uuid();
    final now = DateTime.now().toUtc();

    // 1. Outlet Utama Default
    final outlet = OutletModel(
      id: defaultOutletId,
      code: AppConstants.defaultOutletCode,
      name: 'LaundryKita Utama',
      address: 'Jl. Contoh Usaha No. 1',
      phone: '081200000000',
      isActive: true,
      createdAt: now,
      updatedAt: now,
      syncStatus: SyncStatus.pending,
    );
    await db.insert(
      DatabaseTables.outlets,
      outlet.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    // 2. Slot Tunggal Akun Pemilik Utama (Owner Only — Belum Memiliki Password Default)
    final owner = UserModel(
      id: defaultOwnerUserId,
      outletId: defaultOutletId,
      name: 'Pemilik Utama (Owner)',
      email: 'owner@laundrykita.local',
      phone: '081200000000',
      passwordHash: uninitializedPasswordMarker,
      role: UserRole.owner,
      isActive: true,
      createdAt: now,
      updatedAt: now,
      syncStatus: SyncStatus.pending,
    );
    await db.insert(
      DatabaseTables.users,
      owner.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    // 3. Katalog 11 Layanan Laundry Standar (Sesuai Bagian 9 Master Prompt)
    final defaultServices = <ServiceModel>[
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Cuci Reguler',
        category: ServiceCategory.kiloan,
        unitType: ServiceUnitType.kg,
        price: 7000,
        estimatedHours: 48,
        description: 'Cuci bersih, kering, dan lipat rapi reguler (2 hari).',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Cuci Express',
        category: ServiceCategory.express,
        unitType: ServiceUnitType.kg,
        price: 12000,
        estimatedHours: 6,
        description: 'Layanan prioritas selesai di hari yang sama (6 jam).',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Cuci Kering',
        category: ServiceCategory.kiloan,
        unitType: ServiceUnitType.kg,
        price: 5500,
        estimatedHours: 24,
        description: 'Cuci dan pengeringan mesin tanpa setrika.',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Cuci dan Setrika',
        category: ServiceCategory.kiloan,
        unitType: ServiceUnitType.kg,
        price: 8000,
        estimatedHours: 48,
        description: 'Paket lengkap cuci, kering, setrika uap, dan parfum.',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Setrika Saja',
        category: ServiceCategory.kiloan,
        unitType: ServiceUnitType.kg,
        price: 5000,
        estimatedHours: 24,
        description: 'Jasa setrika uap rapi dan lipat plastik.',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Laundry Kiloan Hemat',
        category: ServiceCategory.kiloan,
        unitType: ServiceUnitType.kg,
        price: 6000,
        estimatedHours: 72,
        description: 'Paket kiloan ekonomis estimasi 3 hari.',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Laundry Satuan (Kemeja/Jas)',
        category: ServiceCategory.satuan,
        unitType: ServiceUnitType.pcs,
        price: 15000,
        estimatedHours: 48,
        description: 'Pencucian khusus pakaian satuan gantung hanger.',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Selimut',
        category: ServiceCategory.satuan,
        unitType: ServiceUnitType.pcs,
        price: 20000,
        estimatedHours: 48,
        description: 'Cuci higienis selimut tebal per potong.',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Bed Cover',
        category: ServiceCategory.satuan,
        unitType: ServiceUnitType.pcs,
        price: 30000,
        estimatedHours: 48,
        description: 'Cuci mendalam bed cover lengkap kemasan vakum/plastik.',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Karpet',
        category: ServiceCategory.khusus,
        unitType: ServiceUnitType.pcs,
        price: 45000,
        estimatedHours: 72,
        description: 'Pencucian karpet rumah tangga per lembar.',
        createdAt: now,
        updatedAt: now,
      ),
      ServiceModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        name: 'Sepatu',
        category: ServiceCategory.khusus,
        unitType: ServiceUnitType.pcs,
        price: 25000,
        estimatedHours: 48,
        description: 'Deep cleaning sepatu per pasang.',
        createdAt: now,
        updatedAt: now,
      ),
    ];

    for (final service in defaultServices) {
      await db.insert(
        DatabaseTables.services,
        service.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    // 4. Pengaturan Operasional Awal
    final initialSettings = <String, String>{
      'business_name': 'LaundryKita Utama',
      'business_address': 'Jl. Contoh Usaha No. 1',
      'business_phone': '081200000000',
      'receipt_footer':
          'Terima kasih telah mempercayakan pakaian Anda kepada kami. Barang yang tidak diambil >30 hari di luar tanggung jawab kami.',
      'device_code': AppConstants.defaultDeviceCode,
      'multi_device_order_code': 'false',
      'strict_status_transition': 'false',
      'api_base_url': '',
      'last_synced_at': '',
      'last_backup_at': '',
      'owner_setup_completed': 'false',
      'login_failed_attempts': '0',
      'login_lockout_until': '',
      'session_timeout_minutes': '60',
    };

    for (final entry in initialSettings.entries) {
      final setting = SettingModel(
        id: uuid.v4(),
        outletId: defaultOutletId,
        settingKey: entry.key,
        settingValue: entry.value,
        createdAt: now,
        updatedAt: now,
      );
      await db.insert(
        DatabaseTables.settings,
        setting.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    // 5. Katalog Awal Bahan Operasional Laundry (Sprint 2 — PB-06: tanpa transaksi keuangan dummy)
    await seedDefaultInventoryItems(db, outletId: defaultOutletId, now: now);
  }

  static Future<void> seedDefaultInventoryItems(
    DatabaseExecutor db, {
    String outletId = defaultOutletId,
    DateTime? now,
  }) async {
    const uuid = Uuid();
    final ts = (now ?? DateTime.now()).toUtc();
    final existingCountRows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM ${DatabaseTables.inventoryItems}',
    );
    final existingCount =
        (existingCountRows.first['cnt'] as num?)?.toInt() ?? 0;
    if (existingCount > 0) return;

    final starterItems = <InventoryItemModel>[
      InventoryItemModel(
        id: uuid.v4(),
        outletId: outletId,
        name: 'Deterjen Cair Matic',
        category: InventoryCategory.deterjen,
        unit: InventoryUnit.liter,
        currentStock: 0,
        minStock: 5,
        unitCost: 18000,
        notes: 'Deterjen utama mesin cuci front-loading',
        createdAt: ts,
        updatedAt: ts,
      ),
      InventoryItemModel(
        id: uuid.v4(),
        outletId: outletId,
        name: 'Pewangi Laundry Sakura',
        category: InventoryCategory.pewangi,
        unit: InventoryUnit.liter,
        currentStock: 0,
        minStock: 3,
        unitCost: 28000,
        notes: 'Parfum finishing sebelum packing pakaian',
        createdAt: ts,
        updatedAt: ts,
      ),
      InventoryItemModel(
        id: uuid.v4(),
        outletId: outletId,
        name: 'Pelembut Pakaian (Softener)',
        category: InventoryCategory.pelembut,
        unit: InventoryUnit.liter,
        currentStock: 0,
        minStock: 3,
        unitCost: 20000,
        notes: 'Pelembut bilasan akhir cucian',
        createdAt: ts,
        updatedAt: ts,
      ),
      InventoryItemModel(
        id: uuid.v4(),
        outletId: outletId,
        name: 'Plastik Packing Laundry',
        category: InventoryCategory.kemasan,
        unit: InventoryUnit.pack,
        currentStock: 0,
        minStock: 2,
        unitCost: 25000,
        notes: 'Plastik kemasan pakaian bersih',
        createdAt: ts,
        updatedAt: ts,
      ),
    ];

    for (final item in starterItems) {
      await db.insert(
        DatabaseTables.inventoryItems,
        item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }
}
