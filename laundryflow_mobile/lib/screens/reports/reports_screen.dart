import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/report_provider.dart';
import '../../providers/session_provider.dart';
import '../../services/report_export_service.dart';
import '../../widgets/widgets.dart';

/// Halaman 9: Laporan Bisnis Lengkap & Ekspor PDF / CSV (Fase 12 — 100% Data SQLite Nyata).
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  bool _isExporting = false;

  Future<void> _pickCustomRange() async {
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
        .read(reportFilterProvider.notifier)
        .setCustomRange(picked.start, picked.end);
  }

  Future<void> _handleExportPdf(ComprehensiveReportBundle report) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      await ReportExportService.previewOrPrintPdf(report);
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Gagal mengekspor PDF: $e');
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _handleExportCsv(ComprehensiveReportBundle report) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final file = await ReportExportService.saveCsvToFile(
        report,
        triggerWebDownload: false,
      );
      if (!mounted) return;
      AppSnackBar.showSuccess(
        context,
        'Berkas CSV berhasil disiapkan: ${file.fileName}',
      );
      await ReportExportService.shareExportedFile(
        file,
        title: 'Laporan LaundryKita (${report.periodType.label})',
      );
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Gagal mengekspor CSV: $e');
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(reportFilterProvider);
    final reportAsync = ref.watch(comprehensiveReportProvider);
    final sessionAsync = ref.watch(activeSessionProvider);

    final canViewReports = sessionAsync.maybeWhen(
      data: (s) => s.user.role.canViewFinancialReports,
      orElse: () => true,
    );

    if (!canViewReports) {
      return AppEmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'Akses Laporan Keuangan Dibatasi',
        subtitle:
            'Hanya Owner dan Admin yang memiliki izin untuk mengakses laporan keuangan dan ekspor data.',
        actionLabel: 'Kembali ke Dashboard',
        onAction: () => context.go(AppRoutes.dashboard),
      );
    }

    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          // 1. Pemilih Periode Laporan (Harian, Mingguan, Bulanan, Tahunan, Kustom)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final pType in [
                        ReportPeriodType.daily,
                        ReportPeriodType.weekly,
                        ReportPeriodType.monthly,
                        ReportPeriodType.yearly,
                      ]) ...[
                        ChoiceChip(
                          label: Text(pType.label),
                          selected: filter.periodType == pType,
                          onSelected: (_) => ref
                              .read(reportFilterProvider.notifier)
                              .setPeriodType(pType),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                      ],
                      ActionChip(
                        avatar: const Icon(Icons.date_range_outlined, size: 16),
                        label: Text(
                          filter.periodType == ReportPeriodType.custom &&
                                  filter.customStart != null &&
                                  filter.customEnd != null
                              ? '${AppFormatters.dateOnly(filter.customStart!)} - ${AppFormatters.dateOnly(filter.customEnd!)}'
                              : 'Rentang Kustom',
                        ),
                        onPressed: _pickCustomRange,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                reportAsync.maybeWhen(
                  data: (report) => Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Periode: ${AppFormatters.dateOnly(report.periodStartLocal)} – ${AppFormatters.dateOnly(report.periodEndInclusiveLocal)}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: 6,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _isExporting
                                ? null
                                : () => _handleExportPdf(report),
                            icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                            label: const Text('PDF'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isExporting
                                ? null
                                : () => _handleExportCsv(report),
                            icon: const Icon(Icons.table_view_outlined, size: 17),
                            label: const Text('CSV / Excel'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  orElse: () => const SizedBox.shrink(),
                ),
              ],
            ),
          ),

          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Keuangan'),
              Tab(text: 'Layanan & Pelanggan'),
              Tab(text: 'Transaksi & Biaya'),
              Tab(text: 'Piutang'),
            ],
          ),

          Expanded(
            child: reportAsync.when(
              loading: () => const AppLoadingState(
                message: 'Menyusun laporan analitik dari SQLite...',
              ),
              error: (err, _) => AppErrorState(
                title: 'Gagal Memuat Laporan',
                message: '$err',
                onRetry: () => ref.invalidate(comprehensiveReportProvider),
              ),
              data: (report) => TabBarView(
                children: [
                  _FinancialOverviewTab(report: report),
                  _ServicesAndCustomersTab(report: report),
                  _TransactionsAndExpensesTab(report: report),
                  _ReceivablesReportTab(report: report),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FinancialOverviewTab extends StatelessWidget {
  const _FinancialOverviewTab({required this.report});

  final ComprehensiveReportBundle report;

  @override
  Widget build(BuildContext context) {
    final isPositiveCashflow = report.netCashflow >= 0;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        GridView(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: AppSpacing.md,
            crossAxisSpacing: AppSpacing.md,
            mainAxisExtent: 126,
          ),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            MetricCard(
              title: 'Pendapatan Masuk',
              value: AppFormatters.rupiah(report.revenueCollectedTotal),
              subtitle: 'Uang diterima periode ini',
              icon: Icons.trending_up_rounded,
              accentColor: const Color(0xFF0F766E),
            ),
            MetricCard(
              title: 'Total Pengeluaran',
              value: AppFormatters.rupiah(report.expenseTotal),
              subtitle: '${report.periodExpenses.length} catatan biaya',
              icon: Icons.trending_down_rounded,
              accentColor: const Color(0xFFEA580C),
            ),
            MetricCard(
              title: 'Arus Kas Bersih',
              value: AppFormatters.rupiah(report.netCashflow),
              subtitle: isPositiveCashflow ? 'Surplus kas' : 'Defisit kas',
              icon: Icons.account_balance_rounded,
              accentColor: isPositiveCashflow
                  ? const Color(0xFF15803D)
                  : const Color(0xFFB91C1C),
            ),
            MetricCard(
              title: 'Nilai Transaksi',
              value: AppFormatters.rupiah(report.grossOrderValueTotal),
              subtitle: '${report.ordersCount} order (Diskon ${AppFormatters.rupiah(report.totalDiscountGiven)})',
              icon: Icons.receipt_long_rounded,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  title: 'Laporan Pembayaran per Metode',
                  subtitle: 'Akumulasi pembayaran masuk berdasarkan metode',
                ),
                const SizedBox(height: AppSpacing.md),
                for (var i = 0; i < report.paymentMethodBreakdowns.length; i++) ...[
                  if (i > 0) const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '${report.paymentMethodBreakdowns[i].method.label} (${report.paymentMethodBreakdowns[i].transactionsCount}x)',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        AppFormatters.rupiah(
                          report.paymentMethodBreakdowns[i].totalAmount,
                        ),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ServicesAndCustomersTab extends StatelessWidget {
  const _ServicesAndCustomersTab({required this.report});

  final ComprehensiveReportBundle report;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        const SectionHeader(
          title: 'Layanan Paling Banyak Digunakan',
          subtitle: 'Diurutkan berdasarkan frekuensi pemakaian dan nilai omzet',
        ),
        const SizedBox(height: AppSpacing.md),
        if (report.topServices.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Text('Belum ada layanan digunakan pada periode ini.'),
            ),
          )
        else
          for (final svc in report.topServices) ...[
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: colorScheme.primaryContainer,
                  child: Text(
                    '${svc.usageCount}x',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                title: Text(
                  svc.serviceName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  svc.unitType == ServiceUnitType.kg
                      ? 'Total volume: ${AppFormatters.weight(svc.totalWeightKg)}'
                      : 'Total barang: ${svc.totalQuantityPcs} pcs',
                ),
                trailing: Text(
                  AppFormatters.rupiah(svc.totalSubtotalAmount),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: colorScheme.primary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        const SizedBox(height: AppSpacing.lg),
        const SectionHeader(
          title: 'Laporan Pelanggan',
          subtitle: 'Kontribusi transaksi pelanggan pada periode terpilih',
        ),
        const SizedBox(height: AppSpacing.md),
        if (report.topCustomers.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Text('Belum ada transaksi pelanggan pada periode ini.'),
            ),
          )
        else
          for (final c in report.topCustomers) ...[
            Card(
              child: ListTile(
                onTap: () =>
                    context.go('${AppRoutes.customers}/${c.customerId}'),
                leading: const Icon(Icons.person_outline_rounded),
                title: Text(
                  c.customerName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${c.customerPhone} • ${c.ordersCount} pesanan'
                  '${c.totalRemainingAmount > 0 ? ' • Piutang ${AppFormatters.rupiah(c.totalRemainingAmount)}' : ''}',
                ),
                trailing: Text(
                  AppFormatters.rupiah(c.totalOrderAmount),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
      ],
    );
  }
}

class _TransactionsAndExpensesTab extends StatelessWidget {
  const _TransactionsAndExpensesTab({required this.report});

  final ComprehensiveReportBundle report;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        SectionHeader(
          title: 'Daftar Transaksi Periode (${report.periodOrders.length})',
        ),
        const SizedBox(height: AppSpacing.sm),
        if (report.periodOrders.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Text('Tidak ada transaksi pada periode ini.'),
            ),
          )
        else
          for (final o in report.periodOrders) ...[
            Card(
              child: ListTile(
                onTap: () => context.go('${AppRoutes.orders}/${o.id}'),
                title: Text(
                  '${o.orderNumber} • ${o.customerNameSnapshot}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${AppFormatters.dateTime(o.transactionDate)} • ${o.laundryStatus.label} (${o.paymentStatus.label})',
                ),
                trailing: Text(
                  AppFormatters.rupiah(o.totalAmount),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
        const SizedBox(height: AppSpacing.lg),
        SectionHeader(
          title: 'Daftar Pengeluaran Periode (${report.periodExpenses.length})',
        ),
        const SizedBox(height: AppSpacing.sm),
        if (report.periodExpenses.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Text('Tidak ada pengeluaran pada periode ini.'),
            ),
          )
        else
          for (final e in report.periodExpenses) ...[
            Card(
              child: ListTile(
                title: Text(
                  e.title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${e.category.label} • ${AppFormatters.dateOnly(e.expenseDate)}',
                ),
                trailing: Text(
                  '- ${AppFormatters.rupiah(e.amount)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFEA580C),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
      ],
    );
  }
}

class _ReceivablesReportTab extends StatelessWidget {
  const _ReceivablesReportTab({required this.report});

  final ComprehensiveReportBundle report;

  @override
  Widget build(BuildContext context) {
    if (report.receivableOrders.isEmpty) {
      return const AppEmptyState(
        icon: Icons.verified_outlined,
        title: 'Tidak Ada Piutang Aktif',
        subtitle: 'Seluruh transaksi pelanggan saat ini sudah berstatus Lunas.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: report.receivableOrders.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, idx) {
        final o = report.receivableOrders[idx];
        return Card(
          child: ListTile(
            onTap: () => context.go('${AppRoutes.orders}/${o.id}'),
            title: Text(
              '${o.orderNumber} • ${o.customerNameSnapshot}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              'HP: ${o.customerPhoneSnapshot} • Total ${AppFormatters.rupiah(o.totalAmount)} (Dibayar ${AppFormatters.rupiah(o.paidAmount)})',
            ),
            trailing: Text(
              AppFormatters.rupiah(o.remainingAmount),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: Color(0xFFB91C1C),
              ),
            ),
          ),
        );
      },
    );
  }
}
