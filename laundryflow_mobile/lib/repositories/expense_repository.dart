import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';

/// Exception validasi bisnis pada modul Pengeluaran.
class ExpenseValidationException implements Exception {
  const ExpenseValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Pilihan periode cepat filter tanggal pengeluaran.
enum ExpensePeriodPreset {
  all('Semua Waktu'),
  today('Hari Ini'),
  last7Days('7 Hari Terakhir'),
  thisMonth('Bulan Ini'),
  custom('Rentang Kustom');

  const ExpensePeriodPreset(this.label);
  final String label;
}

/// Kriteria pencarian, filter kategori, dan filter rentang tanggal pengeluaran.
class ExpenseFilterCriteria {
  const ExpenseFilterCriteria({
    this.searchQuery = '',
    this.category,
    this.periodPreset = ExpensePeriodPreset.thisMonth,
    this.customStartDate,
    this.customEndDate,
  });

  final String searchQuery;
  final ExpenseCategory? category;
  final ExpensePeriodPreset periodPreset;
  final DateTime? customStartDate;
  final DateTime? customEndDate;

  ExpenseFilterCriteria copyWith({
    String? searchQuery,
    ExpenseCategory? category,
    bool clearCategory = false,
    ExpensePeriodPreset? periodPreset,
    DateTime? customStartDate,
    DateTime? customEndDate,
  }) {
    return ExpenseFilterCriteria(
      searchQuery: searchQuery ?? this.searchQuery,
      category: clearCategory ? null : (category ?? this.category),
      periodPreset: periodPreset ?? this.periodPreset,
      customStartDate: customStartDate ?? this.customStartDate,
      customEndDate: customEndDate ?? this.customEndDate,
    );
  }

  /// Menghitung batas waktu lokal (inklusif awal hari s/d eksklusif hari berikutnya)
  /// lalu mengonversinya ke ISO-8601 UTC agar indeks SQLite bekerja akurat.
  (String startUtc, String endUtc)? resolveUtcBounds(DateTime referenceNow) {
    final localNow = referenceNow.toLocal();
    final todayStart = DateTime(localNow.year, localNow.month, localNow.day);

    switch (periodPreset) {
      case ExpensePeriodPreset.all:
        return null;
      case ExpensePeriodPreset.today:
        final end = todayStart.add(const Duration(days: 1));
        return (todayStart.toUtc().toIso8601String(), end.toUtc().toIso8601String());
      case ExpensePeriodPreset.last7Days:
        final start = todayStart.subtract(const Duration(days: 6));
        final end = todayStart.add(const Duration(days: 1));
        return (start.toUtc().toIso8601String(), end.toUtc().toIso8601String());
      case ExpensePeriodPreset.thisMonth:
        final start = DateTime(localNow.year, localNow.month, 1);
        final end = DateTime(localNow.year, localNow.month + 1, 1);
        return (start.toUtc().toIso8601String(), end.toUtc().toIso8601String());
      case ExpensePeriodPreset.custom:
        if (customStartDate == null || customEndDate == null) return null;
        final sLocal = customStartDate!.toLocal();
        final eLocal = customEndDate!.toLocal();
        final start = DateTime(sLocal.year, sLocal.month, sLocal.day);
        final end = DateTime(eLocal.year, eLocal.month, eLocal.day)
            .add(const Duration(days: 1));
        return (start.toUtc().toIso8601String(), end.toUtc().toIso8601String());
    }
  }
}

/// Rincian laporan pengeluaran per kategori.
class ExpenseCategoryBreakdown {
  const ExpenseCategoryBreakdown({
    required this.category,
    required this.totalAmount,
    required this.itemsCount,
    required this.percentage,
  });

  final ExpenseCategory category;
  final int totalAmount;
  final int itemsCount;
  final double percentage;
}

/// Ringkasan laporan pengeluaran beserta daftar item terfilter.
class ExpenseReportSummary {
  const ExpenseReportSummary({
    required this.totalAmount,
    required this.itemsCount,
    required this.expenses,
    required this.categoryBreakdowns,
  });

  final int totalAmount;
  final int itemsCount;
  final List<ExpenseModel> expenses;
  final List<ExpenseCategoryBreakdown> categoryBreakdowns;
}

/// Repository Offline-First untuk pengelolaan Pengeluaran Operasional di SQLite + antrean Sync.
class ExpenseRepository {
  const ExpenseRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;
  static const Uuid _uuid = Uuid();

  static void _validateInputs({
    required String title,
    required int amount,
  }) {
    if (title.trim().length < 2) {
      throw const ExpenseValidationException(
        'Nama pengeluaran minimal 2 karakter.',
      );
    }
    if (amount <= 0) {
      throw const ExpenseValidationException(
        'Nominal pengeluaran harus lebih besar dari Rp0.',
      );
    }
  }

  Future<String> _resolveOutletId(String? outletId) async {
    if (outletId != null && outletId.isNotEmpty) {
      return outletId;
    }
    final db = await _dbHelper.database;
    final rows = await db.query(
      DatabaseTables.outlets,
      columns: ['id'],
      where: 'deleted_at IS NULL AND is_active = 1',
      orderBy: 'created_at ASC',
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return rows.first['id'] as String;
    }
    return InitialLocalSeeder.defaultOutletId;
  }

  /// Mengambil daftar pengeluaran & ringkasan laporan pengeluaran berdasarkan filter.
  Future<ExpenseReportSummary> getExpenseReport({
    String? outletId,
    ExpenseFilterCriteria filter = const ExpenseFilterCriteria(
      periodPreset: ExpensePeriodPreset.all,
    ),
    DateTime? referenceNow,
  }) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);
    final refTime = referenceNow ?? DateTime.now();

    final whereParts = <String>['outlet_id = ?', 'deleted_at IS NULL'];
    final args = <Object?>[targetOutletId];

    if (filter.category != null) {
      whereParts.add('category = ?');
      args.add(filter.category!.dbValue);
    }

    final bounds = filter.resolveUtcBounds(refTime);
    if (bounds != null) {
      whereParts.add('expense_date >= ? AND expense_date < ?');
      args.addAll([bounds.$1, bounds.$2]);
    }

    final keyword = filter.searchQuery.trim();
    if (keyword.isNotEmpty) {
      final pattern = '%$keyword%';
      whereParts.add(
        '(title LIKE ? OR COALESCE(notes, \'\') LIKE ? OR recorded_by_name LIKE ?)',
      );
      args.addAll([pattern, pattern, pattern]);
    }

    final rows = await db.query(
      DatabaseTables.expenses,
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'expense_date DESC, created_at DESC',
    );

    final expenses = rows.map(ExpenseModel.fromMap).toList();

    int totalAmount = 0;
    final sumByCat = <ExpenseCategory, int>{};
    final countByCat = <ExpenseCategory, int>{};

    for (final exp in expenses) {
      totalAmount += exp.amount;
      sumByCat[exp.category] = (sumByCat[exp.category] ?? 0) + exp.amount;
      countByCat[exp.category] = (countByCat[exp.category] ?? 0) + 1;
    }

    final breakdowns = sumByCat.entries.map((entry) {
      final pct = totalAmount > 0 ? (entry.value / totalAmount) * 100.0 : 0.0;
      return ExpenseCategoryBreakdown(
        category: entry.key,
        totalAmount: entry.value,
        itemsCount: countByCat[entry.key] ?? 0,
        percentage: pct,
      );
    }).toList()
      ..sort((a, b) => b.totalAmount.compareTo(a.totalAmount));

    return ExpenseReportSummary(
      totalAmount: totalAmount,
      itemsCount: expenses.length,
      expenses: expenses,
      categoryBreakdowns: breakdowns,
    );
  }

  /// Mencatat pengeluaran baru ke SQLite dan antrean sinkronisasi secara atomik.
  Future<ExpenseModel> createExpense({
    String? outletId,
    required String title,
    required ExpenseCategory category,
    required int amount,
    DateTime? expenseDate,
    String? notes,
    String? staffUserId,
    required String staffName,
    String? deviceId,
  }) async {
    _validateInputs(title: title, amount: amount);

    final targetOutletId = await _resolveOutletId(outletId);
    final now = DateTime.now().toUtc();
    final effectiveDate = (expenseDate ?? now).toUtc();
    final cleanNotes =
        (notes == null || notes.trim().isEmpty) ? null : notes.trim();

    return _dbHelper.runInTransaction((txn) async {
      final expense = ExpenseModel(
        id: _uuid.v4(),
        outletId: targetOutletId,
        title: title.trim(),
        category: category,
        amount: amount,
        expenseDate: effectiveDate,
        recordedBy: staffUserId,
        recordedByName: staffName,
        notes: cleanNotes,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: 1,
        deviceId: deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.insert(DatabaseTables.expenses, expense.toMap());
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.expenses,
        entityId: expense.id,
        action: 'upsert',
        payload: expense.toMap(),
      );

      return expense;
    });
  }

  /// Memperbarui data pengeluaran di SQLite + menaikkan `sync_version` + antrean sync.
  Future<ExpenseModel> updateExpense({
    required String expenseId,
    required String title,
    required ExpenseCategory category,
    required int amount,
    required DateTime expenseDate,
    String? notes,
    String? deviceId,
  }) async {
    _validateInputs(title: title, amount: amount);

    final now = DateTime.now().toUtc();
    final cleanNotes =
        (notes == null || notes.trim().isEmpty) ? null : notes.trim();

    return _dbHelper.runInTransaction((txn) async {
      final existingRows = await txn.query(
        DatabaseTables.expenses,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [expenseId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw const ExpenseValidationException(
          'Data pengeluaran tidak ditemukan.',
        );
      }

      final existing = ExpenseModel.fromMap(existingRows.first);
      final updated = existing.copyWith(
        title: title.trim(),
        category: category,
        amount: amount,
        expenseDate: expenseDate.toUtc(),
        notes: cleanNotes,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: existing.syncVersion + 1,
        deviceId: deviceId ?? existing.deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.update(
        DatabaseTables.expenses,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [expenseId],
      );
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.expenses,
        entityId: updated.id,
        action: 'upsert',
        payload: updated.toMap(),
      );

      return updated;
    });
  }

  /// Menghapus pengeluaran secara soft-delete (`deleted_at`) + mencatat antrean sync.
  Future<void> deleteExpense(
    String expenseId, {
    String? deviceId,
  }) async {
    final now = DateTime.now().toUtc();

    await _dbHelper.runInTransaction((txn) async {
      final existingRows = await txn.query(
        DatabaseTables.expenses,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [expenseId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw const ExpenseValidationException(
          'Data pengeluaran tidak ditemukan.',
        );
      }

      final existing = ExpenseModel.fromMap(existingRows.first);
      final softDeleted = existing.copyWith(
        updatedAt: now,
        deletedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: existing.syncVersion + 1,
        deviceId: deviceId ?? existing.deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.update(
        DatabaseTables.expenses,
        softDeleted.toMap(),
        where: 'id = ?',
        whereArgs: [expenseId],
      );
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.expenses,
        entityId: softDeleted.id,
        action: 'delete',
        payload: softDeleted.toMap(),
      );
    });
  }
}
