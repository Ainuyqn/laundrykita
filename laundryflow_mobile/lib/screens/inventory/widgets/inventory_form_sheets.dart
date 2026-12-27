import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../models/models.dart';
import '../../../providers/inventory_provider.dart';
import '../../../repositories/inventory_repository.dart';
import '../../../widgets/widgets.dart';

/// Modal Bottom Sheet untuk Tambah & Edit Master Stok Bahan (Deterjen, Pewangi, dll.).
class InventoryItemFormSheet extends ConsumerStatefulWidget {
  const InventoryItemFormSheet({
    super.key,
    this.existingItem,
  });

  final InventoryItemModel? existingItem;

  static Future<InventoryItemModel?> show(
    BuildContext context, {
    InventoryItemModel? existingItem,
  }) {
    return showModalBottomSheet<InventoryItemModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => InventoryItemFormSheet(existingItem: existingItem),
    );
  }

  @override
  ConsumerState<InventoryItemFormSheet> createState() =>
      _InventoryItemFormSheetState();
}

class _InventoryItemFormSheetState
    extends ConsumerState<InventoryItemFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _initialStockController;
  late final TextEditingController _minStockController;
  late final TextEditingController _unitCostController;
  late final TextEditingController _notesController;

  late InventoryCategory _selectedCategory;
  late InventoryUnit _selectedUnit;
  bool _isSaving = false;

  bool get _isEditMode => widget.existingItem != null;

  @override
  void initState() {
    super.initState();
    final item = widget.existingItem;
    _nameController = TextEditingController(text: item?.name ?? '');
    _initialStockController = TextEditingController(text: '0');
    _minStockController = TextEditingController(
      text: item != null ? item.formattedMinStock : '3',
    );
    _unitCostController = TextEditingController(
      text: item != null ? '${item.unitCost}' : '20000',
    );
    _notesController = TextEditingController(text: item?.notes ?? '');
    _selectedCategory = item?.category ?? InventoryCategory.deterjen;
    _selectedUnit = item?.unit ?? InventoryUnit.liter;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _initialStockController.dispose();
    _minStockController.dispose();
    _unitCostController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  static double? _parseDecimal(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return double.tryParse(raw.trim().replaceAll(',', '.'));
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _isSaving) return;

    final minStock = _parseDecimal(_minStockController.text) ?? 0;
    final initialStock = _parseDecimal(_initialStockController.text) ?? 0;
    final unitCost = int.tryParse(_unitCostController.text.trim()) ?? 0;

    setState(() => _isSaving = true);
    try {
      final controller = ref.read(inventoryControllerProvider);
      final InventoryItemModel saved;
      if (_isEditMode) {
        saved = await controller.updateItem(
          itemId: widget.existingItem!.id,
          name: _nameController.text,
          category: _selectedCategory,
          unit: _selectedUnit,
          minStock: minStock,
          unitCost: unitCost,
          notes: _notesController.text,
        );
      } else {
        saved = await controller.createItem(
          name: _nameController.text,
          category: _selectedCategory,
          unit: _selectedUnit,
          initialStock: initialStock,
          minStock: minStock,
          unitCost: unitCost,
          notes: _notesController.text,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on InventoryValidationException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal menyimpan bahan: $e');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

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
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _isEditMode ? 'Edit Master Bahan' : 'Tambah Bahan Baru',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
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
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Nama Bahan Laundry *',
                  hintText: 'Contoh: Deterjen Cair Ultra / Pewangi Ocean',
                  prefixIcon: Icon(Icons.inventory_2_outlined),
                ),
                validator: (val) {
                  final trimmed = (val ?? '').trim();
                  if (trimmed.length < 2) {
                    return 'Nama bahan minimal 2 karakter';
                  }
                  if (trimmed.length > 80) {
                    return 'Nama bahan maksimal 80 karakter';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<InventoryCategory>(
                initialValue: _selectedCategory,
                decoration: const InputDecoration(
                  labelText: 'Kategori Bahan',
                  prefixIcon: Icon(Icons.category_outlined),
                ),
                items: [
                  for (final cat in InventoryCategory.values)
                    DropdownMenuItem(value: cat, child: Text(cat.label)),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _selectedCategory = val);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<InventoryUnit>(
                initialValue: _selectedUnit,
                decoration: const InputDecoration(
                  labelText: 'Satuan Takaran',
                  prefixIcon: Icon(Icons.straighten_rounded),
                ),
                items: [
                  for (final u in InventoryUnit.values)
                    DropdownMenuItem(value: u, child: Text(u.label)),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _selectedUnit = val);
                },
              ),
              if (!_isEditMode) ...[
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _initialStockController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Stok Awal (${_selectedUnit.shortUnit})',
                    suffixText: _selectedUnit.shortUnit,
                    prefixIcon: const Icon(Icons.add_box_outlined),
                  ),
                  validator: (val) {
                    final parsed = _parseDecimal(val);
                    if (parsed == null || parsed < 0) {
                      return 'Masukkan angka stok awal >= 0';
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _minStockController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText:
                      'Batas Minimum Peringatan (${_selectedUnit.shortUnit}) *',
                  suffixText: _selectedUnit.shortUnit,
                  prefixIcon: const Icon(Icons.warning_amber_rounded),
                ),
                validator: (val) {
                  final parsed = _parseDecimal(val);
                  if (parsed == null || parsed < 0) {
                    return 'Masukkan batas minimum >= 0';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _unitCostController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText:
                      'Estimasi Harga Beli per ${_selectedUnit.shortUnit} (Rp)',
                  prefixText: 'Rp ',
                  prefixIcon: const Icon(Icons.payments_outlined),
                ),
                validator: (val) {
                  final parsed = int.tryParse((val ?? '').trim());
                  if (parsed == null || parsed < 0) {
                    return 'Masukkan harga satuan >= Rp0';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _notesController,
                maxLines: 2,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Catatan Bahan (Opsional)',
                  hintText: 'Contoh: Takaran 50 mL per 5 kg cucian',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton.icon(
                onPressed: _isSaving ? null : _submit,
                icon: const Icon(Icons.save_outlined),
                label: Text(_isSaving ? 'Menyimpan...' : 'Simpan Bahan'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal Bottom Sheet untuk mencatat Stok Masuk, Pemakaian Bahan, atau Penyesuaian Opname.
class InventoryMutationSheet extends ConsumerStatefulWidget {
  const InventoryMutationSheet({
    super.key,
    required this.item,
    required this.movementType,
  });

  final InventoryItemModel item;
  final InventoryMovementType movementType;

  static Future<InventoryItemModel?> show(
    BuildContext context, {
    required InventoryItemModel item,
    required InventoryMovementType movementType,
  }) {
    return showModalBottomSheet<InventoryItemModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => InventoryMutationSheet(
        item: item,
        movementType: movementType,
      ),
    );
  }

  @override
  ConsumerState<InventoryMutationSheet> createState() =>
      _InventoryMutationSheetState();
}

class _InventoryMutationSheetState
    extends ConsumerState<InventoryMutationSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _qtyController;
  late final TextEditingController _costController;
  late final TextEditingController _notesController;
  bool _recordAsExpense = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _qtyController = TextEditingController(
      text: widget.movementType == InventoryMovementType.adjustment
          ? widget.item.formattedCurrentStock
          : '',
    );
    _costController = TextEditingController();
    _notesController = TextEditingController();
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _costController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  static double? _parseDecimal(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return double.tryParse(raw.trim().replaceAll(',', '.'));
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _isSaving) return;
    final qty = _parseDecimal(_qtyController.text);
    if (qty == null) return;

    setState(() => _isSaving = true);
    try {
      final controller = ref.read(inventoryControllerProvider);
      final InventoryItemModel updated;

      switch (widget.movementType) {
        case InventoryMovementType.restock:
          final totalCost = _costController.text.trim().isEmpty
              ? null
              : int.tryParse(_costController.text.trim());
          updated = await controller.recordRestock(
            itemId: widget.item.id,
            quantity: qty,
            purchaseTotalCost: totalCost,
            recordAsExpense: _recordAsExpense,
            notes: _notesController.text,
          );
        case InventoryMovementType.usage:
          updated = await controller.recordUsage(
            itemId: widget.item.id,
            quantity: qty,
            notes: _notesController.text,
          );
        case InventoryMovementType.adjustment:
          updated = await controller.adjustStock(
            itemId: widget.item.id,
            actualStock: qty,
            notes: _notesController.text,
          );
      }

      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } on InventoryValidationException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal memperbarui stok: $e');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final item = widget.item;
    final type = widget.movementType;

    final String titleText;
    final String qtyLabel;
    final String buttonLabel;
    switch (type) {
      case InventoryMovementType.restock:
        titleText = 'Catat Stok Masuk — ${item.name}';
        qtyLabel = 'Jumlah Tambahan (${item.unit.shortUnit}) *';
        buttonLabel = 'Simpan Stok Masuk';
      case InventoryMovementType.usage:
        titleText = 'Catat Pemakaian — ${item.name}';
        qtyLabel = 'Jumlah Pemakaian (${item.unit.shortUnit}) *';
        buttonLabel = 'Simpan Pemakaian';
      case InventoryMovementType.adjustment:
        titleText = 'Stok Opname Fisik — ${item.name}';
        qtyLabel = 'Jumlah Fisik Aktual di Gudang (${item.unit.shortUnit}) *';
        buttonLabel = 'Simpan Penyesuaian';
    }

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
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      titleText,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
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
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Stok saat ini: ${item.formattedCurrentStock} ${item.unit.shortUnit} (Min: ${item.formattedMinStock} ${item.unit.shortUnit})',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                controller: _qtyController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: qtyLabel,
                  suffixText: item.unit.shortUnit,
                  prefixIcon: const Icon(Icons.scale_outlined),
                ),
                validator: (val) {
                  final parsed = _parseDecimal(val);
                  if (parsed == null) {
                    return 'Masukkan angka jumlah stok yang valid';
                  }
                  if (type == InventoryMovementType.adjustment) {
                    if (parsed < 0) return 'Stok aktual tidak boleh negatif';
                  } else {
                    if (parsed <= 0) return 'Jumlah harus lebih dari 0';
                    if (type == InventoryMovementType.usage &&
                        parsed > item.currentStock + 0.0001) {
                      return 'Melebihi sisa stok (${item.formattedCurrentStock} ${item.unit.shortUnit})';
                    }
                  }
                  return null;
                },
              ),
              if (type == InventoryMovementType.restock) ...[
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _costController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Total Biaya Belanja (Rp) — Opsional',
                    hintText: 'Kosongkan untuk hitung otomatis dari harga satuan',
                    prefixText: 'Rp ',
                    prefixIcon: Icon(Icons.receipt_long_outlined),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Catat otomatis ke Pengeluaran Operasional',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'Masuk ke kategori pengeluaran ${item.category.mappedExpenseCategory.label}',
                  ),
                  value: _recordAsExpense,
                  onChanged: (val) => setState(() => _recordAsExpense = val),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _notesController,
                maxLines: 2,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Keterangan (Opsional)',
                  hintText: 'Contoh: Beli jerigen 5L / Pemakaian shift pagi',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton.icon(
                onPressed: _isSaving ? null : _submit,
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: Text(_isSaving ? 'Menyimpan...' : buttonLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
