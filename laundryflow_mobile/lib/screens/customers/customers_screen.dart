import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/customer_provider.dart';
import '../../widgets/widgets.dart';
import 'widgets/customer_form_sheet.dart';

/// Halaman 4: Pelanggan (Fase 6 — CRUD SQLite Offline-First, Pencarian, & Agregasi Transaksi).
class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(customerSearchQueryProvider),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openCreateCustomer() async {
    final created = await CustomerFormSheet.show(context);
    if (created != null && mounted) {
      AppSnackBar.showSuccess(
        context,
        'Pelanggan "${created.name}" berhasil disimpan ke database lokal.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final customersAsync = ref.watch(customersListProvider);
    final activeQuery = ref.watch(customerSearchQueryProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateCustomer,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Tambah Pelanggan'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (val) =>
                  ref.read(customerSearchQueryProvider.notifier).setQuery(val),
              decoration: InputDecoration(
                hintText: 'Cari nama, nomor HP, atau alamat pelanggan...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: activeQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Bersihkan Pencarian',
                        onPressed: () {
                          _searchController.clear();
                          ref.read(customerSearchQueryProvider.notifier).clear();
                        },
                        icon: const Icon(Icons.clear_rounded),
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: customersAsync.when(
              loading: () => const AppLoadingState(
                message: 'Memuat direktori pelanggan dari SQLite...',
              ),
              error: (err, _) => AppErrorState(
                title: 'Gagal Memuat Pelanggan',
                message: '$err',
                onRetry: () => ref.invalidate(customersListProvider),
              ),
              data: (customers) {
                if (customers.isEmpty) {
                  if (activeQuery.trim().isNotEmpty) {
                    return AppEmptyState(
                      icon: Icons.search_off_rounded,
                      title: 'Pelanggan Tidak Ditemukan',
                      subtitle:
                          'Tidak ada pelanggan yang cocok dengan kata kunci "$activeQuery".',
                      actionLabel: 'Reset Pencarian',
                      onAction: () {
                        _searchController.clear();
                        ref.read(customerSearchQueryProvider.notifier).clear();
                      },
                    );
                  }

                  return AppEmptyState(
                    icon: Icons.people_alt_rounded,
                    title: 'Belum Ada Pelanggan Terdaftar',
                    subtitle:
                        'Tambahkan pelanggan laundry pertama Anda. Seluruh data tersimpan langsung di SQLite meskipun tanpa internet.',
                    actionLabel: 'Tambah Pelanggan',
                    onAction: _openCreateCustomer,
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(customersListProvider);
                    await ref.read(customersListProvider.future);
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.sm,
                      AppSpacing.lg,
                      88,
                    ),
                    itemCount: customers.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, index) {
                      final customer = customers[index];
                      return _CustomerCard(
                        customer: customer,
                        colorScheme: colorScheme,
                        onTap: () => context.go(
                          '${AppRoutes.customers}/${customer.id}',
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({
    required this.customer,
    required this.colorScheme,
    required this.onTap,
  });

  final CustomerModel customer;
  final ColorScheme colorScheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final initial = customer.name.trim().isNotEmpty
        ? customer.name.trim()[0].toUpperCase()
        : '?';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: colorScheme.primaryContainer,
                child: Text(
                  initial,
                  style: TextStyle(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      customer.phone,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    if (customer.address != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        customer.address!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    AppFormatters.rupiah(customer.totalTransactionsAmount),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${customer.totalOrdersCount} pesanan',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
