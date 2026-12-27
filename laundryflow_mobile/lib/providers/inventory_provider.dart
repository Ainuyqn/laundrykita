import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../repositories/inventory_repository.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';
import 'expense_provider.dart';
import 'session_provider.dart';

final inventoryRepositoryProvider = Provider<InventoryRepository>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return InventoryRepository(dbHelper);
});

/// State filter untuk halaman Stok Bahan (Sprint 2 — PB-06).
class InventoryFilterState {
  const InventoryFilterState({
    this.searchQuery = '',
    this.selectedCategory,
    this.onlyLowStock = false,
  });

  final String searchQuery;
  final InventoryCategory? selectedCategory;
  final bool onlyLowStock;

  InventoryFilterState copyWith({
    String? searchQuery,
    InventoryCategory? selectedCategory,
    bool clearCategory = false,
    bool? onlyLowStock,
  }) {
    return InventoryFilterState(
      searchQuery: searchQuery ?? this.searchQuery,
      selectedCategory:
          clearCategory ? null : (selectedCategory ?? this.selectedCategory),
      onlyLowStock: onlyLowStock ?? this.onlyLowStock,
    );
  }
}

final inventoryFilterProvider =
    NotifierProvider<InventoryFilterNotifier, InventoryFilterState>(
      InventoryFilterNotifier.new,
    );

class InventoryFilterNotifier extends Notifier<InventoryFilterState> {
  @override
  InventoryFilterState build() => const InventoryFilterState();

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setCategory(InventoryCategory? category) {
    if (category == null) {
      state = state.copyWith(clearCategory: true);
    } else {
      state = state.copyWith(selectedCategory: category);
    }
  }

  void setOnlyLowStock(bool value) {
    state = state.copyWith(onlyLowStock: value);
  }

  void reset() {
    state = const InventoryFilterState();
  }
}

final inventoryItemsProvider =
    FutureProvider<List<InventoryItemModel>>((ref) async {
  final repo = ref.watch(inventoryRepositoryProvider);
  final filter = ref.watch(inventoryFilterProvider);
  return repo.getItems(
    category: filter.selectedCategory,
    searchQuery: filter.searchQuery,
    onlyLowStock: filter.onlyLowStock,
  );
});

final inventorySummaryProvider =
    FutureProvider<InventorySummaryMetrics>((ref) async {
  final repo = ref.watch(inventoryRepositoryProvider);
  return repo.getSummaryMetrics();
});

final inventoryMovementsProvider =
    FutureProvider<List<InventoryMovementModel>>((ref) async {
  final repo = ref.watch(inventoryRepositoryProvider);
  return repo.getMovements(limit: 60);
});

/// Controller aksi CRUD & mutasi Stok Bahan yang otomatis me-refresh seluruh provider terkait.
class InventoryController {
  const InventoryController(this._ref);
  final Ref _ref;

  void _refreshAll({bool expenseAffected = false}) {
    _ref.invalidate(inventoryItemsProvider);
    _ref.invalidate(inventorySummaryProvider);
    _ref.invalidate(inventoryMovementsProvider);
    _ref.invalidate(databaseHealthProvider);
    _ref.invalidate(ownerSystemControlProvider);
    if (expenseAffected) {
      _ref.invalidate(expenseReportProvider);
      _ref.invalidate(dashboardSummaryProvider);
    }
  }

  Future<(String? userId, String userName)> _resolveActor() async {
    final session = await _ref.read(activeSessionProvider.future);
    return (session.user.id, session.user.name);
  }

  Future<InventoryItemModel> createItem({
    required String name,
    required InventoryCategory category,
    required InventoryUnit unit,
    double initialStock = 0,
    required double minStock,
    int unitCost = 0,
    String? notes,
  }) async {
    final (userId, userName) = await _resolveActor();
    final created = await _ref.read(inventoryRepositoryProvider).createItem(
          name: name,
          category: category,
          unit: unit,
          initialStock: initialStock,
          minStock: minStock,
          unitCost: unitCost,
          notes: notes,
          staffUserId: userId,
          staffName: userName,
        );
    _refreshAll();
    return created;
  }

  Future<InventoryItemModel> updateItem({
    required String itemId,
    required String name,
    required InventoryCategory category,
    required InventoryUnit unit,
    required double minStock,
    required int unitCost,
    String? notes,
    bool? isActive,
  }) async {
    final updated = await _ref.read(inventoryRepositoryProvider).updateItem(
          itemId: itemId,
          name: name,
          category: category,
          unit: unit,
          minStock: minStock,
          unitCost: unitCost,
          notes: notes,
          isActive: isActive,
        );
    _refreshAll();
    return updated;
  }

  Future<InventoryItemModel> recordRestock({
    required String itemId,
    required double quantity,
    int? purchaseTotalCost,
    bool recordAsExpense = false,
    String? notes,
  }) async {
    final (userId, userName) = await _resolveActor();
    final updated = await _ref.read(inventoryRepositoryProvider).recordRestock(
          itemId: itemId,
          quantity: quantity,
          purchaseTotalCost: purchaseTotalCost,
          recordAsExpense: recordAsExpense,
          notes: notes,
          staffUserId: userId,
          staffName: userName,
        );
    _refreshAll(expenseAffected: recordAsExpense);
    return updated;
  }

  Future<InventoryItemModel> recordUsage({
    required String itemId,
    required double quantity,
    String? notes,
  }) async {
    final (userId, userName) = await _resolveActor();
    final updated = await _ref.read(inventoryRepositoryProvider).recordUsage(
          itemId: itemId,
          quantity: quantity,
          notes: notes,
          staffUserId: userId,
          staffName: userName,
        );
    _refreshAll();
    return updated;
  }

  Future<InventoryItemModel> adjustStock({
    required String itemId,
    required double actualStock,
    String? notes,
  }) async {
    final (userId, userName) = await _resolveActor();
    final updated = await _ref.read(inventoryRepositoryProvider).adjustStock(
          itemId: itemId,
          actualStock: actualStock,
          notes: notes,
          staffUserId: userId,
          staffName: userName,
        );
    _refreshAll();
    return updated;
  }

  Future<void> deleteItem(String itemId) async {
    await _ref.read(inventoryRepositoryProvider).deleteItem(itemId);
    _refreshAll();
  }
}

final inventoryControllerProvider = Provider<InventoryController>((ref) {
  return InventoryController(ref);
});
