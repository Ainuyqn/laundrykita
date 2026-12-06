import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/models.dart';
import '../../../providers/order_provider.dart';
import '../../../providers/process_provider.dart';
import '../../../providers/session_provider.dart';
import '../../../repositories/order_repository.dart';
import '../../../services/order_pricing_calculator.dart';
import '../../../widgets/widgets.dart';

/// Modal Bottom Sheet untuk memperbarui tahapan Proses Laundry beserta catatan & pencatatan petugas.
class UpdateStatusSheet extends ConsumerStatefulWidget {
  const UpdateStatusSheet({
    super.key,
    required this.order,
  });

  final OrderModel order;

  static Future<OrderDetailBundle?> show(
    BuildContext context, {
    required OrderModel order,
  }) {
    return showModalBottomSheet<OrderDetailBundle>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => UpdateStatusSheet(order: order),
    );
  }

  @override
  ConsumerState<UpdateStatusSheet> createState() => _UpdateStatusSheetState();
}

class _UpdateStatusSheetState extends ConsumerState<UpdateStatusSheet> {
  final _notesController = TextEditingController();
  LaundryStatus? _selectedTarget;
  bool _isSaving = false;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submit(LaundryStatus target) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final updated = await ref
          .read(orderControllerProvider)
          .updateLaundryStatus(
            orderId: widget.order.id,
            customerId: widget.order.customerId,
            newStatus: target,
            notes: _notesController.text,
          );
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } on OrderValidationException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal memperbarui status: $e');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strictAsync = ref.watch(strictStatusTransitionProvider);
    final sessionAsync = ref.watch(activeSessionProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    final strict = strictAsync.maybeWhen(data: (v) => v, orElse: () => false);
    final role = sessionAsync.maybeWhen(
      data: (s) => s.user.role,
      orElse: () => UserRole.owner,
    );
    final staffName = sessionAsync.maybeWhen(
      data: (s) => s.user.name,
      orElse: () => 'Petugas',
    );

    final allowed = OrderRepository.getAllowedNextStatuses(
      widget.order.laundryStatus,
      strictSequential: strict,
      role: role,
    );

    final effectiveSelected =
        (_selectedTarget != null && allowed.contains(_selectedTarget))
            ? _selectedTarget
            : (allowed.isNotEmpty ? allowed.first : null);

    final showUnpaidReminder = effectiveSelected != null &&
        (effectiveSelected == LaundryStatus.pickedUp ||
            effectiveSelected == LaundryStatus.completed) &&
        widget.order.remainingAmount > 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.xl + bottomInset,
      ),
      child: SingleChildScrollView(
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
                        'Update Status Pengerjaan',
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
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Status Saat Ini:',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                LaundryStatusBadge(status: widget.order.laundryStatus),
                PaymentStatusBadge(status: widget.order.paymentStatus),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (allowed.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Text(
                  'Pesanan ini sudah berstatus Selesai atau tidak memiliki transisi lanjutan untuk role Anda.',
                ),
              )
            else ...[
              Text(
                strict
                    ? 'Pilih Tahap Berikutnya (Mode Berurutan Ketat):'
                    : 'Pilih Tahapan Proses Baru:',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final target in allowed)
                    ChoiceChip(
                      label: Text('${target.stepOrder}. ${target.label}'),
                      selected: effectiveSelected == target,
                      onSelected: (_) => setState(() => _selectedTarget = target),
                    ),
                ],
              ),
              if (showUnpaidReminder) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Pengingat: Pesanan masih memiliki sisa tagihan ${AppFormatters.rupiah(widget.order.remainingAmount)}. Status pembayaran tetap tercatat terpisah.',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _notesController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Catatan Perubahan Status (Opsional)',
                  hintText: 'Contoh: Sudah dicuci bersih, lanjut pengeringan',
                  prefixIcon: Icon(Icons.edit_note_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Dicatat oleh petugas: $staffName',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: (_isSaving || effectiveSelected == null)
                    ? null
                    : () => _submit(effectiveSelected),
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.published_with_changes_rounded),
                label: Text(
                  _isSaving
                      ? 'Menyimpan...'
                      : 'Simpan ke "${effectiveSelected?.label ?? ''}"',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
