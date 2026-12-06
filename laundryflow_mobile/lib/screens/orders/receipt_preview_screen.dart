import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/platform/platform_bridge.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/receipt_pdf_service.dart';
import '../../widgets/widgets.dart';

/// Halaman Pratinjau, Simpan PDF, Bagikan, dan Cetak Nota Laundry Profesional (`/orders/:id/receipt`).
class ReceiptPreviewScreen extends ConsumerStatefulWidget {
  const ReceiptPreviewScreen({
    super.key,
    required this.orderId,
  });

  final String orderId;

  @override
  ConsumerState<ReceiptPreviewScreen> createState() =>
      _ReceiptPreviewScreenState();
}

class _ReceiptPreviewScreenState extends ConsumerState<ReceiptPreviewScreen> {
  ReceiptPaperFormat _paperFormat = ReceiptPaperFormat.roll80mm;
  bool _isBusy = false;

  Future<void> _handleSavePdf(
    OrderDetailBundle bundle,
    BusinessReceiptProfile profile,
  ) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final file = await ReceiptPdfService.saveReceiptPdfToFile(
        bundle: bundle,
        profile: profile,
        format: _paperFormat,
      );
      if (!mounted) return;
      AppSnackBar.showSuccess(
        context,
        'Nota PDF tersimpan: ${file.uri.pathSegments.last}',
      );
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Gagal menyimpan Nota PDF: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleSharePdf(
    OrderDetailBundle bundle,
    BusinessReceiptProfile profile,
  ) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      await ReceiptPdfService.shareReceiptPdf(
        bundle: bundle,
        profile: profile,
        format: _paperFormat,
      );
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Gagal membagikan Nota PDF: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handlePrintPdf(
    OrderDetailBundle bundle,
    BusinessReceiptProfile profile,
  ) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      await ReceiptPdfService.printReceiptPdf(
        bundle: bundle,
        profile: profile,
        format: _paperFormat,
      );
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Gagal membuka pencetakan: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bundleAsync = ref.watch(orderDetailProvider(widget.orderId));
    final profileAsync = ref.watch(businessReceiptProfileProvider);

    return bundleAsync.when(
      loading: () =>
          const AppLoadingState(message: 'Menyiapkan nota laundry...'),
      error: (err, _) => AppErrorState(
        title: 'Gagal Memuat Nota',
        message: '$err',
        onRetry: () => ref.invalidate(orderDetailProvider(widget.orderId)),
      ),
      data: (bundle) {
        if (bundle == null) {
          return AppEmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Nota Tidak Ditemukan',
            subtitle: 'Data pesanan tidak tersedia.',
            actionLabel: 'Daftar Pesanan',
            onAction: () => context.go(AppRoutes.orders),
          );
        }

        return profileAsync.when(
          loading: () =>
              const AppLoadingState(message: 'Memuat identitas usaha...'),
          error: (err, _) => AppErrorState(
            title: 'Gagal Memuat Kop Nota',
            message: '$err',
            onRetry: () => ref.invalidate(businessReceiptProfileProvider),
          ),
          data: (profile) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.xs,
                  ),
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: () =>
                            context.go('${AppRoutes.orders}/${widget.orderId}'),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Detail Pesanan'),
                      ),
                      SegmentedButton<ReceiptPaperFormat>(
                        segments: const [
                          ButtonSegment(
                            value: ReceiptPaperFormat.roll80mm,
                            label: Text('Struk 80mm'),
                          ),
                          ButtonSegment(
                            value: ReceiptPaperFormat.a5,
                            label: Text('Nota A5'),
                          ),
                        ],
                        selected: {_paperFormat},
                        onSelectionChanged: (sel) =>
                            setState(() => _paperFormat = sel.first),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth:
                                _paperFormat == ReceiptPaperFormat.roll80mm
                                    ? 380
                                    : 520,
                          ),
                          child: _VisualReceiptPaperCard(
                            bundle: bundle,
                            profile: profile,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Bar Tombol Aksi Nota (Simpan PDF, Bagikan, Cetak)
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      border: Border(
                        top: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _isBusy
                              ? null
                              : () => _handleSavePdf(bundle, profile),
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Simpan PDF'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _isBusy
                              ? null
                              : () => _handleSharePdf(bundle, profile),
                          icon: const Icon(Icons.share_outlined, size: 18),
                          label: const Text('Bagikan'),
                        ),
                        FilledButton.icon(
                          onPressed: _isBusy
                              ? null
                              : () => _handlePrintPdf(bundle, profile),
                          icon: const Icon(Icons.print_outlined, size: 18),
                          label: const Text('Cetak'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _VisualReceiptPaperCard extends StatelessWidget {
  const _VisualReceiptPaperCard({
    required this.bundle,
    required this.profile,
  });

  final OrderDetailBundle bundle;
  final BusinessReceiptProfile profile;

  @override
  Widget build(BuildContext context) {
    final o = bundle.order;
    final colorScheme = Theme.of(context).colorScheme;
    final customLogoWidget = PlatformBridge.buildOptionalLocalImage(
      profile.logoPath,
      size: 52,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Logo + Nama Usaha + Alamat + Nomor HP
            Center(
              child: customLogoWidget ??
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.local_laundry_service_rounded,
                      color: colorScheme.onPrimary,
                      size: 28,
                    ),
                  ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              profile.businessName,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              profile.businessAddress,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              'Telp/WA: ${profile.businessPhone}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Divider(height: AppSpacing.xl),

            // 2. Nomor Order, Tanggal, Pelanggan, Status Order, Estimasi Selesai
            _ReceiptRow(
              label: 'Nomor Order',
              value: o.orderNumber,
              isBold: true,
            ),
            _ReceiptRow(
              label: 'Tanggal Transaksi',
              value: AppFormatters.dateTime(o.transactionDate),
            ),
            _ReceiptRow(
              label: 'Pelanggan',
              value: '${o.customerNameSnapshot} (${o.customerPhoneSnapshot})',
              isBold: true,
            ),
            _ReceiptRow(
              label: 'Status Order',
              value: o.laundryStatus.label,
            ),
            _ReceiptRow(
              label: 'Estimasi Selesai',
              value: AppFormatters.dateTime(o.estimatedCompletionAt),
              isBold: true,
            ),
            const Divider(height: AppSpacing.xl),

            // 3. Detail Layanan (Berat/Jumlah & Harga)
            Text(
              'DETAIL LAYANAN',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final item in bundle.items) ...[
              Text(
                item.serviceNameSnapshot,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              _ReceiptRow(
                label: item.unitType == ServiceUnitType.kg
                    ? '${AppFormatters.weight(item.weightKg)} × ${AppFormatters.rupiah(item.unitPrice)}/kg'
                    : '${item.quantity} pcs × ${AppFormatters.rupiah(item.unitPrice)}/pcs',
                value: AppFormatters.rupiah(item.subtotal),
              ),
              const SizedBox(height: 4),
            ],
            const Divider(height: AppSpacing.xl),

            // 4. Biaya Tambahan, Diskon, Total, Pembayaran, Sisa Tagihan
            _ReceiptRow(
              label: 'Subtotal Layanan',
              value: AppFormatters.rupiah(o.subtotalAmount),
            ),
            _ReceiptRow(
              label: o.additionalFeeNote != null
                  ? 'Biaya Tambahan (${o.additionalFeeNote})'
                  : 'Biaya Tambahan',
              value: '+ ${AppFormatters.rupiah(o.additionalFee)}',
            ),
            _ReceiptRow(
              label: 'Diskon',
              value: '- ${AppFormatters.rupiah(o.discountAmount)}',
            ),
            const Divider(height: AppSpacing.lg),
            _ReceiptRow(
              label: 'TOTAL TAGIHAN',
              value: AppFormatters.rupiah(o.totalAmount),
              isBold: true,
              valueColor: colorScheme.primary,
            ),
            _ReceiptRow(
              label: 'Pembayaran',
              value: AppFormatters.rupiah(o.paidAmount),
            ),
            _ReceiptRow(
              label: 'Sisa Tagihan',
              value: AppFormatters.rupiah(o.remainingAmount),
              isBold: true,
              valueColor: o.remainingAmount > 0
                  ? const Color(0xFFB91C1C)
                  : const Color(0xFF15803D),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: PaymentStatusBadge(status: o.paymentStatus, compact: true),
            ),

            if (o.notes != null && o.notes!.trim().isNotEmpty) ...[
              const Divider(height: AppSpacing.xl),
              Text(
                'Catatan: ${o.notes!}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],

            const Divider(height: AppSpacing.xl),
            Text(
              profile.receiptFooter,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({
    required this.label,
    required this.value,
    this.isBold = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool isBold;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
