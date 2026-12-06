import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/order_provider.dart';
import '../../widgets/widgets.dart';

/// Halaman 3: Daftar Pesanan Laundry (Fase 8 — Pencarian, Filter Status & Bayar, Navigasi Detail).
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(orderFilterProvider).searchQuery,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(orderFilterProvider);
    final ordersAsync = ref.watch(ordersListProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.go(AppRoutes.transactions),
        icon: const Icon(Icons.add_shopping_cart_rounded),
        label: const Text('Order Baru'),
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
              onChanged: (v) =>
                  ref.read(orderFilterProvider.notifier).setSearchQuery(v),
              decoration: InputDecoration(
                hintText: 'Cari nomor order (LK-...), nama, atau HP pelanggan...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: filter.searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Bersihkan Pencarian',
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(orderFilterProvider.notifier)
                              .setSearchQuery('');
                        },
                        icon: const Icon(Icons.clear_rounded),
                      )
                    : null,
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              children: [
                ChoiceChip(
                  label: const Text('Semua Bayar'),
                  selected: filter.paymentStatus == null,
                  onSelected: (_) => ref
                      .read(orderFilterProvider.notifier)
                      .setPaymentStatus(null),
                ),
                const SizedBox(width: AppSpacing.sm),
                for (final ps in PaymentStatus.values) ...[
                  ChoiceChip(
                    label: Text(ps.label),
                    selected: filter.paymentStatus == ps,
                    onSelected: (_) => ref
                        .read(orderFilterProvider.notifier)
                        .setPaymentStatus(ps),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                const VerticalDivider(width: AppSpacing.md),
                ChoiceChip(
                  label: const Text('Semua Status'),
                  selected: filter.laundryStatus == null,
                  onSelected: (_) => ref
                      .read(orderFilterProvider.notifier)
                      .setLaundryStatus(null),
                ),
                const SizedBox(width: AppSpacing.sm),
                for (final ls in LaundryStatus.values) ...[
                  ChoiceChip(
                    label: Text(ls.label),
                    selected: filter.laundryStatus == ls,
                    onSelected: (_) => ref
                        .read(orderFilterProvider.notifier)
                        .setLaundryStatus(ls),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: ordersAsync.when(
              loading: () => const AppLoadingState(
                message: 'Memuat daftar pesanan dari SQLite...',
              ),
              error: (err, _) => AppErrorState(
                title: 'Gagal Memuat Pesanan',
                message: '$err',
                onRetry: () => ref.invalidate(ordersListProvider),
              ),
              data: (orders) {
                final hasFilter = filter.searchQuery.trim().isNotEmpty ||
                    filter.laundryStatus != null ||
                    filter.paymentStatus != null;

                if (orders.isEmpty) {
                  return AppEmptyState(
                    icon: Icons.receipt_long_rounded,
                    title: hasFilter
                        ? 'Tidak Ada Pesanan Sesuai Filter'
                        : 'Belum Ada Pesanan Laundry',
                    subtitle: hasFilter
                        ? 'Ubah kata kunci pencarian atau filter status untuk melihat pesanan lain.'
                        : 'Catat transaksi pertama Anda melalui Kasir Transaksi.',
                    actionLabel:
                        hasFilter ? 'Reset Filter' : 'Buka Kasir Transaksi',
                    onAction: hasFilter
                        ? () {
                            _searchController.clear();
                            ref.read(orderFilterProvider.notifier).reset();
                          }
                        : () => context.go(AppRoutes.transactions),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(ordersListProvider);
                    await ref.read(ordersListProvider.future);
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.xs,
                      AppSpacing.lg,
                      88,
                    ),
                    itemCount: orders.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, index) {
                      final order = orders[index];
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () =>
                              context.go('${AppRoutes.orders}/${order.id}'),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.lg),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        order.orderNumber,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      AppFormatters.rupiah(order.totalAmount),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                        color: colorScheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${order.customerNameSnapshot} (${order.customerPhoneSnapshot})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Masuk: ${AppFormatters.dateTime(order.transactionDate)} • Est: ${AppFormatters.dateTime(order.estimatedCompletionAt)}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    LaundryStatusBadge(
                                      status: order.laundryStatus,
                                      compact: true,
                                    ),
                                    PaymentStatusBadge(
                                      status: order.paymentStatus,
                                      compact: true,
                                    ),
                                    SyncStatusBadge(status: order.syncStatus),
                                    if (order.remainingAmount > 0)
                                      Text(
                                        'Sisa: ${AppFormatters.rupiah(order.remainingAmount)}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFB91C1C),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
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
