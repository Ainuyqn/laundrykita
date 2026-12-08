import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../providers/database_provider.dart';
import '../../widgets/widgets.dart';
import 'widgets/revenue_bar_chart.dart';

/// Halaman 1: Dashboard Operasional & Keuangan LaundryKita (Fase 5 — 100% Data SQLite Nyata).
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboardAsync = ref.watch(dashboardSummaryProvider);
    final connAsync = ref.watch(connectivityStatusProvider);
    final clockAsync = ref.watch(liveClockProvider);

    final connInfo = connAsync.maybeWhen(
      data: (v) => v,
      orElse: () => ConnectionStateInfo.offline,
    );

    return dashboardAsync.when(
      loading: () => const AppLoadingState(
        message: 'Menghitung ringkasan operasional dari SQLite...',
      ),
      error: (err, _) => AppErrorState(
        title: 'Gagal Memuat Dashboard',
        message: '$err',
        onRetry: () => ref.invalidate(dashboardSummaryProvider),
      ),
      data: (data) {
        final displayClock = clockAsync.maybeWhen(
          data: (dt) => dt,
          orElse: () => data.generatedAt,
        );

        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(dashboardSummaryProvider);
            ref.invalidate(databaseHealthProvider);
            await ref.read(dashboardSummaryProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              // 1. Kartu Header Outlet, Tanggal & Waktu, Status Internet & Sinkronisasi
              _OutletStatusCard(
                data: data,
                connectionInfo: connInfo,
                currentTime: displayClock,
                onNewOrder: () => context.go(AppRoutes.transactions),
                onOpenSyncSettings: () => context.go(AppRoutes.settings),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Pintasan Cepat Pusat Kendali Sistem Khusus Owner
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader(
                        title: 'Pusat Kendali Sistem Owner',
                        subtitle:
                            'Akses cepat manajemen database, file, konfigurasi, monitoring & keamanan',
                        actionLabel: 'Buka Semua',
                        onAction: () => context.go(AppRoutes.ownerControl),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          ActionChip(
                            avatar: const Icon(Icons.storage_rounded, size: 16),
                            label: const Text('Database & File'),
                            onPressed: () => context.go(AppRoutes.ownerControl),
                          ),
                          ActionChip(
                            avatar: const Icon(
                              Icons.monitor_heart_outlined,
                              size: 16,
                            ),
                            label: const Text('Monitoring & Riwayat'),
                            onPressed: () => context.go(AppRoutes.ownerControl),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.security_rounded, size: 16),
                            label: const Text('Keamanan Owner'),
                            onPressed: () => context.go(AppRoutes.ownerControl),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.backup_outlined, size: 16),
                            label: const Text('Backup & Restore'),
                            onPressed: () => context.go(AppRoutes.settings),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),

              // 2. Ringkasan Keuangan & Transaksi Hari Ini + Tagihan Belum Lunas
              SectionHeader(
                title: 'Ringkasan Keuangan Hari Ini',
                subtitle: 'Dihitung langsung dari transaksi, pembayaran & pengeluaran hari ini',
                actionLabel: 'Buka Laporan',
                onAction: () => context.go(AppRoutes.reports),
              ),
              const SizedBox(height: AppSpacing.md),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols =
                      constraints.maxWidth >= AppSpacing.tabletBreakpoint ? 4 : 2;
                  return GridView(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: AppSpacing.md,
                      crossAxisSpacing: AppSpacing.md,
                      mainAxisExtent: 128,
                    ),
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      MetricCard(
                        title: 'Transaksi Hari Ini',
                        value: '${data.todayTransactionsCount} Order',
                        subtitle:
                            'Nilai: ${AppFormatters.rupiah(data.todayOrderValueTotal)}',
                        icon: Icons.receipt_long_rounded,
                        onTap: () => context.go(AppRoutes.orders),
                      ),
                      MetricCard(
                        title: 'Pendapatan Hari Ini',
                        value: AppFormatters.rupiah(data.todayRevenueAmount),
                        subtitle: 'Uang masuk hari ini',
                        icon: Icons.trending_up_rounded,
                        accentColor: const Color(0xFF0F766E),
                        onTap: () => context.go(AppRoutes.payments),
                      ),
                      MetricCard(
                        title: 'Pengeluaran Hari Ini',
                        value: AppFormatters.rupiah(data.todayExpenseAmount),
                        subtitle: 'Biaya operasional',
                        icon: Icons.trending_down_rounded,
                        accentColor: const Color(0xFFEA580C),
                        onTap: () => context.go(AppRoutes.expenses),
                      ),
                      MetricCard(
                        title: 'Tagihan Belum Lunas',
                        value: '${data.unpaidOrdersCount} Nota',
                        subtitle:
                            'Piutang: ${AppFormatters.rupiah(data.unpaidRemainingTotal)}',
                        icon: Icons.assignment_late_outlined,
                        accentColor: const Color(0xFFB91C1C),
                        onTap: () => context.go(AppRoutes.payments),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.xl),

              // 3. Status Antrean Pengerjaan Laundry (4 Tahap Ringkasan Operasional)
              SectionHeader(
                title: 'Status Operasional Pesanan',
                subtitle: 'Pantau beban kerja workshop secara real-time',
                actionLabel: 'Kelola Proses',
                onAction: () => context.go(AppRoutes.process),
              ),
              const SizedBox(height: AppSpacing.md),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols =
                      constraints.maxWidth >= AppSpacing.tabletBreakpoint ? 4 : 2;
                  return GridView(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: AppSpacing.md,
                      crossAxisSpacing: AppSpacing.md,
                      mainAxisExtent: 124,
                    ),
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      MetricCard(
                        title: 'Pesanan Masuk',
                        value: '${data.incomingOrdersCount}',
                        subtitle: 'Diterima / Antre',
                        icon: Icons.inbox_rounded,
                        accentColor: const Color(0xFF0369A1),
                        onTap: () => context.go(AppRoutes.process),
                      ),
                      MetricCard(
                        title: 'Sedang Diproses',
                        value: '${data.processingOrdersCount}',
                        subtitle: 'Cuci / Kering / Setrika',
                        icon: Icons.local_laundry_service_rounded,
                        accentColor: const Color(0xFF4F46E5),
                        onTap: () => context.go(AppRoutes.process),
                      ),
                      MetricCard(
                        title: 'Siap Diambil',
                        value: '${data.readyForPickupCount}',
                        subtitle: 'Menunggu pelanggan',
                        icon: Icons.check_circle_outline_rounded,
                        accentColor: const Color(0xFF047857),
                        onTap: () => context.go(AppRoutes.orders),
                      ),
                      MetricCard(
                        title: 'Sudah Diambil',
                        value: '${data.pickedUpCount}',
                        subtitle: 'Diserahkan / Selesai',
                        icon: Icons.shopping_bag_outlined,
                        accentColor: const Color(0xFF0D9488),
                        onTap: () => context.go(AppRoutes.orders),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.xl),

              // 4. Grafik Pendapatan 7 Hari Terakhir
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader(
                        title: 'Grafik Pendapatan 7 Hari Terakhir',
                        subtitle:
                            'Total 7 hari: ${AppFormatters.rupiah(data.total7DaysRevenue)}',
                      ),
                      const SizedBox(height: AppSpacing.md),
                      RevenueBarChart(points: data.last7DaysRevenue),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),

              // 5. Ringkasan Pesanan Terbaru
              SectionHeader(
                title: 'Pesanan Terbaru',
                subtitle: '5 transaksi laundry terakhir yang tercatat',
                actionLabel: 'Semua Pesanan',
                onAction: () => context.go(AppRoutes.orders),
              ),
              const SizedBox(height: AppSpacing.md),
              if (data.recentOrders.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: AppEmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'Belum Ada Transaksi',
                      subtitle:
                          'Catat pesanan laundry pertama Anda untuk melihat ringkasan pesanan terbaru di sini.',
                      actionLabel: 'Buat Transaksi Baru',
                      onAction: () => context.go(AppRoutes.transactions),
                    ),
                  ),
                )
              else
                Column(
                  children: [
                    for (final order in data.recentOrders) ...[
                      _RecentOrderTile(
                        order: order,
                        onTap: () =>
                            context.go('${AppRoutes.orders}/${order.id}'),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                  ],
                ),
              const SizedBox(height: AppSpacing.xl),

              // 6. Aktivitas Terbaru
              const SectionHeader(
                title: 'Aktivitas Terbaru',
                subtitle:
                    'Jejak pembayaran, perubahan tahapan proses, dan pengeluaran',
              ),
              const SizedBox(height: AppSpacing.md),
              Card(
                child: data.recentActivities.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(AppSpacing.xl),
                        child: Row(
                          children: [
                            Icon(
                              Icons.history_rounded,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                            const SizedBox(width: AppSpacing.md),
                            const Expanded(
                              child: Text(
                                'Belum ada aktivitas operasional tercatat hari ini.',
                              ),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        children: [
                          for (var i = 0; i < data.recentActivities.length; i++) ...[
                            if (i > 0) const Divider(height: 1),
                            _ActivityListTile(item: data.recentActivities[i]),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
          ),
        );
      },
    );
  }
}

class _OutletStatusCard extends StatelessWidget {
  const _OutletStatusCard({
    required this.data,
    required this.connectionInfo,
    required this.currentTime,
    required this.onNewOrder,
    required this.onOpenSyncSettings,
  });

  final DashboardSummaryData data;
  final ConnectionStateInfo connectionInfo;
  final DateTime currentTime;
  final VoidCallback onNewOrder;
  final VoidCallback onOpenSyncSettings;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final SyncStatus effectiveSyncBadge;
    final String syncDetailLabel;
    if (data.failedSyncCount > 0) {
      effectiveSyncBadge = SyncStatus.failed;
      syncDetailLabel = '${data.failedSyncCount} gagal • Ketuk untuk cek';
    } else if (data.pendingSyncCount > 0) {
      effectiveSyncBadge = SyncStatus.pending;
      syncDetailLabel = '${data.pendingSyncCount} menunggu sinkron';
    } else {
      effectiveSyncBadge = SyncStatus.synced;
      syncDetailLabel = data.lastSyncedAt != null
          ? 'Sinkron terakhir: ${AppFormatters.dateTime(data.lastSyncedAt!)}'
          : 'Data lokal siap & aman';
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
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.outletName,
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.access_time_rounded,
                            size: 15,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              AppFormatters.dateTime(currentTime),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilledButton.icon(
                  onPressed: onNewOrder,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Order Baru'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConnectionStatusPill(
                  isOnline: connectionInfo.isOnline,
                  label: connectionInfo.connectionLabel,
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
                  onTap: onOpenSyncSettings,
                  child: SyncStatusBadge(status: effectiveSyncBadge),
                ),
                Text(
                  syncDetailLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentOrderTile extends StatelessWidget {
  const _RecentOrderTile({
    required this.order,
    required this.onTap,
  });

  final OrderModel order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    order.orderNumber,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                    ),
                  ),
                  Text(
                    AppFormatters.rupiah(order.totalAmount),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${order.customerNameSnapshot} • ${AppFormatters.dateTime(order.transactionDate)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  LaundryStatusBadge(status: order.laundryStatus, compact: true),
                  PaymentStatusBadge(status: order.paymentStatus, compact: true),
                  if (order.remainingAmount > 0)
                    Text(
                      'Sisa: ${AppFormatters.rupiah(order.remainingAmount)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFB91C1C),
                      ),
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

class _ActivityListTile extends StatelessWidget {
  const _ActivityListTile({required this.item});

  final DashboardActivityItem item;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color, String prefix) = switch (item.type) {
      DashboardActivityType.payment => (
          Icons.payments_rounded,
          const Color(0xFF0F766E),
          '+',
        ),
      DashboardActivityType.orderStatus => (
          Icons.published_with_changes_rounded,
          const Color(0xFF1D4ED8),
          '',
        ),
      DashboardActivityType.expense => (
          Icons.account_balance_wallet_rounded,
          const Color(0xFFEA580C),
          '-',
        ),
    };

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Icon(icon, color: color, size: 20),
      ),
      title: Text(
        item.title,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
      ),
      subtitle: Text(
        '${item.subtitle}\n${AppFormatters.dateTime(item.timestamp)}',
        style: const TextStyle(fontSize: 12),
      ),
      isThreeLine: true,
      trailing: item.amount != null
          ? Text(
              '$prefix${AppFormatters.rupiah(item.amount!)}',
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
              ),
            )
          : null,
    );
  }
}
