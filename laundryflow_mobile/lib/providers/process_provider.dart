import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import 'order_provider.dart';

/// State filter papan operasional Proses Laundry.
class ProcessFilterState {
  const ProcessFilterState({
    this.searchQuery = '',
    this.selectedStatus,
    this.includeCompleted = false,
  });

  final String searchQuery;
  final LaundryStatus? selectedStatus;
  final bool includeCompleted;

  ProcessFilterState copyWith({
    String? searchQuery,
    LaundryStatus? selectedStatus,
    bool clearSelectedStatus = false,
    bool? includeCompleted,
  }) {
    return ProcessFilterState(
      searchQuery: searchQuery ?? this.searchQuery,
      selectedStatus: clearSelectedStatus
          ? null
          : (selectedStatus ?? this.selectedStatus),
      includeCompleted: includeCompleted ?? this.includeCompleted,
    );
  }
}

final processFilterProvider =
    NotifierProvider<ProcessFilterNotifier, ProcessFilterState>(
      ProcessFilterNotifier.new,
    );

class ProcessFilterNotifier extends Notifier<ProcessFilterState> {
  @override
  ProcessFilterState build() => const ProcessFilterState();

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setSelectedStatus(LaundryStatus? status) {
    if (status == null) {
      state = state.copyWith(clearSelectedStatus: true);
    } else {
      state = state.copyWith(selectedStatus: status);
    }
  }

  void setIncludeCompleted(bool value) {
    state = state.copyWith(includeCompleted: value);
  }

  void reset() {
    state = const ProcessFilterState();
  }
}

/// Konfigurasi apakah transisi status wajib berurutan ketat (+1 tahap).
final strictStatusTransitionProvider = FutureProvider<bool>((ref) async {
  final repo = ref.watch(orderRepositoryProvider);
  return repo.isStrictStatusTransitionEnabled();
});

/// Jumlah pesanan per masing-masing dari 9 tahapan proses laundry.
final laundryStatusCountsProvider =
    FutureProvider<Map<LaundryStatus, int>>((ref) async {
  final repo = ref.watch(orderRepositoryProvider);
  return repo.getLaundryStatusCounts();
});

/// Daftar pesanan antrean workshop sesuai filter aktif.
final workshopOrdersProvider = FutureProvider<List<OrderModel>>((ref) async {
  final repo = ref.watch(orderRepositoryProvider);
  final filter = ref.watch(processFilterProvider);
  return repo.getWorkshopOrders(
    searchQuery: filter.searchQuery,
    statusFilter: filter.selectedStatus,
    includeCompleted: filter.includeCompleted,
  );
});
