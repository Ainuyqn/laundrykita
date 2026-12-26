import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../models/models.dart';
import '../../../providers/service_provider.dart';
import '../../../repositories/service_repository.dart';
import '../../../widgets/widgets.dart';

/// Modal Bottom Sheet untuk Tambah & Edit Layanan Laundry (Kiloan maupun Satuan).
class ServiceFormSheet extends ConsumerStatefulWidget {
  const ServiceFormSheet({
    super.key,
    this.existingService,
  });

  final ServiceModel? existingService;

  static Future<ServiceModel?> show(
    BuildContext context, {
    ServiceModel? existingService,
  }) {
    return showModalBottomSheet<ServiceModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => ServiceFormSheet(existingService: existingService),
    );
  }

  @override
  ConsumerState<ServiceFormSheet> createState() => _ServiceFormSheetState();
}

class _ServiceFormSheetState extends ConsumerState<ServiceFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _hoursController;
  late final TextEditingController _descController;

  late ServiceCategory _selectedCategory;
  late ServiceUnitType _selectedUnitType;
  late bool _isActive;
  bool _isSaving = false;

  bool get _isEditMode => widget.existingService != null;

  @override
  void initState() {
    super.initState();
    final s = widget.existingService;
    _nameController = TextEditingController(text: s?.name ?? '');
    _priceController = TextEditingController(
      text: s != null ? '${s.price}' : '',
    );
    _hoursController = TextEditingController(
      text: s != null ? '${s.estimatedHours}' : '48',
    );
    _descController = TextEditingController(text: s?.description ?? '');
    _selectedCategory = s?.category ?? ServiceCategory.kiloan;
    _selectedUnitType = s?.unitType ?? ServiceUnitType.kg;
    _isActive = s?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _hoursController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _isSaving) return;

    final price = int.tryParse(
      _priceController.text.replaceAll(RegExp(r'[^0-9]'), ''),
    );
    final hours = int.tryParse(
      _hoursController.text.replaceAll(RegExp(r'[^0-9]'), ''),
    );
    if (price == null || hours == null) return;

    setState(() => _isSaving = true);
    try {
      final controller = ref.read(serviceControllerProvider);
      final ServiceModel saved;
      if (_isEditMode) {
        saved = await controller.update(
          serviceId: widget.existingService!.id,
          name: _nameController.text,
          category: _selectedCategory,
          unitType: _selectedUnitType,
          price: price,
          estimatedHours: hours,
          description: _descController.text,
          isActive: _isActive,
        );
      } else {
        saved = await controller.create(
          name: _nameController.text,
          category: _selectedCategory,
          unitType: _selectedUnitType,
          price: price,
          estimatedHours: hours,
          description: _descController.text,
          isActive: _isActive,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on ServiceValidationException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal menyimpan layanan: $e');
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
                      _isEditMode ? 'Edit Layanan Laundry' : 'Tambah Layanan Baru',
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
                  labelText: 'Nama Layanan *',
                  hintText: 'Contoh: Cuci Boneka Besar',
                  prefixIcon: Icon(Icons.local_laundry_service_outlined),
                ),
                validator: (val) {
                  final trimmed = (val ?? '').trim();
                  if (trimmed.length < 2) {
                    return 'Nama layanan minimal 2 karakter';
                  }
                  if (trimmed.length > 80) {
                    return 'Nama layanan maksimal 80 karakter';
                  }
                  if (RegExp(r'^\d+$').hasMatch(trimmed)) {
                    return 'Nama layanan tidak boleh hanya berisi angka';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<ServiceCategory>(
                initialValue: _selectedCategory,
                decoration: const InputDecoration(
                  labelText: 'Kategori Layanan',
                  prefixIcon: Icon(Icons.category_outlined),
                ),
                items: [
                  for (final cat in ServiceCategory.values)
                    DropdownMenuItem(
                      value: cat,
                      child: Text(cat.label),
                    ),
                ],
                onChanged: (val) {
                  if (val != null) {
                    setState(() {
                      _selectedCategory = val;
                      if (val == ServiceCategory.satuan) {
                        _selectedUnitType = ServiceUnitType.pcs;
                      }
                    });
                  }
                },
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Satuan Perhitungan Harga',
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: AppSpacing.xs),
              SegmentedButton<ServiceUnitType>(
                segments: const [
                  ButtonSegment(
                    value: ServiceUnitType.kg,
                    icon: Icon(Icons.scale_outlined),
                    label: Text('Kilogram (kg)'),
                  ),
                  ButtonSegment(
                    value: ServiceUnitType.pcs,
                    icon: Icon(Icons.checkroom_rounded),
                    label: Text('Satuan (pcs)'),
                  ),
                ],
                selected: {_selectedUnitType},
                onSelectionChanged: (sel) {
                  setState(() => _selectedUnitType = sel.first);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _priceController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText:
                      'Harga per ${_selectedUnitType.shortUnit.toUpperCase()} (Rp) *',
                  hintText: 'Contoh: 8000',
                  prefixText: 'Rp ',
                  prefixIcon: const Icon(Icons.sell_outlined),
                ),
                validator: (val) {
                  final parsed = int.tryParse(val ?? '');
                  if (parsed == null || parsed <= 0) {
                    return 'Masukkan harga lebih dari Rp0';
                  }
                  if (parsed < 500) {
                    return 'Harga layanan minimal Rp500';
                  }
                  if (parsed > 50000000) {
                    return 'Harga layanan maksimal Rp50.000.000';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _hoursController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Estimasi Pengerjaan (Jam) *',
                  suffixText: 'jam',
                  prefixIcon: Icon(Icons.schedule_rounded),
                ),
                validator: (val) {
                  final parsed = int.tryParse(val ?? '');
                  if (parsed == null || parsed <= 0 || parsed > 720) {
                    return 'Masukkan estimasi 1 - 720 jam';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: 4,
                children: [
                  for (final (int hrs, String text) in [
                    (6, 'Express 6 Jam'),
                    (24, '1 Hari (24j)'),
                    (48, '2 Hari (48j)'),
                    (72, '3 Hari (72j)'),
                  ])
                    ActionChip(
                      label: Text(text),
                      onPressed: () =>
                          setState(() => _hoursController.text = '$hrs'),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _descController,
                maxLines: 2,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Deskripsi Layanan (Opsional)',
                  hintText: 'Contoh: Sudah termasuk setrika uap & plastik',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
                validator: (val) {
                  if ((val ?? '').trim().length > 250) {
                    return 'Deskripsi layanan maksimal 250 karakter';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Aktifkan Layanan di Kasir',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Matikan jika layanan sedang penuh atau tidak tersedia sementara',
                ),
                value: _isActive,
                onChanged: (val) => setState(() => _isActive = val),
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
                    : const Icon(Icons.save_outlined),
                label: Text(_isSaving ? 'Menyimpan...' : 'Simpan Layanan'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
