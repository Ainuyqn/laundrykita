import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../models/models.dart';
import '../../../providers/customer_provider.dart';
import '../../../repositories/customer_repository.dart';
import '../../../widgets/widgets.dart';

/// Modal Bottom Sheet untuk Tambah & Edit Pelanggan (juga dapat dipanggil cepat dari Kasir Transaksi).
class CustomerFormSheet extends ConsumerStatefulWidget {
  const CustomerFormSheet({
    super.key,
    this.existingCustomer,
  });

  final CustomerModel? existingCustomer;

  static Future<CustomerModel?> show(
    BuildContext context, {
    CustomerModel? existingCustomer,
  }) {
    return showModalBottomSheet<CustomerModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => CustomerFormSheet(existingCustomer: existingCustomer),
    );
  }

  @override
  ConsumerState<CustomerFormSheet> createState() => _CustomerFormSheetState();
}

class _CustomerFormSheetState extends ConsumerState<CustomerFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _addressController;
  late final TextEditingController _notesController;
  bool _isSaving = false;

  bool get _isEditMode => widget.existingCustomer != null;

  @override
  void initState() {
    super.initState();
    final c = widget.existingCustomer;
    _nameController = TextEditingController(text: c?.name ?? '');
    _phoneController = TextEditingController(text: c?.phone ?? '');
    _addressController = TextEditingController(text: c?.address ?? '');
    _notesController = TextEditingController(text: c?.notes ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _isSaving) return;

    setState(() => _isSaving = true);
    try {
      final controller = ref.read(customerControllerProvider);
      final CustomerModel saved;
      if (_isEditMode) {
        saved = await controller.update(
          customerId: widget.existingCustomer!.id,
          name: _nameController.text,
          phone: _phoneController.text,
          address: _addressController.text,
          notes: _notesController.text,
        );
      } else {
        saved = await controller.create(
          name: _nameController.text,
          phone: _phoneController.text,
          address: _addressController.text,
          notes: _notesController.text,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on CustomerValidationException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal menyimpan pelanggan: $e');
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
                      _isEditMode ? 'Edit Data Pelanggan' : 'Tambah Pelanggan Baru',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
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
                  labelText: 'Nama Pelanggan *',
                  hintText: 'Contoh: Budi Santoso',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
                validator: (value) {
                  final trimmed = (value ?? '').trim();
                  if (trimmed.length < 2) {
                    return 'Nama pelanggan minimal 2 karakter';
                  }
                  if (trimmed.length > 80) {
                    return 'Nama pelanggan maksimal 80 karakter';
                  }
                  if (RegExp(r'^\d+$').hasMatch(trimmed)) {
                    return 'Nama pelanggan tidak boleh hanya berisi angka';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Nomor HP / WhatsApp *',
                  hintText: 'Contoh: 081234567890',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                validator: (value) {
                  final digits = (value ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                  if (digits.length < 8 || digits.length > 16) {
                    return 'Masukkan nomor HP valid (8-16 digit)';
                  }
                  if (!digits.startsWith('08') && !digits.startsWith('62')) {
                    return 'Nomor HP harus diawali 08 atau 62';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _addressController,
                textInputAction: TextInputAction.next,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Alamat (Opsional)',
                  hintText: 'Contoh: Jl. Melati No. 12, Blok B',
                  prefixIcon: Icon(Icons.location_on_outlined),
                ),
                validator: (value) {
                  if ((value ?? '').trim().length > 250) {
                    return 'Alamat maksimal 250 karakter';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _notesController,
                textInputAction: TextInputAction.done,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Catatan Khusus Pelanggan (Opsional)',
                  hintText: 'Contoh: Parfum lembut, kemeja digantung hanger',
                  prefixIcon: Icon(Icons.sticky_note_2_outlined),
                ),
                validator: (value) {
                  if ((value ?? '').trim().length > 250) {
                    return 'Catatan khusus maksimal 250 karakter';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton.icon(
                onPressed: _isSaving ? null : _submit,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_isSaving ? 'Menyimpan...' : 'Simpan Pelanggan'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
