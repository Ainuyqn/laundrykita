import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../repositories/payment_repository.dart';
import 'customer_provider.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';
import 'order_provider.dart';
import 'process_provider.dart';
import 'session_provider.dart';

final paymentRepositoryProvider = Provider<PaymentRepository>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return PaymentRepository(dbHelper);
});

/// State filter untuk halaman Pembayaran (Tab Piutang & Tab Riwayat Pembayaran).
class PaymentFilterState {
  const PaymentFilterState({
    this.searchQuery = '',
    this.unpaidStatusFilter,
    this.methodFilter,
  });

  final String searchQuery;
  final PaymentStatus? unpaidStatusFilter;
  final PaymentMethod? methodFilter;

  PaymentFilterState copyWith({
    String? searchQuery,
    PaymentStatus? unpaidStatusFilter,
    bool clearUnpaidStatus = false,
    PaymentMethod? methodFilter,
    bool clearMethod = false,
  }) {
    return PaymentFilterState(
      searchQuery: searchQuery ?? this.searchQuery,
      unpaidStatusFilter: clearUnpaidStatus
          ? null
          : (unpaidStatusFilter ?? this.unpaidStatusFilter),
      methodFilter: clearMethod ? null : (methodFilter ?? this.methodFilter),
    );
  }
}

final paymentFilterProvider =
    NotifierProvider<PaymentFilterNotifier, PaymentFilterState>(
      PaymentFilterNotifier.new,
    );

class PaymentFilterNotifier extends Notifier<PaymentFilterState> {
  @override
  PaymentFilterState build() => const PaymentFilterState();

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setUnpaidStatusFilter(PaymentStatus? status) {
    if (status == null) {
      state = state.copyWith(clearUnpaidStatus: true);
    } else {
      state = state.copyWith(unpaidStatusFilter: status);
    }
  }

  void setMethodFilter(PaymentMethod? method) {
    if (method == null) {
      state = state.copyWith(clearMethod: true);
    } else {
      state = state.copyWith(methodFilter: method);
    }
  }

  void reset() {
    state = const PaymentFilterState();
  }
}

/// Ringkasan agregat pembayaran diterima per metode & sisa piutang.
final paymentOverviewProvider =
    FutureProvider<PaymentOverviewSummary>((ref) async {
  final repo = ref.watch(paymentRepositoryProvider);
  return repo.getOverviewSummary();
});

/// Daftar pesanan belum lunas / piutang sesuai filter aktif.
final unpaidOrdersProvider = FutureProvider<List<OrderModel>>((ref) async {
  final repo = ref.watch(paymentRepositoryProvider);
  final filter = ref.watch(paymentFilterProvider);
  return repo.getUnpaidOrders(
    searchQuery: filter.searchQuery,
    statusFilter: filter.unpaidStatusFilter,
  );
});

/// Daftar riwayat pembayaran lengkap sesuai filter aktif.
final paymentHistoryListProvider =
    FutureProvider<List<PaymentHistoryEntry>>((ref) async {
  final repo = ref.watch(paymentRepositoryProvider);
  final filter = ref.watch(paymentFilterProvider);
  return repo.getPaymentHistory(
    searchQuery: filter.searchQuery,
    methodFilter: filter.methodFilter,
  );
});

/// Controller pencatatan pembayaran yang menyegarkan seluruh state lintas modul.
class PaymentController {
  const PaymentController(this._ref);
  final Ref _ref;

  Future<RecordedPaymentResult> recordPayment({
    required String orderId,
    required String customerId,
    required int tenderedAmount,
    required PaymentMethod paymentMethod,
    PaymentType? explicitType,
    String? notes,
  }) async {
    final session = await _ref.read(activeSessionProvider.future);
    final result = await _ref.read(paymentRepositoryProvider).recordPayment(
          orderId: orderId,
          tenderedAmount: tenderedAmount,
          paymentMethod: paymentMethod,
          explicitType: explicitType,
          notes: notes,
          staffUserId: session.user.id,
          staffName: session.user.name,
        );

    _ref.invalidate(paymentOverviewProvider);
    _ref.invalidate(unpaidOrdersProvider);
    _ref.invalidate(paymentHistoryListProvider);
    _ref.invalidate(ordersListProvider);
    _ref.invalidate(workshopOrdersProvider);
    _ref.invalidate(orderDetailProvider(orderId));
    _ref.invalidate(customerDetailProvider(customerId));
    _ref.invalidate(databaseHealthProvider);
    _ref.invalidate(dashboardSummaryProvider);

    return result;
  }
}

final paymentControllerProvider = Provider<PaymentController>((ref) {
  return PaymentController(ref);
});
