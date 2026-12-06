import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/process_provider.dart';
import '../../widgets/widgets.dart';
import 'widgets/update_status_sheet.dart';

/// Halaman 6: Papan Operasional Proses Laundry (Fase 9 — 9 Tahapan Workflow, Filter Status, & Update Cepat).
class LaundryProcessScreen extends ConsumerStatefulWidget {
  const LaundryProcessScreen({super.key});

  @override
  ConsumerState<LaundryProcessScreen> createState() =>
      _LaundryProcessScreenState();
}

class _LaundryProcessScreenState extends ConsumerState<LaundryProcessScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(processFilterProvider).searchQuery,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openUpdateStatus(OrderModel order) async {
    final updated = await UpdateStatusSheet.show(context, order: order);
    if (updated != null && mounted) {
      AppSnackBar.showSuccess(
        context,
        'Status ${updated.order.orderNumber} diperbarui ke "${updated.order.laundryStatus.label}".',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(processFilterProvider);
    final ordersAsync = ref.watch(workshopOrdersProvider);
    final countsAsync = ref.watch(laundryStatusCountsProvider);

    final counts = countsAsync.maybeWhen(
      data: (c) => c,
      orElse: () => <LaundryStatus, int>{},
    );

    return Column(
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
                ref.read(processFilterProvider.notifier).setSearchQuery(v),
            decoration: InputDecoration(
              hintText: 'Cari nomor order (LK-...), nama, atau HP pelanggan...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: filter.searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Bersihkan Pencarian',
                      onPressed: () {
                        _searchController.clear();
                        ref
                            .read(processFilterProvider.notifier)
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
                label: const Text('Aktif Workshop'),
                selected: filter.selectedStatus == null,
                onSelected: (_) => ref
                    .read(processFilterProvider.notifier)
                    .setSelectedStatus(null),
              ),
              const SizedBox(width: AppSpacing.sm),
              for (final st in LaundryStatus.values) ...[
                ChoiceChip(
                  label: Text(
                    counts.containsKey(st)
                        ? '${st.label} (${counts[st]})'
                        : st.label,
                  ),
                  selected: filter.selectedStatus == st,
                  onSelected: (_) => ref
                      .read(processFilterProvider.notifier)
                      .setSelectedStatus(st),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              if (filter.selectedStatus == null)
                FilterChip(
                  label: const Text('Sertakan Selesai'),
                  selected: filter.includeCompleted,
                  onSelected: (val) => ref
                      .read(processFilterProvider.notifier)
                      .setIncludeCompleted(val),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Expanded(
          child: ordersAsync.when(
            loading: () => const AppLoadingState(
              message: 'Memuat antrean pengerjaan laundry...',
            ),
            error: (err, _) => AppErrorState(
              title: 'Gagal Memuat Antrean Proses',
              message: '$err',
              onRetry: () => ref.invalidate(workshopOrdersProvider),
            ),
            data: (orders) {
              final hasFilter = filter.searchQuery.trim().isNotEmpty ||
                  filter.selectedStatus != null ||
                  filter.includeCompleted;

              if (orders.isEmpty) {
                return AppEmptyState(
                  icon: Icons.autorenew_rounded,
                  title: hasFilter
                      ? 'Tidak Ada Pesanan pada Tahap Ini'
                      : 'Antrean Workshop Kosong',
                  subtitle: hasFilter
                      ? 'Ubah filter tahapan proses atau kata kunci pencarian untuk melihat cucian lain.'
                      : 'Belum ada cucian aktif yang menunggu diproses.',
                  actionLabel:
                      hasFilter ? 'Reset Filter' : 'Buat Transaksi Baru',
                  onAction: hasFilter
                      ? () {
                          _searchController.clear();
                          ref.read(processFilterProvider.notifier).reset();
                        }
                      : () => context.go(AppRoutes.transactions),
                );
              }

              return RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(workshopOrdersProvider);
                  ref.invalidate(laundryStatusCountsProvider);
                  await ref.read(workshopOrdersProvider.future);
                },
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.xs,
                    AppSpacing.lg,
                    AppSpacing.xxl,
                  ),
                  itemCount: orders.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, index) {
                    final order = orders[index];
                    return _WorkshopOrderCard(
                      order: order,
                      onOpenDetail: () =>
                          context.go('${AppRoutes.orders}/${order.id}'),
                      onUpdateStatus: () => _openUpdateStatus(order),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _WorkshopOrderCard extends StatelessWidget {
  const _WorkshopOrderCard({
    required this.order,
    required this.onOpenDetail,
    required this.onUpdateStatus,
  });

  final OrderModel order;
  final VoidCallback onOpenDetail;
  final VoidCallback onUpdateStatus;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isOverdue = order.laundryStatus.stepOrder <
            LaundryStatus.readyForPickup.stepOrder &&
        order.estimatedCompletionAt.isBefore(DateTime.now());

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
                    fontSize: 15.5,
                  ),
                ),
                LaundryStatusBadge(status: order.laundryStatus),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${order.customerNameSnapshot} • ${order.customerPhoneSnapshot}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 3),
            Text(
              'Target Selesai: ${AppFormatters.dateTime(order.estimatedCompletionAt)}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isOverdue ? FontWeight.w700 : FontWeight.w500,
                color: isOverdue
                    ? const Color(0xFFB91C1C)
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            if (order.notes != null) ...[
              const SizedBox(height: 4),
              Text(
                'Catatan: ${order.notes!}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PaymentStatusBadge(status: order.paymentStatus, compact: true),
                Wrap(
                  spacing: AppSpacing.xs,
                  children: [
                    TextButton(
                      onPressed: onOpenDetail,
                      child: const Text('Detail'),
                    ),
                    if (order.laundryStatus != LaundryStatus.completed)
                      FilledButton.tonalIcon(
                        onPressed: onUpdateStatus,
                        icon: const Icon(
                          Icons.published_with_changes_rounded,
                          size: 17,
                        ),
                        label: const Text('Update Status'),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
