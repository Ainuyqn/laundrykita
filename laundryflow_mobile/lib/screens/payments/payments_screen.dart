import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/payment_provider.dart';
import '../../providers/session_provider.dart';
import '../../repositories/payment_repository.dart';
import '../../widgets/widgets.dart';
import 'widgets/record_payment_sheet.dart';

/// Halaman 7: Pembayaran & Pelunasan Piutang (Fase 10 — Buku Besar SQLite Append-Only).
class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key});

  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends ConsumerState<PaymentsScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(paymentFilterProvider).searchQuery,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openRecordPayment(OrderModel order) async {
    final result = await RecordPaymentSheet.show(context, order: order);
    if (result != null && mounted) {
      final changeNote = result.changeAmount > 0
          ? ' (Kembalian: ${AppFormatters.rupiah(result.changeAmount)})'
          : '';
      AppSnackBar.showSuccess(
        context,
        'Pembayaran ${AppFormatters.rupiah(result.payment.amount)} untuk ${result.updatedOrder.orderNumber} berhasil disimpan!$changeNote',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(paymentFilterProvider);
    final overviewAsync = ref.watch(paymentOverviewProvider);
    final unpaidAsync = ref.watch(unpaidOrdersProvider);
    final historyAsync = ref.watch(paymentHistoryListProvider);
    final sessionAsync = ref.watch(activeSessionProvider);

    final canManagePayments = sessionAsync.maybeWhen(
      data: (s) => s.user.role.canManagePayments,
      orElse: () => true,
    );

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          // Kartu Ringkasan Piutang & Total Pembayaran Masuk
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.xs,
            ),
            child: overviewAsync.maybeWhen(
              data: (ov) => GridView(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: AppSpacing.sm,
                  crossAxisSpacing: AppSpacing.sm,
                  mainAxisExtent: 124,
                ),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  MetricCard(
                    title: 'Total Piutang',
                    value: AppFormatters.rupiah(ov.totalReceivableAmount),
                    subtitle: '${ov.unpaidOrdersCount} nota belum lunas',
                    icon: Icons.assignment_late_outlined,
                    accentColor: const Color(0xFFB91C1C),
                  ),
                  MetricCard(
                    title: 'Total Diterima',
                    value: AppFormatters.rupiah(ov.totalReceivedAmount),
                    subtitle:
                        'Tunai ${AppFormatters.rupiah(ov.cashAmount)} • Non-tunai ${AppFormatters.rupiah(ov.transferAmount + ov.qrisAmount)}',
                    icon: Icons.payments_rounded,
                    accentColor: const Color(0xFF0F766E),
                  ),
                ],
              ),
              orElse: () => const SizedBox.shrink(),
            ),
          ),

          // Kolom Pencarian Terpadu
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.xs,
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (v) =>
                  ref.read(paymentFilterProvider.notifier).setSearchQuery(v),
              decoration: InputDecoration(
                hintText: 'Cari nomor order (LK-...), nama pelanggan, catatan...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: filter.searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Bersihkan Pencarian',
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(paymentFilterProvider.notifier)
                              .setSearchQuery('');
                        },
                        icon: const Icon(Icons.clear_rounded),
                      )
                    : null,
              ),
            ),
          ),

          const TabBar(
            tabs: [
              Tab(text: 'Tagihan Belum Lunas'),
              Tab(text: 'Riwayat Pembayaran'),
            ],
          ),

          Expanded(
            child: TabBarView(
              children: [
                // TAB 1: Tagihan Belum Lunas (Piutang)
                _UnpaidOrdersTab(
                  filter: filter,
                  unpaidAsync: unpaidAsync,
                  canManagePayments: canManagePayments,
                  onPay: _openRecordPayment,
                ),

                // TAB 2: Riwayat Pembayaran (Buku Besar)
                _PaymentHistoryTab(
                  filter: filter,
                  historyAsync: historyAsync,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UnpaidOrdersTab extends ConsumerWidget {
  const _UnpaidOrdersTab({
    required this.filter,
    required this.unpaidAsync,
    required this.canManagePayments,
    required this.onPay,
  });

  final PaymentFilterState filter;
  final AsyncValue<List<OrderModel>> unpaidAsync;
  final bool canManagePayments;
  final ValueChanged<OrderModel> onPay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            children: [
              ChoiceChip(
                label: const Text('Semua Piutang'),
                selected: filter.unpaidStatusFilter == null,
                onSelected: (_) => ref
                    .read(paymentFilterProvider.notifier)
                    .setUnpaidStatusFilter(null),
              ),
              const SizedBox(width: AppSpacing.sm),
              ChoiceChip(
                label: const Text('Belum Lunas'),
                selected: filter.unpaidStatusFilter == PaymentStatus.unpaid,
                onSelected: (_) => ref
                    .read(paymentFilterProvider.notifier)
                    .setUnpaidStatusFilter(PaymentStatus.unpaid),
              ),
              const SizedBox(width: AppSpacing.sm),
              ChoiceChip(
                label: const Text('Bayar Sebagian'),
                selected: filter.unpaidStatusFilter == PaymentStatus.partial,
                onSelected: (_) => ref
                    .read(paymentFilterProvider.notifier)
                    .setUnpaidStatusFilter(PaymentStatus.partial),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Expanded(
          child: unpaidAsync.when(
            loading: () =>
                const AppLoadingState(message: 'Memuat daftar piutang...'),
            error: (err, _) => AppErrorState(
              title: 'Gagal Memuat Piutang',
              message: '$err',
              onRetry: () => ref.invalidate(unpaidOrdersProvider),
            ),
            data: (orders) {
              if (orders.isEmpty) {
                return AppEmptyState(
                  icon: Icons.verified_outlined,
                  title: 'Tidak Ada Tagihan Belum Lunas',
                  subtitle:
                      'Seluruh pesanan pada filter ini telah dilunasi dengan baik.',
                  actionLabel: 'Lihat Semua Pesanan',
                  onAction: () => context.go(AppRoutes.orders),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(AppSpacing.lg),
                itemCount: orders.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, idx) {
                  final order = orders[idx];
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                order.orderNumber,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              PaymentStatusBadge(
                                status: order.paymentStatus,
                                compact: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${order.customerNameSnapshot} • ${order.customerPhoneSnapshot}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Total: ${AppFormatters.rupiah(order.totalAmount)} • Dibayar: ${AppFormatters.rupiah(order.paidAmount)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Sisa: ${AppFormatters.rupiah(order.remainingAmount)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFB91C1C),
                                ),
                              ),
                              Wrap(
                                spacing: AppSpacing.xs,
                                children: [
                                  TextButton(
                                    onPressed: () => context.go(
                                      '${AppRoutes.orders}/${order.id}',
                                    ),
                                    child: const Text('Detail'),
                                  ),
                                  if (canManagePayments)
                                    FilledButton.icon(
                                      onPressed: () => onPay(order),
                                      icon: const Icon(
                                        Icons.payments_outlined,
                                        size: 17,
                                      ),
                                      label: const Text('Bayar / Lunasi'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PaymentHistoryTab extends ConsumerWidget {
  const _PaymentHistoryTab({
    required this.filter,
    required this.historyAsync,
  });

  final PaymentFilterState filter;
  final AsyncValue<List<PaymentHistoryEntry>> historyAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            children: [
              ChoiceChip(
                label: const Text('Semua Metode'),
                selected: filter.methodFilter == null,
                onSelected: (_) => ref
                    .read(paymentFilterProvider.notifier)
                    .setMethodFilter(null),
              ),
              const SizedBox(width: AppSpacing.sm),
              for (final m in PaymentMethod.values) ...[
                ChoiceChip(
                  label: Text(m.label),
                  selected: filter.methodFilter == m,
                  onSelected: (_) => ref
                      .read(paymentFilterProvider.notifier)
                      .setMethodFilter(m),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Expanded(
          child: historyAsync.when(
            loading: () => const AppLoadingState(
              message: 'Memuat riwayat buku besar pembayaran...',
            ),
            error: (err, _) => AppErrorState(
              title: 'Gagal Memuat Riwayat Pembayaran',
              message: '$err',
              onRetry: () => ref.invalidate(paymentHistoryListProvider),
            ),
            data: (entries) {
              if (entries.isEmpty) {
                return const AppEmptyState(
                  icon: Icons.payments_outlined,
                  title: 'Belum Ada Riwayat Pembayaran',
                  subtitle:
                      'Seluruh pembayaran awal, cicilan sebagian, dan pelunasan tercatat permanen di sini.',
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(AppSpacing.lg),
                itemCount: entries.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, idx) {
                  final item = entries[idx];
                  final p = item.payment;
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () =>
                          context.go('${AppRoutes.orders}/${p.orderId}'),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: 4,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${item.orderNumber} • ${item.customerName}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '+ ${AppFormatters.rupiah(p.amount)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0F766E),
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${p.paymentType.label} via ${p.paymentMethod.label} • Petugas: ${p.receivedByName}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 12.5,
                              ),
                            ),
                            Text(
                              AppFormatters.dateTime(p.paymentDate),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (p.notes != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                'Catatan: ${p.notes!}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
