import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../repositories/service_repository.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';

final serviceRepositoryProvider = Provider<ServiceRepository>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return ServiceRepository(dbHelper);
});

/// State filter katalog layanan pada halaman Layanan dan Harga.
class ServiceFilterState {
  const ServiceFilterState({
    this.searchQuery = '',
    this.selectedCategory,
    this.onlyActive = false,
  });

  final String searchQuery;
  final ServiceCategory? selectedCategory;
  final bool onlyActive;

  ServiceFilterState copyWith({
    String? searchQuery,
    ServiceCategory? selectedCategory,
    bool clearCategory = false,
    bool? onlyActive,
  }) {
    return ServiceFilterState(
      searchQuery: searchQuery ?? this.searchQuery,
      selectedCategory:
          clearCategory ? null : (selectedCategory ?? this.selectedCategory),
      onlyActive: onlyActive ?? this.onlyActive,
    );
  }
}

final serviceFilterProvider =
    NotifierProvider<ServiceFilterNotifier, ServiceFilterState>(
      ServiceFilterNotifier.new,
    );

class ServiceFilterNotifier extends Notifier<ServiceFilterState> {
  @override
  ServiceFilterState build() => const ServiceFilterState();

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setCategory(ServiceCategory? category) {
    if (category == null) {
      state = state.copyWith(clearCategory: true);
    } else {
      state = state.copyWith(selectedCategory: category);
    }
  }

  void setOnlyActive(bool value) {
    state = state.copyWith(onlyActive: value);
  }

  void reset() {
    state = const ServiceFilterState();
  }
}

/// Provider daftar layanan terfilter untuk halaman manajemen Layanan & Harga.
final servicesListProvider = FutureProvider<List<ServiceModel>>((ref) async {
  final repo = ref.watch(serviceRepositoryProvider);
  final filter = ref.watch(serviceFilterProvider);
  return repo.getServices(
    searchQuery: filter.searchQuery,
    category: filter.selectedCategory,
    onlyActive: filter.onlyActive,
  );
});

/// Provider khusus layanan aktif untuk pemilih layanan di Kasir Transaksi (Fase 8).
final activeServicesProvider = FutureProvider<List<ServiceModel>>((ref) async {
  final repo = ref.watch(serviceRepositoryProvider);
  return repo.getServices(onlyActive: true);
});

/// Controller aksi CRUD layanan yang otomatis memperbarui seluruh provider terkait.
class ServiceController {
  const ServiceController(this._ref);
  final Ref _ref;

  void _refreshProviders() {
    _ref.invalidate(servicesListProvider);
    _ref.invalidate(activeServicesProvider);
    _ref.invalidate(databaseHealthProvider);
    _ref.invalidate(dashboardSummaryProvider);
  }

  Future<ServiceModel> create({
    required String name,
    required ServiceCategory category,
    required ServiceUnitType unitType,
    required int price,
    required int estimatedHours,
    String? description,
    bool isActive = true,
  }) async {
    final created = await _ref.read(serviceRepositoryProvider).createService(
          name: name,
          category: category,
          unitType: unitType,
          price: price,
          estimatedHours: estimatedHours,
          description: description,
          isActive: isActive,
        );
    _refreshProviders();
    return created;
  }

  Future<ServiceModel> update({
    required String serviceId,
    required String name,
    required ServiceCategory category,
    required ServiceUnitType unitType,
    required int price,
    required int estimatedHours,
    String? description,
    required bool isActive,
  }) async {
    final updated = await _ref.read(serviceRepositoryProvider).updateService(
          serviceId: serviceId,
          name: name,
          category: category,
          unitType: unitType,
          price: price,
          estimatedHours: estimatedHours,
          description: description,
          isActive: isActive,
        );
    _refreshProviders();
    return updated;
  }

  Future<ServiceModel> toggleActive({
    required String serviceId,
    required bool isActive,
  }) async {
    final updated = await _ref
        .read(serviceRepositoryProvider)
        .toggleServiceActive(serviceId: serviceId, isActive: isActive);
    _refreshProviders();
    return updated;
  }

  Future<void> delete(String serviceId) async {
    await _ref.read(serviceRepositoryProvider).deleteService(serviceId);
    _refreshProviders();
  }
}

final serviceControllerProvider = Provider<ServiceController>((ref) {
  return ServiceController(ref);
});
