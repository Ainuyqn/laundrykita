import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/models.dart';
import '../../../providers/payment_provider.dart';
import '../../../repositories/payment_repository.dart';
import '../../../widgets/widgets.dart';

/// Modal Bottom Sheet untuk mencatat Pembayaran Baru (DP, Cicilan Sebagian, atau Pelunasan).
class RecordPaymentSheet extends ConsumerStatefulWidget {
  const RecordPaymentSheet({
    super.key,
    required this.order,
  });

  final OrderModel order;

  static Future<RecordedPaymentResult?> show(
    BuildContext context, {
    required OrderModel order,
  }) {
    return showModalBottomSheet<RecordedPaymentResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => RecordPaymentSheet(order: order),
    );
  }

  @override
  ConsumerState<RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends ConsumerState<RecordPaymentSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  final _notesController = TextEditingController();
  PaymentMethod _selectedMethod = PaymentMethod.cash;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: '${widget.order.remainingAmount}',
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  int get _tendered =>
      int.tryParse(_amountController.text.replaceAll(RegExp(r'[^0-9]'), '')) ??
      0;

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _isSaving) return;

    setState(() => _isSaving = true);
    try {
      final result = await ref.read(paymentControllerProvider).recordPayment(
            orderId: widget.order.id,
            customerId: widget.order.customerId,
            tenderedAmount: _tendered,
            paymentMethod: _selectedMethod,
            notes: _notesController.text,
          );
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } on PaymentValidationException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal mencatat pembayaran: $e');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final colorScheme = Theme.of(context).colorScheme;
    final rem = widget.order.remainingAmount;
    final recorded = math.min(_tendered, rem);
    final change = math.max(0, _tendered - rem);
    final afterRemaining = math.max(0, rem - recorded);
    final afterStatus = PaymentStatus.fromAmounts(
      totalAmount: widget.order.totalAmount,
      paidAmount: widget.order.paidAmount + recorded,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.xl + bottomInset,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Terima Pembayaran / Pelunasan',
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${widget.order.orderNumber} • ${widget.order.customerNameSnapshot}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed:
                        _isSaving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    _RowInfo(
                      label: 'Total Tagihan',
                      value: AppFormatters.rupiah(widget.order.totalAmount),
                    ),
                    _RowInfo(
                      label: 'Sudah Dibayar',
                      value: AppFormatters.rupiah(widget.order.paidAmount),
                    ),
                    _RowInfo(
                      label: 'Sisa Tagihan Saat Ini',
                      value: AppFormatters.rupiah(rem),
                      isBold: true,
                      color: const Color(0xFFB91C1C),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text('Separuh Sisa (50%)'),
                    onPressed: () => setState(
                      () => _amountController.text = '${(rem / 2).round()}',
                    ),
                  ),
                  ActionChip(
                    label: const Text('Lunasi Penuh'),
                    onPressed: () =>
                        setState(() => _amountController.text = '$rem'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Nominal Uang Diterima (Rp) *',
                  prefixText: 'Rp ',
                  prefixIcon: Icon(Icons.payments_outlined),
                ),
                validator: (val) {
                  final v = int.tryParse(val ?? '') ?? 0;
                  if (v <= 0) {
                    return 'Masukkan nominal pembayaran lebih dari Rp0';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Metode Pembayaran',
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: AppSpacing.xs),
              SegmentedButton<PaymentMethod>(
                segments: const [
                  ButtonSegment(
                    value: PaymentMethod.cash,
                    icon: Icon(Icons.money_rounded),
                    label: Text('Tunai'),
                  ),
                  ButtonSegment(
                    value: PaymentMethod.transfer,
                    icon: Icon(Icons.account_balance_outlined),
                    label: Text('Transfer'),
                  ),
                  ButtonSegment(
                    value: PaymentMethod.qris,
                    icon: Icon(Icons.qr_code_2_rounded),
                    label: Text('QRIS'),
                  ),
                ],
                selected: {_selectedMethod},
                onSelectionChanged: (sel) =>
                    setState(() => _selectedMethod = sel.first),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _notesController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Catatan Pembayaran (Opsional)',
                  hintText: 'Contoh: Pelunasan saat ambil cucian',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    change > 0
                        ? 'Kembalian: ${AppFormatters.rupiah(change)}'
                        : 'Sisa setelah bayar: ${AppFormatters.rupiah(afterRemaining)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: change > 0
                          ? const Color(0xFF0F766E)
                          : colorScheme.onSurface,
                    ),
                  ),
                  PaymentStatusBadge(status: afterStatus, compact: true),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: _isSaving ? null : _submit,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_circle_outline_rounded),
                label: Text(
                  _isSaving
                      ? 'Menyimpan...'
                      : 'Simpan Pembayaran (${AppFormatters.rupiah(recorded)})',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RowInfo extends StatelessWidget {
  const _RowInfo({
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
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(label)),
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
