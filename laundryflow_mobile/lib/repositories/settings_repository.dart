import 'package:uuid/uuid.dart';

import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';

/// Repository Offline-First untuk membaca dan memperbarui profil identitas usaha & pengaturan nota.
class SettingsRepository {
  const SettingsRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;
  static const Uuid _uuid = Uuid();

  Future<BusinessReceiptProfile> loadBusinessReceiptProfile({
    String? outletId,
  }) async {
    final db = await _dbHelper.database;

    final outletRows = (outletId != null && outletId.isNotEmpty)
        ? await db.query(
            DatabaseTables.outlets,
            where: 'id = ?',
            whereArgs: [outletId],
            limit: 1,
          )
        : await db.query(
            DatabaseTables.outlets,
            where: 'deleted_at IS NULL AND is_active = 1',
            orderBy: 'created_at ASC',
            limit: 1,
          );

    String targetOutletId = InitialLocalSeeder.defaultOutletId;
    String fallbackName = 'LaundryKita Utama';
    String fallbackAddress = 'Jl. Contoh Usaha No. 1';
    String fallbackPhone = '081200000000';
    String? logoPath;

    if (outletRows.isNotEmpty) {
      final outlet = OutletModel.fromMap(outletRows.first);
      targetOutletId = outlet.id;
      fallbackName = outlet.name;
      fallbackAddress = outlet.address ?? fallbackAddress;
      fallbackPhone = outlet.phone ?? fallbackPhone;
      logoPath = outlet.logoPath;
    }

    final settingRows = await db.query(
      DatabaseTables.settings,
      where: 'outlet_id = ?',
      whereArgs: [targetOutletId],
    );

    final map = <String, String>{};
    for (final row in settingRows) {
      final k = row['setting_key'] as String?;
      final v = row['setting_value'] as String?;
      if (k != null && v != null) {
        map[k] = v;
      }
    }

    final name = (map['business_name'] ?? '').trim();
    final addr = (map['business_address'] ?? '').trim();
    final phone = (map['business_phone'] ?? '').trim();
    final footer = (map['receipt_footer'] ?? '').trim();

    return BusinessReceiptProfile(
      outletId: targetOutletId,
      businessName: name.isNotEmpty ? name : fallbackName,
      businessAddress: addr.isNotEmpty ? addr : fallbackAddress,
      businessPhone: phone.isNotEmpty ? phone : fallbackPhone,
      receiptFooter: footer.isNotEmpty
          ? footer
          : 'Terima kasih telah mempercayakan pakaian Anda kepada kami.',
      logoPath: logoPath,
    );
  }

  /// Memperbarui identitas usaha untuk Nota & Outlet secara atomik di SQLite + `sync_queue`.
  Future<BusinessReceiptProfile> updateBusinessReceiptProfile({
    String? outletId,
    required String businessName,
    required String businessAddress,
    required String businessPhone,
    required String receiptFooter,
    String? logoPath,
  }) async {
    final cleanName = businessName.trim();
    final cleanAddr = businessAddress.trim();
    final cleanPhone = businessPhone.trim();
    final cleanFooter = receiptFooter.trim();

    if (cleanName.length < 2) {
      throw ArgumentError('Nama usaha minimal 2 karakter.');
    }

    final current = await loadBusinessReceiptProfile(outletId: outletId);
    final now = DateTime.now().toUtc();

    await _dbHelper.runInTransaction((txn) async {
      // 1. Perbarui tabel outlets agar konsisten di seluruh aplikasi
      final outletRows = await txn.query(
        DatabaseTables.outlets,
        where: 'id = ?',
        whereArgs: [current.outletId],
        limit: 1,
      );
      if (outletRows.isNotEmpty) {
        final existingOutlet = OutletModel.fromMap(outletRows.first);
        final updatedOutlet = existingOutlet.copyWith(
          name: cleanName,
          address: cleanAddr,
          phone: cleanPhone,
          logoPath: logoPath ?? existingOutlet.logoPath,
          updatedAt: now,
          syncStatus: SyncStatus.pending,
          syncVersion: existingOutlet.syncVersion + 1,
        );
        await txn.update(
          DatabaseTables.outlets,
          updatedOutlet.toMap(),
          where: 'id = ?',
          whereArgs: [current.outletId],
        );
        await _dbHelper.enqueueSyncOperation(
          executor: txn,
          entityType: DatabaseTables.outlets,
          entityId: updatedOutlet.id,
          action: 'upsert',
          payload: updatedOutlet.toMap(),
        );
      }

      // 2. Perbarui pasangan key-value di tabel settings
      final updates = <String, String>{
        'business_name': cleanName,
        'business_address': cleanAddr,
        'business_phone': cleanPhone,
        'receipt_footer': cleanFooter,
      };

      for (final entry in updates.entries) {
        final existingRows = await txn.query(
          DatabaseTables.settings,
          where: 'outlet_id = ? AND setting_key = ?',
          whereArgs: [current.outletId, entry.key],
          limit: 1,
        );

        if (existingRows.isEmpty) {
          final created = SettingModel(
            id: _uuid.v4(),
            outletId: current.outletId,
            settingKey: entry.key,
            settingValue: entry.value,
            createdAt: now,
            updatedAt: now,
            syncStatus: SyncStatus.pending,
          );
          await txn.insert(DatabaseTables.settings, created.toMap());
          await _dbHelper.enqueueSyncOperation(
            executor: txn,
            entityType: DatabaseTables.settings,
            entityId: created.id,
            action: 'upsert',
            payload: created.toMap(),
          );
        } else {
          final prev = SettingModel.fromMap(existingRows.first);
          final nextModel = SettingModel(
            id: prev.id,
            outletId: prev.outletId,
            settingKey: prev.settingKey,
            settingValue: entry.value,
            createdAt: prev.createdAt,
            updatedAt: now,
            syncStatus: SyncStatus.pending,
            syncVersion: prev.syncVersion + 1,
          );
          await txn.update(
            DatabaseTables.settings,
            nextModel.toMap(),
            where: 'id = ?',
            whereArgs: [prev.id],
          );
          await _dbHelper.enqueueSyncOperation(
            executor: txn,
            entityType: DatabaseTables.settings,
            entityId: nextModel.id,
            action: 'upsert',
            payload: nextModel.toMap(),
          );
        }
      }
    });

    return loadBusinessReceiptProfile(outletId: current.outletId);
  }
}
