import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/inventory_provider.dart';
import '../../widgets/widgets.dart';
import 'widgets/inventory_form_sheets.dart';

/// Halaman Stok Bahan Laundry (Sprint 2 — Backlog PB-06: Deterjen, Pewangi, & Bahan Operasional).
class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(inventoryFilterProvider).searchQuery,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openCreateItem() async {
    final created = await InventoryItemFormSheet.show(context);
    if (created != null && mounted) {
      AppSnackBar.showSuccess(
        context,
        'Bahan "${created.name}" berhasil ditambahkan ke daftar stok.',
      );
    }
  }

  Future<void> _openEditItem(InventoryItemModel item) async {
    final updated = await InventoryItemFormSheet.show(
      context,
      existingItem: item,
    );
    if (updated != null && mounted) {
      AppSnackBar.showSuccess(
        context,
        'Data bahan "${updated.name}" berhasil diperbarui.',
      );
    }
  }

  Future<void> _openMutation(
    InventoryItemModel item,
    InventoryMovementType type,
  ) async {
    final updated = await InventoryMutationSheet.show(
      context,
      item: item,
      movementType: type,
    );
    if (updated != null && mounted) {
      AppSnackBar.showSuccess(
        context,
        'Stok "${updated.name}" diperbarui menjadi ${updated.formattedCurrentStock} ${updated.unit.shortUnit}.',
      );
    }
  }

  Future<void> _confirmDelete(InventoryItemModel item) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Hapus Bahan?',
      message:
          'Hapus "${item.name}" dari daftar stok aktif? Riwayat mutasi lama tetap tersimpan aman.',
      confirmLabel: 'Hapus Bahan',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(inventoryControllerProvider).deleteItem(item.id);
    if (!mounted) return;
    AppSnackBar.showInfo(context, 'Bahan "${item.name}" telah dihapus.');
  }

  @override
  Widget build(BuildContext context) {
    final summaryAsync = ref.watch(inventorySummaryProvider);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _openCreateItem,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Tambah Bahan'),
        ),
        body: Column(
          children: [
            summaryAsync.maybeWhen(
              data: (summary) => _InventorySummaryBanner(summary: summary),
              orElse: () => const SizedBox.shrink(),
            ),
            const TabBar(
              tabs: [
                Tab(
                  icon: Icon(Icons.inventory_2_outlined, size: 18),
                  text: 'Daftar Stok Bahan',
                ),
                Tab(
                  icon: Icon(Icons.history_rounded, size: 18),
                  text: 'Riwayat Mutasi',
                ),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildItemsTab(context),
                  _buildMovementsTab(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsTab(BuildContext context) {
    final itemsAsync = ref.watch(inventoryItemsProvider);
    final filter = ref.watch(inventoryFilterProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.xs,
          ),
          child: TextField(
            controller: _searchController,
            onChanged: (val) =>
                ref.read(inventoryFilterProvider.notifier).setSearchQuery(val),
            decoration: InputDecoration(
              hintText: 'Cari deterjen, pewangi, pelembut, plastik...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: filter.searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Bersihkan',
                      onPressed: () {
                        _searchController.clear();
                        ref
                            .read(inventoryFilterProvider.notifier)
                            .setSearchQuery('');
                      },
                      icon: const Icon(Icons.clear_rounded),
                    )
                  : null,
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Semua'),
                selected:
                    filter.selectedCategory == null && !filter.onlyLowStock,
                onSelected: (_) =>
                    ref.read(inventoryFilterProvider.notifier).reset(),
              ),
              const SizedBox(width: AppSpacing.xs),
              FilterChip(
                avatar: const Icon(Icons.warning_amber_rounded, size: 16),
                label: const Text('Stok Menipis'),
                selected: filter.onlyLowStock,
                onSelected: (val) => ref
                    .read(inventoryFilterProvider.notifier)
                    .setOnlyLowStock(val),
              ),
              for (final cat in InventoryCategory.values) ...[
                const SizedBox(width: AppSpacing.xs),
                ChoiceChip(
                  label: Text(cat.label),
                  selected: filter.selectedCategory == cat,
                  onSelected: (sel) => ref
                      .read(inventoryFilterProvider.notifier)
                      .setCategory(sel ? cat : null),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: itemsAsync.when(
            loading: () =>
                const AppLoadingState(message: 'Memuat data stok bahan...'),
            error: (err, _) => AppErrorState(
              title: 'Gagal Memuat Stok Bahan',
              message: '$err',
              onRetry: () => ref.invalidate(inventoryItemsProvider),
            ),
            data: (items) {
              if (items.isEmpty) {
                return AppEmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'Belum Ada Bahan Sesuai Filter',
                  subtitle:
                      'Tambahkan bahan deterjen, pewangi, atau kemasan menggunakan tombol Tambah Bahan.',
                  actionLabel: 'Reset Filter',
                  onAction: () {
                    _searchController.clear();
                    ref.read(inventoryFilterProvider.notifier).reset();
                  },
                );
              }

              return RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(inventoryItemsProvider);
                  ref.invalidate(inventorySummaryProvider);
                  await ref.read(inventoryItemsProvider.future);
                },
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    92,
                  ),
                  itemCount: items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return _InventoryItemCard(
                      item: item,
                      onRestock: () =>
                          _openMutation(item, InventoryMovementType.restock),
                      onUsage: () =>
                          _openMutation(item, InventoryMovementType.usage),
                      onAdjust: () =>
                          _openMutation(item, InventoryMovementType.adjustment),
                      onEdit: () => _openEditItem(item),
                      onDelete: () => _confirmDelete(item),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMovementsTab(BuildContext context) {
    final movementsAsync = ref.watch(inventoryMovementsProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return movementsAsync.when(
      loading: () =>
          const AppLoadingState(message: 'Memuat riwayat mutasi stok...'),
      error: (err, _) => AppErrorState(
        title: 'Gagal Memuat Riwayat Mutasi',
        message: '$err',
        onRetry: () => ref.invalidate(inventoryMovementsProvider),
      ),
      data: (movements) {
        if (movements.isEmpty) {
          return const AppEmptyState(
            icon: Icons.history_rounded,
            title: 'Belum Ada Mutasi Stok',
            subtitle:
                'Setiap pencatatan Stok Masuk, Pemakaian, dan Opname akan terekam otomatis di sini.',
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            92,
          ),
          itemCount: movements.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.xs),
          itemBuilder: (context, index) {
            final m = movements[index];
            final isPositive = m.quantityDelta > 0;
            final isNegative = m.quantityDelta < 0;
            final badgeColor = isPositive
                ? const Color(0xFF0F766E)
                : (isNegative ? colorScheme.error : colorScheme.primary);
            final unitStr = m.itemUnit?.shortUnit ?? '';

            return Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: badgeColor.withValues(alpha: 0.14),
                  foregroundColor: badgeColor,
                  child: Icon(
                    isPositive
                        ? Icons.south_west_rounded
                        : (isNegative
                            ? Icons.north_east_rounded
                            : Icons.tune_rounded),
                    size: 18,
                  ),
                ),
                title: Text(
                  '${m.itemName ?? 'Bahan'} • ${m.movementType.label}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${AppFormatters.dateTime(m.createdAt)} • '
                  'Stok ${InventoryItemModel.formatQuantity(m.stockBefore)} -> '
                  '${InventoryItemModel.formatQuantity(m.stockAfter)} $unitStr'
                  '${m.notes != null ? '\n${m.notes}' : ''}',
                ),
                isThreeLine: m.notes != null,
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${m.formattedDelta} $unitStr',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: badgeColor,
                      ),
                    ),
                    if (m.totalCost > 0)
                      Text(
                        AppFormatters.rupiah(m.totalCost),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _InventorySummaryBanner extends StatelessWidget {
  const _InventorySummaryBanner({required this.summary});

  final InventorySummaryMetrics summary;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      color: colorScheme.surfaceContainerLow,
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.xs,
        alignment: WrapAlignment.spaceBetween,
        children: [
          _MiniStatChip(
            label: 'Bahan Aktif',
            value: '${summary.totalActiveItems} Item',
            color: colorScheme.primary,
          ),
          _MiniStatChip(
            label: 'Stok Menipis',
            value: '${summary.lowStockCount} Item',
            color: summary.lowStockCount > 0
                ? const Color(0xFFD97706)
                : const Color(0xFF0F766E),
          ),
          _MiniStatChip(
            label: 'Stok Habis',
            value: '${summary.outOfStockCount} Item',
            color: summary.outOfStockCount > 0
                ? colorScheme.error
                : const Color(0xFF0F766E),
          ),
          _MiniStatChip(
            label: 'Nilai Stok',
            value: AppFormatters.rupiah(summary.totalEstimatedValue),
            color: const Color(0xFF0F766E),
          ),
        ],
      ),
    );
  }
}

class _MiniStatChip extends StatelessWidget {
  const _MiniStatChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall,
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: color,
            fontSize: 13.5,
          ),
        ),
      ],
    );
  }
}

class _InventoryItemCard extends StatelessWidget {
  const _InventoryItemCard({
    required this.item,
    required this.onRestock,
    required this.onUsage,
    required this.onAdjust,
    required this.onEdit,
    required this.onDelete,
  });

  final InventoryItemModel item;
  final VoidCallback onRestock;
  final VoidCallback onUsage;
  final VoidCallback onAdjust;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final String statusText;
    final Color statusColor;
    if (item.isOutOfStock) {
      statusText = 'Stok Habis';
      statusColor = colorScheme.error;
    } else if (item.isLowStock) {
      statusText = 'Stok Menipis';
      statusColor = const Color(0xFFD97706);
    } else {
      statusText = 'Stok Aman';
      statusColor = const Color(0xFF0F766E);
    }

    return Card(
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
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.science_outlined,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.category.label} • Min: ${item.formattedMinStock} ${item.unit.shortUnit} • ${AppFormatters.rupiah(item.unitCost)}/${item.unit.shortUnit}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${item.formattedCurrentStock} ${item.unit.shortUnit}',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (item.notes != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                item.notes!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: onRestock,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Stok Masuk'),
                    ),
                    OutlinedButton.icon(
                      onPressed: item.isOutOfStock ? null : onUsage,
                      icon: const Icon(Icons.remove_rounded, size: 18),
                      label: const Text('Pakai'),
                    ),
                    TextButton.icon(
                      onPressed: onAdjust,
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Opname'),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Edit Bahan',
                      visualDensity: VisualDensity.compact,
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 20),
                    ),
                    IconButton(
                      tooltip: 'Hapus Bahan',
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
    );
  }
}
