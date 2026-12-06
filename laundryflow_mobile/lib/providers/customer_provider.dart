import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../repositories/customer_repository.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';

final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return CustomerRepository(dbHelper);
});

/// State kata kunci pencarian pelanggan pada layar daftar pelanggan.
final customerSearchQueryProvider =
    NotifierProvider<CustomerSearchQueryNotifier, String>(
      CustomerSearchQueryNotifier.new,
    );

class CustomerSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) {
    state = value;
  }

  void clear() {
    state = '';
  }
}

/// Daftar pelanggan reaktif yang terfilter berdasarkan kata kunci pencarian.
final customersListProvider = FutureProvider<List<CustomerModel>>((ref) async {
  final repo = ref.watch(customerRepositoryProvider);
  final query = ref.watch(customerSearchQueryProvider);
  return repo.getCustomers(searchQuery: query);
});

/// Detail pelanggan beserta riwayat pesanannya berdasarkan `customerId`.
final customerDetailProvider =
    FutureProvider.family<CustomerDetailBundle?, String>((ref, customerId) async {
  final repo = ref.watch(customerRepositoryProvider);
  return repo.getCustomerDetail(customerId);
});

/// Controller aksi mutasi pelanggan yang otomatis menyegarkan seluruh provider terkait.
class CustomerController {
  const CustomerController(this._ref);
  final Ref _ref;

  void _refreshRelatedProviders([String? customerId]) {
    _ref.invalidate(customersListProvider);
    _ref.invalidate(databaseHealthProvider);
    _ref.invalidate(dashboardSummaryProvider);
    if (customerId != null) {
      _ref.invalidate(customerDetailProvider(customerId));
    }
  }

  Future<CustomerModel> create({
    required String name,
    required String phone,
    String? address,
    String? notes,
  }) async {
    final created = await _ref.read(customerRepositoryProvider).createCustomer(
          name: name,
          phone: phone,
          address: address,
          notes: notes,
        );
    _refreshRelatedProviders();
    return created;
  }

  Future<CustomerModel> update({
    required String customerId,
    required String name,
    required String phone,
    String? address,
    String? notes,
  }) async {
    final updated = await _ref.read(customerRepositoryProvider).updateCustomer(
          customerId: customerId,
          name: name,
          phone: phone,
          address: address,
          notes: notes,
        );
    _refreshRelatedProviders(customerId);
    return updated;
  }

  Future<void> delete(String customerId) async {
    await _ref.read(customerRepositoryProvider).deleteCustomer(customerId);
    _refreshRelatedProviders(customerId);
  }
}

final customerControllerProvider = Provider<CustomerController>((ref) {
  return CustomerController(ref);
});
