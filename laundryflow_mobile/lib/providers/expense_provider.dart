import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../repositories/expense_repository.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';
import 'session_provider.dart';

final expenseRepositoryProvider = Provider<ExpenseRepository>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return ExpenseRepository(dbHelper);
});

/// State filter aktif pada halaman Pengeluaran.
final expenseFilterProvider =
    NotifierProvider<ExpenseFilterNotifier, ExpenseFilterCriteria>(
      ExpenseFilterNotifier.new,
    );

class ExpenseFilterNotifier extends Notifier<ExpenseFilterCriteria> {
  @override
  ExpenseFilterCriteria build() => const ExpenseFilterCriteria(
        periodPreset: ExpensePeriodPreset.thisMonth,
      );

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setCategory(ExpenseCategory? category) {
    if (category == null) {
      state = state.copyWith(clearCategory: true);
    } else {
      state = state.copyWith(category: category);
    }
  }

  void setPeriodPreset(ExpensePeriodPreset preset) {
    state = state.copyWith(periodPreset: preset);
  }

  void setCustomRange(DateTime start, DateTime end) {
    state = state.copyWith(
      periodPreset: ExpensePeriodPreset.custom,
      customStartDate: start,
      customEndDate: end,
    );
  }

  void reset() {
    state = const ExpenseFilterCriteria(
      periodPreset: ExpensePeriodPreset.thisMonth,
    );
  }
}

/// Provider laporan & daftar pengeluaran terfilter dari SQLite.
final expenseReportProvider = FutureProvider<ExpenseReportSummary>((ref) async {
  final repo = ref.watch(expenseRepositoryProvider);
  final filter = ref.watch(expenseFilterProvider);
  return repo.getExpenseReport(filter: filter);
});

/// Controller aksi CRUD pengeluaran yang otomatis menyegarkan Dashboard & Laporan Biaya.
class ExpenseController {
  const ExpenseController(this._ref);
  final Ref _ref;

  void _refreshRelated() {
    _ref.invalidate(expenseReportProvider);
    _ref.invalidate(databaseHealthProvider);
    _ref.invalidate(dashboardSummaryProvider);
  }

  Future<ExpenseModel> create({
    required String title,
    required ExpenseCategory category,
    required int amount,
    required DateTime expenseDate,
    String? notes,
  }) async {
    final session = await _ref.read(activeSessionProvider.future);
    final created = await _ref.read(expenseRepositoryProvider).createExpense(
          outletId: session.outlet.id,
          title: title,
          category: category,
          amount: amount,
          expenseDate: expenseDate,
          notes: notes,
          staffUserId: session.user.id,
          staffName: session.user.name,
        );
    _refreshRelated();
    return created;
  }

  Future<ExpenseModel> update({
    required String expenseId,
    required String title,
    required ExpenseCategory category,
    required int amount,
    required DateTime expenseDate,
    String? notes,
  }) async {
    final updated = await _ref.read(expenseRepositoryProvider).updateExpense(
          expenseId: expenseId,
          title: title,
          category: category,
          amount: amount,
          expenseDate: expenseDate,
          notes: notes,
        );
    _refreshRelated();
    return updated;
  }

  Future<void> delete(String expenseId) async {
    await _ref.read(expenseRepositoryProvider).deleteExpense(expenseId);
    _refreshRelated();
  }
}

final expenseControllerProvider = Provider<ExpenseController>((ref) {
  return ExpenseController(ref);
});
