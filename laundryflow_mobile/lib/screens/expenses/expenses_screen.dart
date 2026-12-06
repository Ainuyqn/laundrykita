import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/expense_provider.dart';
import '../../providers/session_provider.dart';
import '../../repositories/expense_repository.dart';
import '../../widgets/widgets.dart';
import 'widgets/expense_form_sheet.dart';

/// Halaman 8: Pengeluaran Operasional & Laporan Biaya per Kategori (Fase 11).
class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(expenseFilterProvider).searchQuery,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openCreateExpense() async {
    final created = await ExpenseFormSheet.show(context);
    if (created != null && mounted) {
      AppSnackBar.showSuccess(
        context,
        'Pengeluaran "${created.title}" berhasil dicatat.',
      );
    }
  }

  Future<void> _openEditExpense(ExpenseModel expense) async {
    final updated = await ExpenseFormSheet.show(
      context,
      existingExpense: expense,
    );
    if (updated != null && mounted) {
      AppSnackBar.showSuccess(
        context,
        'Pengeluaran "${updated.title}" berhasil diperbarui.',
      );
    }
  }

  Future<void> _handleDeleteExpense(ExpenseModel expense) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Hapus Catatan Pengeluaran?',
      message:
          'Apakah Anda yakin ingin menghapus pengeluaran "${expense.title}" senilai ${AppFormatters.rupiah(expense.amount)}?',
      confirmLabel: 'Ya, Hapus',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    try {
      await ref.read(expenseControllerProvider).delete(expense.id);
      if (!mounted) return;
      AppSnackBar.showSuccess(
        context,
        'Pengeluaran "${expense.title}" berhasil dihapus.',
      );
    } on ExpenseValidationException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Gagal menghapus pengeluaran: $e');
    }
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 30)),
      initialDateRange: DateTimeRange(
        start: now.subtract(const Duration(days: 7)),
        end: now,
      ),
    );
    if (picked == null || !mounted) return;
    ref
        .read(expenseFilterProvider.notifier)
        .setCustomRange(picked.start, picked.end);
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(expenseFilterProvider);
    final reportAsync = ref.watch(expenseReportProvider);
    final sessionAsync = ref.watch(activeSessionProvider);

    final role = sessionAsync.maybeWhen(
      data: (s) => s.user.role,
      orElse: () => UserRole.owner,
    );
    final canAdd = role != UserRole.operatorLaundry;
    final canEditOrDelete = role == UserRole.owner || role == UserRole.admin;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        floatingActionButton: canAdd
            ? FloatingActionButton.extended(
                onPressed: _openCreateExpense,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Catat Pengeluaran'),
              )
            : null,
        body: Column(
          children: [
            // 1. Kartu Ringkasan Total Pengeluaran Terfilter
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.xs,
              ),
              child: reportAsync.maybeWhen(
                data: (report) => GridView(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: AppSpacing.sm,
                    crossAxisSpacing: AppSpacing.sm,
                    mainAxisExtent: 124,
                  ),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    MetricCard(
                      title: 'Total Pengeluaran',
                      value: AppFormatters.rupiah(report.totalAmount),
                      subtitle: filter.periodPreset.label,
                      icon: Icons.account_balance_wallet_rounded,
                      accentColor: const Color(0xFFEA580C),
                    ),
                    MetricCard(
                      title: 'Jumlah Transaksi Biaya',
                      value: '${report.itemsCount} Item',
                      subtitle: filter.category?.label ?? 'Semua kategori',
                      icon: Icons.receipt_outlined,
                      accentColor: const Color(0xFF6D28D9),
                    ),
                  ],
                ),
                orElse: () => const SizedBox.shrink(),
              ),
            ),

            // 2. Pencarian, Filter Periode Tanggal, & Filter Kategori
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xs,
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (v) =>
                    ref.read(expenseFilterProvider.notifier).setSearchQuery(v),
                decoration: InputDecoration(
                  hintText: 'Cari nama pengeluaran, catatan, atau petugas...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: filter.searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: 'Bersihkan Pencarian',
                          onPressed: () {
                            _searchController.clear();
                            ref
                                .read(expenseFilterProvider.notifier)
                                .setSearchQuery('');
                          },
                          icon: const Icon(Icons.clear_rounded),
                        )
                      : null,
                ),
              ),
            ),

            // Bar Filter Tanggal + Kategori
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                children: [
                  for (final preset in [
                    ExpensePeriodPreset.thisMonth,
                    ExpensePeriodPreset.today,
                    ExpensePeriodPreset.last7Days,
                    ExpensePeriodPreset.all,
                  ]) ...[
                    ChoiceChip(
                      label: Text(preset.label),
                      selected: filter.periodPreset == preset,
                      onSelected: (_) => ref
                          .read(expenseFilterProvider.notifier)
                          .setPeriodPreset(preset),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  ActionChip(
                    avatar: const Icon(Icons.date_range_outlined, size: 16),
                    label: Text(
                      filter.periodPreset == ExpensePeriodPreset.custom &&
                              filter.customStartDate != null &&
                              filter.customEndDate != null
                          ? '${AppFormatters.dateOnly(filter.customStartDate!)} - ${AppFormatters.dateOnly(filter.customEndDate!)}'
                          : 'Pilih Tanggal',
                    ),
                    onPressed: _pickCustomDateRange,
                  ),
                  const VerticalDivider(width: AppSpacing.lg),
                  ChoiceChip(
                    label: const Text('Semua Kategori'),
                    selected: filter.category == null,
                    onSelected: (_) =>
                        ref.read(expenseFilterProvider.notifier).setCategory(null),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  for (final cat in ExpenseCategory.values) ...[
                    ChoiceChip(
                      label: Text(cat.label),
                      selected: filter.category == cat,
                      onSelected: (_) => ref
                          .read(expenseFilterProvider.notifier)
                          .setCategory(cat),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                ],
              ),
            ),

            const TabBar(
              tabs: [
                Tab(text: 'Daftar Pengeluaran'),
                Tab(text: 'Laporan per Kategori'),
              ],
            ),

            Expanded(
              child: reportAsync.when(
                loading: () => const AppLoadingState(
                  message: 'Memuat data pengeluaran dari SQLite...',
                ),
                error: (err, _) => AppErrorState(
                  title: 'Gagal Memuat Pengeluaran',
                  message: '$err',
                  onRetry: () => ref.invalidate(expenseReportProvider),
                ),
                data: (report) => TabBarView(
                  children: [
                    // TAB 1: Daftar Pengeluaran
                    _ExpenseListTab(
                      expenses: report.expenses,
                      canAdd: canAdd,
                      canEditOrDelete: canEditOrDelete,
                      onCreate: _openCreateExpense,
                      onEdit: _openEditExpense,
                      onDelete: _handleDeleteExpense,
                    ),

                    // TAB 2: Laporan Pengeluaran per Kategori
                    _ExpenseCategoryReportTab(report: report),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpenseListTab extends StatelessWidget {
  const _ExpenseListTab({
    required this.expenses,
    required this.canAdd,
    required this.canEditOrDelete,
    required this.onCreate,
    required this.onEdit,
    required this.onDelete,
  });

  final List<ExpenseModel> expenses;
  final bool canAdd;
  final bool canEditOrDelete;
  final VoidCallback onCreate;
  final ValueChanged<ExpenseModel> onEdit;
  final ValueChanged<ExpenseModel> onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (expenses.isEmpty) {
      return AppEmptyState(
        icon: Icons.account_balance_wallet_outlined,
        title: 'Belum Ada Pengeluaran pada Filter Ini',
        subtitle:
            'Catat biaya operasional seperti detergen, pewangi, plastik, listrik, air, atau gaji karyawan.',
        actionLabel: canAdd ? 'Catat Pengeluaran' : null,
        onAction: canAdd ? onCreate : null,
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        88,
      ),
      itemCount: expenses.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, idx) {
        final exp = expenses[idx];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      exp.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      '- ${AppFormatters.rupiah(exp.amount)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: Color(0xFFEA580C),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${exp.category.label} • ${AppFormatters.dateOnly(exp.expenseDate)} • Oleh ${exp.recordedByName}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
                if (exp.notes != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Catatan: ${exp.notes!}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SyncStatusBadge(status: exp.syncStatus),
                    if (canEditOrDelete)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Edit Pengeluaran',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => onEdit(exp),
                            icon: const Icon(Icons.edit_outlined, size: 20),
                          ),
                          IconButton(
                            tooltip: 'Hapus Pengeluaran',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => onDelete(exp),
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
      },
    );
  }
}

class _ExpenseCategoryReportTab extends StatelessWidget {
  const _ExpenseCategoryReportTab({required this.report});

  final ExpenseReportSummary report;

  @override
  Widget build(BuildContext context) {
    if (report.categoryBreakdowns.isEmpty) {
      return const AppEmptyState(
        icon: Icons.pie_chart_outline_rounded,
        title: 'Belum Ada Data Laporan Pengeluaran',
        subtitle:
            'Ringkasan proporsi pengeluaran per kategori akan muncul otomatis setelah biaya tercatat.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        88,
      ),
      itemCount: report.categoryBreakdowns.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, idx) {
        final b = report.categoryBreakdowns[idx];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      b.category.label,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      AppFormatters.rupiah(b.totalAmount),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFEA580C),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: (b.percentage / 100.0).clamp(0.0, 1.0),
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(6),
                ),
                const SizedBox(height: 6),
                Text(
                  '${b.itemsCount} catatan • ${b.percentage.toStringAsFixed(1)}% dari total pengeluaran',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
