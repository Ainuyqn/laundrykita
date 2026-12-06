import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../repositories/order_repository.dart';
import '../services/order_pricing_calculator.dart';
import 'customer_provider.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';
import 'process_provider.dart';
import 'session_provider.dart';

final orderRepositoryProvider = Provider<OrderRepository>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return OrderRepository(dbHelper);
});

/// Pratinjau nomor order otomatis berikutnya untuk ditampilkan pada Kasir Transaksi.
final nextOrderNumberPreviewProvider = FutureProvider<String>((ref) async {
  final repo = ref.watch(orderRepositoryProvider);
  return repo.previewNextOrderNumber();
});

/// Filter aktif pada halaman Daftar Pesanan Laundry.
final orderFilterProvider =
    NotifierProvider<OrderFilterNotifier, OrderFilterCriteria>(
      OrderFilterNotifier.new,
    );

class OrderFilterNotifier extends Notifier<OrderFilterCriteria> {
  @override
  OrderFilterCriteria build() => const OrderFilterCriteria();

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setLaundryStatus(LaundryStatus? status) {
    if (status == null) {
      state = state.copyWith(clearLaundryStatus: true);
    } else {
      state = state.copyWith(laundryStatus: status);
    }
  }

  void setPaymentStatus(PaymentStatus? status) {
    if (status == null) {
      state = state.copyWith(clearPaymentStatus: true);
    } else {
      state = state.copyWith(paymentStatus: status);
    }
  }

  void reset() {
    state = const OrderFilterCriteria();
  }
}

/// Daftar seluruh pesanan laundry dari SQLite sesuai filter aktif.
final ordersListProvider = FutureProvider<List<OrderModel>>((ref) async {
  final repo = ref.watch(orderRepositoryProvider);
  final filter = ref.watch(orderFilterProvider);
  return repo.getOrders(filter: filter);
});

/// Detail komposit 1 pesanan berdasarkan `orderId`.
final orderDetailProvider =
    FutureProvider.family<OrderDetailBundle?, String>((ref, orderId) async {
  final repo = ref.watch(orderRepositoryProvider);
  return repo.getOrderDetail(orderId);
});

/// Controller aksi transaksi laundry yang menyegarkan seluruh state lintas modul.
class OrderController {
  const OrderController(this._ref);
  final Ref _ref;

  void _refreshAllRelated({String? orderId, String? customerId}) {
    _ref.invalidate(ordersListProvider);
    _ref.invalidate(workshopOrdersProvider);
    _ref.invalidate(laundryStatusCountsProvider);
    _ref.invalidate(nextOrderNumberPreviewProvider);
    _ref.invalidate(customersListProvider);
    _ref.invalidate(databaseHealthProvider);
    _ref.invalidate(dashboardSummaryProvider);
    if (orderId != null) {
      _ref.invalidate(orderDetailProvider(orderId));
    }
    if (customerId != null) {
      _ref.invalidate(customerDetailProvider(customerId));
    }
  }

  Future<OrderDetailBundle> createOrder({
    required CustomerModel customer,
    required List<DraftOrderItemInput> items,
    int additionalFee = 0,
    String? additionalFeeNote,
    int discountAmount = 0,
    int initialPaymentAmount = 0,
    PaymentMethod paymentMethod = PaymentMethod.cash,
    String? paymentNotes,
    DateTime? transactionDate,
    DateTime? estimatedCompletionAt,
    String? notes,
  }) async {
    final session = await _ref.read(activeSessionProvider.future);
    final bundle = await _ref.read(orderRepositoryProvider).createOrder(
          outletId: session.outlet.id,
          customer: customer,
          items: items,
          additionalFee: additionalFee,
          additionalFeeNote: additionalFeeNote,
          discountAmount: discountAmount,
          initialPaymentAmount: initialPaymentAmount,
          paymentMethod: paymentMethod,
          paymentNotes: paymentNotes,
          transactionDate: transactionDate,
          estimatedCompletionAt: estimatedCompletionAt,
          notes: notes,
          staffUserId: session.user.id,
          staffName: session.user.name,
        );

    _refreshAllRelated(orderId: bundle.order.id, customerId: customer.id);
    return bundle;
  }

  Future<OrderModel> updateOrderDetails({
    required String orderId,
    required String customerId,
    required int additionalFee,
    String? additionalFeeNote,
    required int discountAmount,
    required DateTime estimatedCompletionAt,
    String? notes,
  }) async {
    final updated = await _ref.read(orderRepositoryProvider).updateOrderDetails(
          orderId: orderId,
          additionalFee: additionalFee,
          additionalFeeNote: additionalFeeNote,
          discountAmount: discountAmount,
          estimatedCompletionAt: estimatedCompletionAt,
          notes: notes,
        );
    _refreshAllRelated(orderId: orderId, customerId: customerId);
    return updated;
  }

  Future<OrderDetailBundle> updateLaundryStatus({
    required String orderId,
    required String customerId,
    required LaundryStatus newStatus,
    String? notes,
  }) async {
    final session = await _ref.read(activeSessionProvider.future);
    final updatedBundle =
        await _ref.read(orderRepositoryProvider).updateLaundryStatus(
              orderId: orderId,
              newStatus: newStatus,
              notes: notes,
              staffUserId: session.user.id,
              staffName: session.user.name,
              staffRole: session.user.role,
            );
    _refreshAllRelated(orderId: orderId, customerId: customerId);
    return updatedBundle;
  }

  Future<void> setStrictStatusTransition(bool enabled) async {
    await _ref
        .read(orderRepositoryProvider)
        .setStrictStatusTransition(enabled: enabled);
    _ref.invalidate(strictStatusTransitionProvider);
  }
}

final orderControllerProvider = Provider<OrderController>((ref) {
  return OrderController(ref);
});
