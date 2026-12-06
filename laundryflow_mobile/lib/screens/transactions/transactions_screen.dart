import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/customer_provider.dart';
import '../../providers/order_provider.dart';
import '../../providers/service_provider.dart';
import '../../providers/session_provider.dart';
import '../../services/order_pricing_calculator.dart';
import '../../widgets/widgets.dart';
import '../customers/widgets/customer_form_sheet.dart';

/// Halaman 2: Kasir Transaksi Laundry (Fase 8 — Kalkulator Otomatis & Penyimpanan Atomik SQLite).
class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  CustomerModel? _selectedCustomer;
  final List<_EditableCartRow> _cartRows = [];

  final _additionalFeeController = TextEditingController(text: '0');
  final _additionalFeeNoteController = TextEditingController();
  final _discountController = TextEditingController(text: '0');
  final _initialPayController = TextEditingController(text: '0');
  final _notesController = TextEditingController();

  DateTime _transactionDate = DateTime.now();
  DateTime? _customEstimatedCompletion;
  PaymentMethod _paymentMethod = PaymentMethod.cash;
  bool _isSubmitting = false;

  @override
  void dispose() {
    for (final row in _cartRows) {
      row.dispose();
    }
    _additionalFeeController.dispose();
    _additionalFeeNoteController.dispose();
    _discountController.dispose();
    _initialPayController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  int _parseInt(TextEditingController c) =>
      int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  List<DraftOrderItemInput> _buildDraftInputs() {
    return _cartRows.map((row) => row.toDraftInput()).toList();
  }

  OrderCalculationResult _currentCalculation() {
    return OrderPricingCalculator.calculateOrder(
      items: _buildDraftInputs(),
      additionalFee: _parseInt(_additionalFeeController),
      discountAmount: _parseInt(_discountController),
      initialPaymentAmount: _parseInt(_initialPayController),
    );
  }

  DateTime _effectiveEstimatedCompletion(OrderCalculationResult calc) {
    return _customEstimatedCompletion ??
        _transactionDate.add(Duration(hours: calc.maxEstimatedHours));
  }

  Future<void> _pickCustomerFromModal() async {
    final customers = await ref.read(customersListProvider.future);
    if (!mounted) return;

    final chosen = await showModalBottomSheet<CustomerModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _CustomerPickerSheet(initialCustomers: customers),
    );

    if (chosen != null && mounted) {
      setState(() => _selectedCustomer = chosen);
    }
  }

  Future<void> _quickAddCustomer() async {
    final created = await CustomerFormSheet.show(context);
    if (created != null && mounted) {
      setState(() => _selectedCustomer = created);
      AppSnackBar.showSuccess(
        context,
        'Pelanggan "${created.name}" dipilih untuk transaksi ini.',
      );
    }
  }

  Future<void> _pickServiceToAdd() async {
    final activeServices = await ref.read(activeServicesProvider.future);
    if (!mounted) return;

    if (activeServices.isEmpty) {
      AppSnackBar.showError(
        context,
        'Tidak ada layanan aktif. Aktifkan layanan di menu Layanan dan Harga.',
      );
      return;
    }

    final chosen = await showModalBottomSheet<ServiceModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _ServicePickerSheet(services: activeServices),
    );

    if (chosen != null && mounted) {
      setState(() {
        _cartRows.add(
          _EditableCartRow(
            service: chosen,
            onChanged: () => setState(() {}),
          ),
        );
      });
    }
  }

  Future<void> _pickEstimatedCompletion(DateTime currentEst) async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: currentEst,
      firstDate: _transactionDate.subtract(const Duration(days: 1)),
      lastDate: _transactionDate.add(const Duration(days: 90)),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(currentEst),
    );
    if (pickedTime == null || !mounted) return;

    setState(() {
      _customEstimatedCompletion = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  void _resetForm() {
    for (final row in _cartRows) {
      row.dispose();
    }
    setState(() {
      _selectedCustomer = null;
      _cartRows.clear();
      _additionalFeeController.text = '0';
      _additionalFeeNoteController.clear();
      _discountController.text = '0';
      _initialPayController.text = '0';
      _notesController.clear();
      _transactionDate = DateTime.now();
      _customEstimatedCompletion = null;
      _paymentMethod = PaymentMethod.cash;
    });
  }

  Future<void> _submitOrder() async {
    if (_isSubmitting) return;
    final calc = _currentCalculation();

    setState(() => _isSubmitting = true);
    try {
      final createdBundle =
          await ref.read(orderControllerProvider).createOrder(
                customer: _selectedCustomer ??
                    (throw const OrderValidationException(
                      'Pilih pelanggan terlebih dahulu sebelum menyimpan transaksi.',
                    )),
                items: _buildDraftInputs(),
                additionalFee: _parseInt(_additionalFeeController),
                additionalFeeNote: _additionalFeeNoteController.text,
                discountAmount: _parseInt(_discountController),
                initialPaymentAmount: _parseInt(_initialPayController),
                paymentMethod: _paymentMethod,
                transactionDate: _transactionDate,
                estimatedCompletionAt: _effectiveEstimatedCompletion(calc),
                notes: _notesController.text,
              );

      if (!mounted) return;
      final orderNo = createdBundle.order.orderNumber;
      final orderId = createdBundle.order.id;
      _resetForm();
      AppSnackBar.showSuccess(
        context,
        'Transaksi $orderNo berhasil disimpan ke database lokal!',
      );
      context.go('${AppRoutes.orders}/$orderId');
    } on OrderValidationException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal menyimpan transaksi: $e');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderPreviewAsync = ref.watch(nextOrderNumberPreviewProvider);
    final sessionAsync = ref.watch(activeSessionProvider);
    final canCreate = sessionAsync.maybeWhen(
      data: (s) => s.user.role.canCreateTransactions,
      orElse: () => true,
    );

    if (!canCreate) {
      return AppEmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'Akses Kasir Dibatasi',
        subtitle:
            'Role Anda hanya diizinkan melihat dan memproses status pengerjaan cucian.',
        actionLabel: 'Buka Proses Laundry',
        onAction: () => context.go(AppRoutes.process),
      );
    }

    final calc = _currentCalculation();
    final estDate = _effectiveEstimatedCompletion(calc);
    final colorScheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        // 1. Nomor Order Otomatis & Tanggal Transaksi
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Nomor Order Otomatis',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      orderPreviewAsync.maybeWhen(
                        data: (no) => no,
                        orElse: () => 'LK-........-0001',
                      ),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colorScheme.primary,
                          ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Tanggal Transaksi',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppFormatters.dateTime(_transactionDate),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 2. Pemilihan Pelanggan (Nama & Nomor HP)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  title: '1. Data Pelanggan',
                  subtitle: 'Pilih pelanggan terdaftar atau tambah pelanggan baru',
                ),
                const SizedBox(height: AppSpacing.md),
                if (_selectedCustomer != null) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.person_rounded, color: colorScheme.primary),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _selectedCustomer!.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'HP: ${_selectedCustomer!.phone}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Ganti Pelanggan',
                          onPressed: _pickCustomerFromModal,
                          icon: const Icon(Icons.swap_horiz_rounded),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _pickCustomerFromModal,
                      icon: const Icon(Icons.search_rounded, size: 18),
                      label: Text(
                        _selectedCustomer == null
                            ? 'Pilih Pelanggan'
                            : 'Ganti Pelanggan',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _quickAddCustomer,
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                      label: const Text('Pelanggan Baru'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 3. Layanan Laundry (Berat kg / Jumlah pcs)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  title: '2. Rincian Layanan Laundry',
                  subtitle: 'Mendukung layanan kiloan (kg) & satuan (pcs)',
                  actionLabel: '+ Tambah Layanan',
                  onAction: _pickServiceToAdd,
                ),
                const SizedBox(height: AppSpacing.md),
                if (_cartRows.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Belum ada layanan dipilih.',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        FilledButton.icon(
                          onPressed: _pickServiceToAdd,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Pilih Layanan'),
                        ),
                      ],
                    ),
                  )
                else
                  Column(
                    children: [
                      for (var i = 0; i < _cartRows.length; i++) ...[
                        if (i > 0) const Divider(height: AppSpacing.xl),
                        _CartItemEditorWidget(
                          row: _cartRows[i],
                          subtotal: calc.itemSubtotals[i],
                          onRemove: () {
                            setState(() {
                              final removed = _cartRows.removeAt(i);
                              removed.dispose();
                            });
                          },
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 4. Biaya Tambahan, Diskon, Estimasi Selesai & Catatan
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  title: '3. Biaya Tambahan, Diskon & Estimasi',
                  subtitle: 'Penyesuaian harga dan target selesai pengerjaan',
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _additionalFeeController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Biaya Layanan Tambahan (Rp)',
                    prefixText: 'Rp ',
                    prefixIcon: Icon(Icons.add_card_rounded),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  controller: _additionalFeeNoteController,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan Biaya Tambahan (Opsional)',
                    hintText: 'Contoh: Antar-Jemput / Parfum Ekstra',
                    prefixIcon: Icon(Icons.local_shipping_outlined),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _discountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Potongan Diskon (Rp)',
                    prefixText: 'Rp ',
                    prefixIcon: Icon(Icons.discount_outlined),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.event_available_rounded,
                    color: colorScheme.primary,
                  ),
                  title: const Text(
                    'Estimasi Selesai',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(AppFormatters.dateTime(estDate)),
                  trailing: OutlinedButton(
                    onPressed: () => _pickEstimatedCompletion(estDate),
                    child: const Text('Ubah'),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  controller: _notesController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Catatan Pesanan (Opsional)',
                    hintText: 'Contoh: Pisahkan pakaian putih, jangan diperas keras',
                    prefixIcon: Icon(Icons.notes_rounded),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 5. Pembayaran Awal & Ringkasan Total Otomatis
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(
                  title: '4. Pembayaran & Ringkasan Biaya',
                  subtitle: 'Mendukung Bayar Nanti, DP/Sebagian, atau Lunas Langsung',
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: const Text('Bayar Nanti (Rp0)'),
                      onPressed: () =>
                          setState(() => _initialPayController.text = '0'),
                    ),
                    ActionChip(
                      label: const Text('DP 50%'),
                      onPressed: () => setState(
                        () => _initialPayController.text =
                            '${(calc.grandTotal / 2).round()}',
                      ),
                    ),
                    ActionChip(
                      label: const Text('Bayar Lunas'),
                      onPressed: () => setState(
                        () => _initialPayController.text = '${calc.grandTotal}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  controller: _initialPayController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Nominal Pembayaran Awal (Rp)',
                    prefixText: 'Rp ',
                    prefixIcon: Icon(Icons.payments_outlined),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<PaymentMethod>(
                  initialValue: _paymentMethod,
                  decoration: const InputDecoration(
                    labelText: 'Metode Pembayaran',
                    prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                  ),
                  items: [
                    for (final m in PaymentMethod.values)
                      DropdownMenuItem(value: m, child: Text(m.label)),
                  ],
                  onChanged: (val) {
                    if (val != null) setState(() => _paymentMethod = val);
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      _SummaryLine(
                        label: 'Total Layanan',
                        value: AppFormatters.rupiah(calc.servicesSubtotal),
                      ),
                      _SummaryLine(
                        label: 'Biaya Tambahan',
                        value: '+ ${AppFormatters.rupiah(calc.additionalFee)}',
                      ),
                      _SummaryLine(
                        label: 'Diskon',
                        value: '- ${AppFormatters.rupiah(calc.discountAmount)}',
                      ),
                      const Divider(height: AppSpacing.lg),
                      _SummaryLine(
                        label: 'Total Biaya Tagihan',
                        value: AppFormatters.rupiah(calc.grandTotal),
                        isBold: true,
                        valueColor: colorScheme.primary,
                      ),
                      _SummaryLine(
                        label: 'Pembayaran Tercatat',
                        value: AppFormatters.rupiah(calc.recordedPaidAmount),
                      ),
                      if (calc.changeAmount > 0)
                        _SummaryLine(
                          label: 'Uang Kembalian',
                          value: AppFormatters.rupiah(calc.changeAmount),
                          valueColor: const Color(0xFF0F766E),
                        ),
                      _SummaryLine(
                        label: 'Sisa Pembayaran',
                        value: AppFormatters.rupiah(calc.remainingAmount),
                        isBold: true,
                        valueColor: calc.remainingAmount > 0
                            ? const Color(0xFFB91C1C)
                            : const Color(0xFF15803D),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Align(
                        alignment: Alignment.centerRight,
                        child: PaymentStatusBadge(status: calc.paymentStatus),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                FilledButton.icon(
                  onPressed: _isSubmitting ? null : _submitOrder,
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_circle_outline_rounded),
                  label: Text(
                    _isSubmitting
                        ? 'Menyimpan Transaksi...'
                        : 'Simpan Transaksi Laundry',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }
}

class _EditableCartRow {
  _EditableCartRow({
    required this.service,
    required this.onChanged,
  }) : weightOrQtyController = TextEditingController(text: '1'),
       garmentCountController = TextEditingController(text: '0');

  final ServiceModel service;
  final VoidCallback onChanged;
  final TextEditingController weightOrQtyController;
  final TextEditingController garmentCountController;

  DraftOrderItemInput toDraftInput() {
    if (service.unitType == ServiceUnitType.kg) {
      final normalized = weightOrQtyController.text.replaceAll(',', '.');
      final w = double.tryParse(normalized) ?? 0.0;
      final garmentPcs = int.tryParse(garmentCountController.text) ?? 0;
      return DraftOrderItemInput(
        service: service,
        weightKg: w,
        quantity: garmentPcs,
      );
    } else {
      final qty = int.tryParse(weightOrQtyController.text) ?? 0;
      return DraftOrderItemInput(
        service: service,
        quantity: qty,
      );
    }
  }

  void dispose() {
    weightOrQtyController.dispose();
    garmentCountController.dispose();
  }
}

class _CartItemEditorWidget extends StatelessWidget {
  const _CartItemEditorWidget({
    required this.row,
    required this.subtotal,
    required this.onRemove,
  });

  final _EditableCartRow row;
  final int subtotal;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isKg = row.service.unitType == ServiceUnitType.kg;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.service.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${AppFormatters.rupiah(row.service.price)} / ${row.service.unitType.shortUnit}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Text(
              AppFormatters.rupiah(subtotal),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: colorScheme.primary,
              ),
            ),
            IconButton(
              tooltip: 'Hapus Layanan Ini',
              onPressed: onRemove,
              icon: Icon(Icons.delete_outline_rounded, color: colorScheme.error),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: row.weightOrQtyController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => row.onChanged(),
                decoration: InputDecoration(
                  labelText: isKg ? 'Berat Cucian (kg) *' : 'Jumlah Barang (pcs) *',
                  suffixText: row.service.unitType.shortUnit,
                ),
              ),
            ),
            if (isKg) ...[
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: TextFormField(
                  controller: row.garmentCountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => row.onChanged(),
                  decoration: const InputDecoration(
                    labelText: 'Jml Potong (Opsional)',
                    suffixText: 'potong',
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({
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
              fontSize: isBold ? 15.5 : 14,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerPickerSheet extends StatefulWidget {
  const _CustomerPickerSheet({required this.initialCustomers});

  final List<CustomerModel> initialCustomers;

  @override
  State<_CustomerPickerSheet> createState() => _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends State<_CustomerPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.initialCustomers.where((c) {
      if (_query.trim().isEmpty) return true;
      final q = _query.toLowerCase();
      return c.name.toLowerCase().contains(q) || c.phone.contains(q);
    }).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.92,
      minChildSize: 0.45,
      builder: (context, scrollController) => Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pilih Pelanggan',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Cari nama atau nomor HP...',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(
                      child: Text('Pelanggan belum terdaftar. Gunakan tombol Pelanggan Baru.'),
                    )
                  : ListView.separated(
                      controller: scrollController,
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, idx) {
                        final c = filtered[idx];
                        return ListTile(
                          leading: const Icon(Icons.person_outline_rounded),
                          title: Text(
                            c.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(c.phone),
                          onTap: () => Navigator.of(context).pop(c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServicePickerSheet extends StatefulWidget {
  const _ServicePickerSheet({required this.services});

  final List<ServiceModel> services;

  @override
  State<_ServicePickerSheet> createState() => _ServicePickerSheetState();
}

class _ServicePickerSheetState extends State<_ServicePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.services.where((s) {
      if (_query.trim().isEmpty) return true;
      return s.name.toLowerCase().contains(_query.toLowerCase());
    }).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.92,
      minChildSize: 0.45,
      builder: (context, scrollController) => Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pilih Layanan Laundry',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Cari layanan kiloan atau satuan...',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, idx) {
                  final s = filtered[idx];
                  return ListTile(
                    leading: Icon(
                      s.unitType == ServiceUnitType.kg
                          ? Icons.scale_outlined
                          : Icons.checkroom_rounded,
                    ),
                    title: Text(
                      s.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${s.category.label} • Estimasi ${s.estimatedHours} jam',
                    ),
                    trailing: Text(
                      '${AppFormatters.rupiah(s.price)}/${s.unitType.shortUnit}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onTap: () => Navigator.of(context).pop(s),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
