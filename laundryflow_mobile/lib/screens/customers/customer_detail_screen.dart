import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/customer_provider.dart';
import '../../repositories/customer_repository.dart';
import '../../widgets/widgets.dart';
import 'widgets/customer_form_sheet.dart';

/// Halaman Detail Pelanggan lengkap dengan Total Transaksi & Riwayat Pesanan Pelanggan.
class CustomerDetailScreen extends ConsumerWidget {
  const CustomerDetailScreen({
    super.key,
    required this.customerId,
  });

  final String customerId;

  Future<void> _handleEdit(
    BuildContext context,
    CustomerModel customer,
  ) async {
    final updated = await CustomerFormSheet.show(
      context,
      existingCustomer: customer,
    );
    if (updated != null && context.mounted) {
      AppSnackBar.showSuccess(
        context,
        'Data pelanggan "${updated.name}" berhasil diperbarui.',
      );
    }
  }

  Future<void> _handleDelete(
    BuildContext context,
    WidgetRef ref,
    CustomerModel customer,
  ) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Hapus Pelanggan?',
      message:
          'Apakah Anda yakin ingin menghapus "${customer.name}"? Pelanggan yang sudah memiliki riwayat pesanan tidak dapat dihapus.',
      confirmLabel: 'Hapus',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;

    try {
      await ref.read(customerControllerProvider).delete(customer.id);
      if (!context.mounted) return;
      AppSnackBar.showSuccess(
        context,
        'Pelanggan "${customer.name}" berhasil dihapus.',
      );
      context.go(AppRoutes.customers);
    } on CustomerValidationException catch (e) {
      if (!context.mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!context.mounted) return;
      AppSnackBar.showError(context, 'Gagal menghapus pelanggan: $e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(customerDetailProvider(customerId));
    final colorScheme = Theme.of(context).colorScheme;

    return detailAsync.when(
      loading: () => const AppLoadingState(
        message: 'Memuat detail & riwayat pelanggan...',
      ),
      error: (err, _) => AppErrorState(
        title: 'Gagal Memuat Detail Pelanggan',
        message: '$err',
        onRetry: () => ref.invalidate(customerDetailProvider(customerId)),
      ),
      data: (bundle) {
        if (bundle == null) {
          return AppEmptyState(
            icon: Icons.person_off_outlined,
            title: 'Pelanggan Tidak Ditemukan',
            subtitle: 'Data pelanggan mungkin telah dihapus.',
            actionLabel: 'Kembali ke Daftar Pelanggan',
            onAction: () => context.go(AppRoutes.customers),
          );
        }

        final customer = bundle.customer;
        final orders = bundle.orders;
        final initial = customer.name.trim().isNotEmpty
            ? customer.name.trim()[0].toUpperCase()
            : '?';

        return ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => context.go(AppRoutes.customers),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Daftar Pelanggan'),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Edit Pelanggan',
                  onPressed: () => _handleEdit(context, customer),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: 'Hapus Pelanggan',
                  onPressed: () => _handleDelete(context, ref, customer),
                  icon: Icon(Icons.delete_outline_rounded, color: colorScheme.error),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: colorScheme.primaryContainer,
                          child: Text(
                            initial,
                            style: TextStyle(
                              color: colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w800,
                              fontSize: 20,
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
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(
                                    Icons.phone_outlined,
                                    size: 15,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    customer.phone,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              SyncStatusBadge(status: customer.syncStatus),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (customer.address != null || customer.notes != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      const Divider(height: 1),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (customer.address != null) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 18,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(customer.address!)),
                        ],
                      ),
                    ],
                    if (customer.notes != null) ...[
                      if (customer.address != null)
                        const SizedBox(height: AppSpacing.sm),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.sticky_note_2_outlined,
                            size: 18,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Catatan: ${customer.notes!}',
                              style: const TextStyle(fontStyle: FontStyle.italic),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => context.go(AppRoutes.transactions),
                        icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                        label: const Text('Buat Transaksi untuk Pelanggan Ini'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            GridView(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: AppSpacing.md,
                crossAxisSpacing: AppSpacing.md,
                mainAxisExtent: 124,
              ),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                MetricCard(
                  title: 'Total Pesanan',
                  value: '${customer.totalOrdersCount} Order',
                  subtitle: 'Sejak ${AppFormatters.dateOnly(customer.createdAt)}',
                  icon: Icons.receipt_long_rounded,
                ),
                MetricCard(
                  title: 'Total Nilai Transaksi',
                  value: AppFormatters.rupiah(customer.totalTransactionsAmount),
                  subtitle: 'Akumulasi belanja',
                  icon: Icons.payments_outlined,
                  accentColor: const Color(0xFF0F766E),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            SectionHeader(
              title: 'Riwayat Pesanan Pelanggan',
              subtitle: '${orders.length} transaksi tercatat di database lokal',
            ),
            const SizedBox(height: AppSpacing.md),
            if (orders.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: AppEmptyState(
                    icon: Icons.inbox_outlined,
                    title: 'Belum Ada Riwayat Pesanan',
                    subtitle:
                        'Pelanggan ini belum memiliki catatan transaksi laundry.',
                    actionLabel: 'Buat Transaksi Baru',
                    onAction: () => context.go(AppRoutes.transactions),
                  ),
                ),
              )
            else
              Column(
                children: [
                  for (final order in orders) ...[
                    Card(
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
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  order.orderNumber,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  AppFormatters.rupiah(order.totalAmount),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              AppFormatters.dateTime(order.transactionDate),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: 6,
                              children: [
                                LaundryStatusBadge(
                                  status: order.laundryStatus,
                                  compact: true,
                                ),
                                PaymentStatusBadge(
                                  status: order.paymentStatus,
                                  compact: true,
                                ),
                              ],
                            ),
                          ],
                        ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ],
              ),
          ],
        );
      },
    );
  }
}
