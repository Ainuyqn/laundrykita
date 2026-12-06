import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/service_provider.dart';
import '../../providers/session_provider.dart';
import '../../repositories/service_repository.dart';
import '../../widgets/widgets.dart';
import 'widgets/service_form_sheet.dart';

/// Halaman 5: Layanan dan Harga (Fase 7 — CRUD penuh SQLite, Filter Kategori, & Toggle Aktif/Nonaktif).
class ServicesScreen extends ConsumerStatefulWidget {
  const ServicesScreen({super.key});

  @override
  ConsumerState<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends ConsumerState<ServicesScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(serviceFilterProvider).searchQuery,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openCreateService() async {
    final created = await ServiceFormSheet.show(context);
    if (created != null && mounted) {
      AppSnackBar.showSuccess(
        context,
        'Layanan "${created.name}" berhasil ditambahkan.',
      );
    }
  }

  Future<void> _openEditService(ServiceModel service) async {
    final updated = await ServiceFormSheet.show(
      context,
      existingService: service,
    );
    if (updated != null && mounted) {
      AppSnackBar.showSuccess(
        context,
        'Layanan "${updated.name}" berhasil diperbarui.',
      );
    }
  }

  Future<void> _handleToggleActive(ServiceModel service, bool value) async {
    try {
      await ref.read(serviceControllerProvider).toggleActive(
            serviceId: service.id,
            isActive: value,
          );
      if (!mounted) return;
      AppSnackBar.showInfo(
        context,
        value
            ? 'Layanan "${service.name}" diaktifkan untuk kasir.'
            : 'Layanan "${service.name}" dinonaktifkan sementara.',
      );
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal mengubah status layanan: $e');
    }
  }

  Future<void> _handleDelete(ServiceModel service) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Hapus Layanan?',
      message:
          'Hapus "${service.name}" dari katalog? Layanan yang pernah digunakan pada transaksi tidak dapat dihapus (gunakan fitur Nonaktifkan).',
      confirmLabel: 'Hapus Layanan',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    try {
      await ref.read(serviceControllerProvider).delete(service.id);
      if (!mounted) return;
      AppSnackBar.showSuccess(
        context,
        'Layanan "${service.name}" berhasil dihapus.',
      );
    } on ServiceValidationException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal menghapus layanan: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(serviceFilterProvider);
    final servicesAsync = ref.watch(servicesListProvider);
    final sessionAsync = ref.watch(activeSessionProvider);
    final canManage = sessionAsync.maybeWhen(
      data: (s) => s.user.role.canManageServices,
      orElse: () => true,
    );

    return Scaffold(
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              onPressed: _openCreateService,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Tambah Layanan'),
            )
          : null,
      body: Column(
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
              onChanged: (val) =>
                  ref.read(serviceFilterProvider.notifier).setSearchQuery(val),
              decoration: InputDecoration(
                hintText: 'Cari nama atau deskripsi layanan...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: filter.searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Bersihkan Pencarian',
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(serviceFilterProvider.notifier)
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
                  label: const Text('Semua'),
                  selected: filter.selectedCategory == null,
                  onSelected: (_) =>
                      ref.read(serviceFilterProvider.notifier).setCategory(null),
                ),
                const SizedBox(width: AppSpacing.sm),
                for (final cat in ServiceCategory.values) ...[
                  ChoiceChip(
                    label: Text(cat.label),
                    selected: filter.selectedCategory == cat,
                    onSelected: (_) => ref
                        .read(serviceFilterProvider.notifier)
                        .setCategory(cat),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                FilterChip(
                  label: const Text('Hanya Aktif'),
                  selected: filter.onlyActive,
                  onSelected: (val) => ref
                      .read(serviceFilterProvider.notifier)
                      .setOnlyActive(val),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: servicesAsync.when(
              loading: () => const AppLoadingState(
                message: 'Memuat katalog layanan dari SQLite...',
              ),
              error: (err, _) => AppErrorState(
                title: 'Gagal Memuat Layanan',
                message: '$err',
                onRetry: () => ref.invalidate(servicesListProvider),
              ),
              data: (services) {
                if (services.isEmpty) {
                  final hasFilter = filter.searchQuery.trim().isNotEmpty ||
                      filter.selectedCategory != null ||
                      filter.onlyActive;
                  return AppEmptyState(
                    icon: Icons.local_laundry_service_outlined,
                    title: hasFilter
                        ? 'Tidak Ada Layanan Sesuai Filter'
                        : 'Belum Ada Katalog Layanan',
                    subtitle: hasFilter
                        ? 'Ubah filter kategori atau kata kunci pencarian untuk melihat layanan lainnya.'
                        : 'Tambahkan layanan kiloan atau satuan untuk mulai mencatat pesanan.',
                    actionLabel:
                        hasFilter ? 'Reset Filter' : (canManage ? 'Tambah Layanan' : null),
                    onAction: hasFilter
                        ? () {
                            _searchController.clear();
                            ref.read(serviceFilterProvider.notifier).reset();
                          }
                        : (canManage ? _openCreateService : null),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(servicesListProvider);
                    await ref.read(servicesListProvider.future);
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.xs,
                      AppSpacing.lg,
                      88,
                    ),
                    itemCount: services.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, index) {
                      final svc = services[index];
                      return _ServiceCatalogCard(
                        service: svc,
                        canManage: canManage,
                        onEdit: () => _openEditService(svc),
                        onDelete: () => _handleDelete(svc),
                        onToggleActive: (val) => _handleToggleActive(svc, val),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceCatalogCard extends StatelessWidget {
  const _ServiceCatalogCard({
    required this.service,
    required this.canManage,
    required this.onEdit,
    required this.onDelete,
    required this.onToggleActive,
  });

  final ServiceModel service;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggleActive;

  static String _formatEstimatedHours(int hours) {
    if (hours >= 24 && hours % 24 == 0) {
      final days = hours ~/ 24;
      return '$days hari ($hours jam)';
    }
    return '$hours jam';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isKg = service.unitType == ServiceUnitType.kg;

    return Card(
      child: Opacity(
        opacity: service.isActive ? 1.0 : 0.68,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: service.isActive
                          ? colorScheme.primaryContainer
                          : colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isKg ? Icons.scale_outlined : Icons.checkroom_rounded,
                      color: service.isActive
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          service.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15.5,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${service.category.label} • Estimasi ${_formatEstimatedHours(service.estimatedHours)}',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '${AppFormatters.rupiah(service.price)}/${service.unitType.shortUnit}',
                    style: TextStyle(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              if (service.description != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  service.description!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              const Divider(height: 1),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          service.isActive ? 'Aktif' : 'Nonaktif',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      SyncStatusBadge(status: service.syncStatus),
                    ],
                  ),
                  if (canManage)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: service.isActive,
                          onChanged: onToggleActive,
                        ),
                        IconButton(
                          tooltip: 'Edit Layanan',
                          visualDensity: VisualDensity.compact,
                          onPressed: onEdit,
                          icon: const Icon(Icons.edit_outlined, size: 20),
                        ),
                        IconButton(
                          tooltip: 'Hapus Layanan',
                          visualDensity: VisualDensity.compact,
                          onPressed: onDelete,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 20,
                            color: colorScheme.error,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
