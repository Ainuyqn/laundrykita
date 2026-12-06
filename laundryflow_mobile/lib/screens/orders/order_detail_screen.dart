import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/order_provider.dart';
import '../../providers/session_provider.dart';
import '../../services/order_pricing_calculator.dart';
import '../../widgets/widgets.dart';
import '../payments/widgets/record_payment_sheet.dart';
import '../process/widgets/update_status_sheet.dart';

/// Halaman Detail Pesanan Laundry (`/orders/:id`) beserta Rincian Layanan,
/// Ringkasan Tagihan, Riwayat Pembayaran, dan Riwayat Tahapan Proses.
class OrderDetailScreen extends ConsumerWidget {
  const OrderDetailScreen({
    super.key,
    required this.orderId,
  });

  final String orderId;

  Future<void> _showEditOrderDialog(
    BuildContext context,
    WidgetRef ref,
    OrderModel order,
  ) async {
    final addFeeCtrl = TextEditingController(text: '${order.additionalFee}');
    final addNoteCtrl =
        TextEditingController(text: order.additionalFeeNote ?? '');
    final discCtrl = TextEditingController(text: '${order.discountAmount}');
    final notesCtrl = TextEditingController(text: order.notes ?? '');

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        final inset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.xl + inset,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit Biaya & Catatan Pesanan',
                  style: Theme.of(sheetCtx)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Riwayat pembayaran yang sudah tercatat tetap aman dan tidak akan dihapus.',
                  style: Theme.of(sheetCtx).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  controller: addFeeCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Biaya Tambahan (Rp)',
                    prefixText: 'Rp ',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  controller: addNoteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan Biaya Tambahan',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: discCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Diskon (Rp)',
                    prefixText: 'Rp ',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Catatan Pesanan',
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                FilledButton.icon(
                  onPressed: () async {
                    try {
                      await ref
                          .read(orderControllerProvider)
                          .updateOrderDetails(
                            orderId: order.id,
                            customerId: order.customerId,
                            additionalFee: int.tryParse(addFeeCtrl.text) ?? 0,
                            additionalFeeNote: addNoteCtrl.text,
                            discountAmount: int.tryParse(discCtrl.text) ?? 0,
                            estimatedCompletionAt: order.estimatedCompletionAt,
                            notes: notesCtrl.text,
                          );
                      if (sheetCtx.mounted) {
                        Navigator.of(sheetCtx).pop(true);
                      }
                    } on OrderValidationException catch (e) {
                      if (sheetCtx.mounted) {
                        AppSnackBar.showError(sheetCtx, e.message);
                      }
                    }
                  },
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Simpan Perubahan'),
                ),
              ],
            ),
          ),
        );
      },
    );

    addFeeCtrl.dispose();
    addNoteCtrl.dispose();
    discCtrl.dispose();
    notesCtrl.dispose();

    if (saved == true && context.mounted) {
      AppSnackBar.showSuccess(context, 'Rincian pesanan berhasil diperbarui.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bundleAsync = ref.watch(orderDetailProvider(orderId));
    final sessionAsync = ref.watch(activeSessionProvider);
    final canManagePayments = sessionAsync.maybeWhen(
      data: (s) => s.user.role.canManagePayments,
      orElse: () => true,
    );
    final colorScheme = Theme.of(context).colorScheme;

    return bundleAsync.when(
      loading: () => const AppLoadingState(
        message: 'Memuat detail pesanan laundry...',
      ),
      error: (err, _) => AppErrorState(
        title: 'Gagal Memuat Pesanan',
        message: '$err',
        onRetry: () => ref.invalidate(orderDetailProvider(orderId)),
      ),
      data: (bundle) {
        if (bundle == null) {
          return AppEmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Pesanan Tidak Ditemukan',
            subtitle: 'Data pesanan tidak tersedia di database lokal.',
            actionLabel: 'Daftar Pesanan',
            onAction: () => context.go(AppRoutes.orders),
          );
        }

        final order = bundle.order;
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => context.go(AppRoutes.orders),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Daftar Pesanan'),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          context.go('${AppRoutes.orders}/${order.id}/receipt'),
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: const Text('Nota PDF'),
                    ),
                    IconButton(
                      tooltip: 'Edit Biaya / Catatan',
                      onPressed: () => _showEditOrderDialog(context, ref, order),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),

            // 1. Kartu Header Order
            Card(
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
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        SyncStatusBadge(status: order.syncStatus),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: 6,
                      children: [
                        LaundryStatusBadge(status: order.laundryStatus),
                        PaymentStatusBadge(status: order.paymentStatus),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const Divider(height: 1),
                    const SizedBox(height: AppSpacing.md),
                    InkWell(
                      onTap: () =>
                          context.go('${AppRoutes.customers}/${order.customerId}'),
                      child: Row(
                        children: [
                          Icon(Icons.person_outline_rounded, color: colorScheme.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${order.customerNameSnapshot} • ${order.customerPhoneSnapshot}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 18),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Tanggal Masuk: ${AppFormatters.dateTime(order.transactionDate)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      'Estimasi Selesai: ${AppFormatters.dateTime(order.estimatedCompletionAt)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      'Petugas Kasir: ${order.createdByName}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (order.notes != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Catatan: ${order.notes!}',
                        style: const TextStyle(fontStyle: FontStyle.italic),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            // 2. Rincian Layanan & Kalkulasi Harga
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader(title: 'Rincian Layanan & Biaya'),
                    const SizedBox(height: AppSpacing.md),
                    for (final item in bundle.items) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.serviceNameSnapshot,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  item.unitType == ServiceUnitType.kg
                                      ? '${AppFormatters.weight(item.weightKg)} × ${AppFormatters.rupiah(item.unitPrice)}/kg${item.quantity > 0 ? ' (${item.quantity} potong)' : ''}'
                                      : '${item.quantity} pcs × ${AppFormatters.rupiah(item.unitPrice)}/pcs',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Text(
                            AppFormatters.rupiah(item.subtotal),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    const Divider(height: AppSpacing.lg),
                    _DetailPriceRow(
                      label: 'Total Layanan',
                      value: AppFormatters.rupiah(order.subtotalAmount),
                    ),
                    _DetailPriceRow(
                      label: order.additionalFeeNote != null
                          ? 'Biaya Tambahan (${order.additionalFeeNote})'
                          : 'Biaya Tambahan',
                      value: '+ ${AppFormatters.rupiah(order.additionalFee)}',
                    ),
                    _DetailPriceRow(
                      label: 'Diskon',
                      value: '- ${AppFormatters.rupiah(order.discountAmount)}',
                    ),
                    const Divider(height: AppSpacing.lg),
                    _DetailPriceRow(
                      label: 'Total Tagihan',
                      value: AppFormatters.rupiah(order.totalAmount),
                      isBold: true,
                      color: colorScheme.primary,
                    ),
                    _DetailPriceRow(
                      label: 'Total Dibayar',
                      value: AppFormatters.rupiah(order.paidAmount),
                    ),
                    _DetailPriceRow(
                      label: 'Sisa Pembayaran',
                      value: AppFormatters.rupiah(order.remainingAmount),
                      isBold: true,
                      color: order.remainingAmount > 0
                          ? const Color(0xFFB91C1C)
                          : const Color(0xFF15803D),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            // 3. Riwayat Pembayaran (Buku Besar Append-Only)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeader(
                      title: 'Riwayat Pembayaran (${bundle.payments.length})',
                      subtitle: 'Tercatat permanen di buku besar pembayaran',
                      actionLabel:
                          (order.remainingAmount > 0 && canManagePayments)
                              ? 'Bayar / Lunasi'
                              : null,
                      onAction: (order.remainingAmount > 0 && canManagePayments)
                          ? () async {
                              final res = await RecordPaymentSheet.show(
                                context,
                                order: order,
                              );
                              if (res != null && context.mounted) {
                                AppSnackBar.showSuccess(
                                  context,
                                  'Pembayaran ${AppFormatters.rupiah(res.payment.amount)} berhasil dicatat!',
                                );
                              }
                            }
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (bundle.payments.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('Belum ada pembayaran tercatat.'),
                      )
                    else
                      for (final p in bundle.payments)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.payments_outlined),
                          title: Text(
                            '${p.paymentType.label} • ${p.paymentMethod.label}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${AppFormatters.dateTime(p.paymentDate)} • Oleh ${p.receivedByName}',
                          ),
                          trailing: Text(
                            AppFormatters.rupiah(p.amount),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            // 4. Riwayat Status Pengerjaan
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeader(
                      title: 'Riwayat Proses Laundry (${bundle.statusHistories.length})',
                      subtitle: 'Jejak waktu & petugas setiap tahapan',
                      actionLabel: order.laundryStatus != LaundryStatus.completed
                          ? 'Update Status'
                          : null,
                      onAction: order.laundryStatus != LaundryStatus.completed
                          ? () async {
                              final res = await UpdateStatusSheet.show(
                                context,
                                order: order,
                              );
                              if (res != null && context.mounted) {
                                AppSnackBar.showSuccess(
                                  context,
                                  'Status diperbarui ke "${res.order.laundryStatus.label}".',
                                );
                              }
                            }
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    for (final h in bundle.statusHistories)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.check_circle_outline_rounded),
                        title: Text(
                          h.previousStatus != null
                              ? '${h.previousStatus!.label} → ${h.newStatus.label}'
                              : h.newStatus.label,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${AppFormatters.dateTime(h.changedAt)} • Oleh ${h.changedByName}'
                          '${h.notes != null ? '\n${h.notes}' : ''}',
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
          ],
        );
      },
    );
  }
}

class _DetailPriceRow extends StatelessWidget {
  const _DetailPriceRow({
    required this.label,
    required this.value,
    this.isBold = false,
    this.color,
  });

  final String label;
  final String value;
  final bool isBold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: isBold ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
