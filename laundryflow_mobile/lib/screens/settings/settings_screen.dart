import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/backup_provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/order_provider.dart';
import '../../providers/process_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/sync_provider.dart';
import '../../providers/theme_provider.dart';
import '../../widgets/widgets.dart';

/// Halaman 10: Pengaturan Aplikasi, Tema, Sinkronisasi Cloud, Diagnostik SQLite & Backup.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final dbHealthAsync = ref.watch(databaseHealthProvider);
    final syncSummary = ref.watch(syncHeaderSummaryProvider);
    final syncOverviewAsync = ref.watch(syncOverviewStatsProvider);
    final syncControllerState = ref.watch(syncControllerProvider);
    final backupStatusAsync = ref.watch(backupStatusOverviewProvider);
    final backupControllerState = ref.watch(backupControllerProvider);
    final strictAsync = ref.watch(strictStatusTransitionProvider);
    final receiptProfileAsync = ref.watch(businessReceiptProfileProvider);
    final sessionAsync = ref.watch(activeSessionProvider);
    final canManageSettings = sessionAsync.maybeWhen(
      data: (s) => s.user.role.canManageSettings,
      orElse: () => true,
    );
    final isSyncRunning = syncControllerState.isLoading;
    final isBackupRunning = backupControllerState.isLoading;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: receiptProfileAsync.maybeWhen(
              data: (profile) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    title: 'Identitas Usaha & Kop Nota',
                    subtitle:
                        'Dicetak pada header dan footer seluruh Nota PDF & Laporan',
                    actionLabel: canManageSettings ? 'Ubah' : null,
                    onAction: canManageSettings
                        ? () => _showEditBusinessProfileDialog(
                              context,
                              ref,
                              profile.businessName,
                              profile.businessAddress,
                              profile.businessPhone,
                              profile.receiptFooter,
                            )
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _InfoRow(label: 'Nama Usaha', value: profile.businessName),
                  _InfoRow(label: 'Alamat', value: profile.businessAddress),
                  _InfoRow(label: 'No. HP Nota', value: profile.businessPhone),
                ],
              ),
              orElse: () => const Text('Memuat profil usaha...'),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Kartu Sinkronisasi Offline-Online (Fase 16)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: syncOverviewAsync.when(
              loading: () => const AppLoadingState(
                message: 'Memuat status sinkronisasi cloud...',
              ),
              error: (err, _) => AppErrorState(
                title: 'Gagal Memuat Status Sinkronisasi',
                message: '$err',
                onRetry: () => ref.invalidate(syncOverviewStatsProvider),
              ),
              data: (syncStats) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    title: 'Sinkronisasi Cloud & Server Laravel',
                    subtitle:
                        'Sinkronisasi dua arah idempoten (Outbox Push + Delta Pull)',
                    actionLabel: canManageSettings ? 'Atur Server' : null,
                    onAction: canManageSettings
                        ? () => _showConfigureServerSheet(
                              context,
                              ref,
                              syncStats.configuredServerUrl,
                            )
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _InfoRow(
                    label: 'URL Server API',
                    value: syncStats.configuredServerUrl.isEmpty
                        ? 'Belum diatur (Mode Lokal Mandiri)'
                        : syncStats.configuredServerUrl,
                  ),
                  _InfoRow(
                    label: 'Sesi Token Sanctum',
                    value: syncStats.hasRemoteToken
                        ? 'Terhubung (Aktif)'
                        : 'Belum Login Online',
                  ),
                  _InfoRow(
                    label: 'Kode Perangkat',
                    value: syncStats.deviceCode,
                  ),
                  _InfoRow(
                    label: 'Sinkronisasi Terakhir',
                    value: syncStats.lastSyncedAt != null
                        ? AppFormatters.dateTime(syncStats.lastSyncedAt!)
                        : 'Belum pernah disinkronkan',
                  ),
                  _InfoRow(
                    label: 'Antrean Menunggu Kirim',
                    value: '${syncStats.pendingCount} item',
                  ),
                  if (syncStats.failedCount > 0)
                    _InfoRow(
                      label: 'Menunggu Coba Ulang (Retry)',
                      value: '${syncStats.failedCount} item',
                    ),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      FilledButton.icon(
                        onPressed: isSyncRunning
                            ? null
                            : () async {
                                final result = await ref
                                    .read(syncControllerProvider.notifier)
                                    .syncNow(forceManualRetry: true);
                                if (!context.mounted) return;
                                if (!result.executed) {
                                  AppSnackBar.showInfo(
                                    context,
                                    result.humanReadableSummary,
                                  );
                                } else if (result.hasErrors) {
                                  AppSnackBar.showError(
                                    context,
                                    result.humanReadableSummary,
                                  );
                                } else {
                                  AppSnackBar.showSuccess(
                                    context,
                                    result.humanReadableSummary,
                                  );
                                }
                              },
                        icon: isSyncRunning
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.cloud_sync_rounded, size: 18),
                        label: Text(
                          isSyncRunning
                              ? 'Menyinkronkan...'
                              : 'Sinkronkan Sekarang',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _showSyncLogsSheet(
                          context,
                          syncStats.recentLogs,
                        ),
                        icon: const Icon(Icons.history_rounded, size: 18),
                        label: Text(
                          'Log Sinkronisasi (${syncStats.recentLogs.length})',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Kartu Backup & Pemulihan Data Lokal (Fase 17)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: backupStatusAsync.when(
              loading: () => const AppLoadingState(
                message: 'Memeriksa cadangan data lokal...',
              ),
              error: (err, _) => AppErrorState(
                title: 'Gagal Memuat Status Backup',
                message: '$err',
                onRetry: () => ref.invalidate(backupStatusOverviewProvider),
              ),
              data: (backupInfo) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(
                    title: 'Backup & Pemulihan Data Lokal',
                    subtitle:
                        'Cadangkan seluruh database SQLite secara offline lengkap dengan verifikasi SHA-256',
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _InfoRow(
                    label: 'Waktu Backup Terakhir',
                    value: backupInfo.lastBackupAt != null
                        ? AppFormatters.dateTime(backupInfo.lastBackupAt!)
                        : 'Belum pernah dibackup',
                  ),
                  if (backupInfo.lastRestoredAt != null)
                    _InfoRow(
                      label: 'Pemulihan Terakhir',
                      value: AppFormatters.dateTime(
                        backupInfo.lastRestoredAt!,
                      ),
                    ),
                  _InfoRow(
                    label: 'Berkas Cadangan Lokal',
                    value: '${backupInfo.savedFiles.length} berkas (.json)',
                  ),
                  const _InfoRow(
                    label: 'Proteksi Integritas',
                    value: 'SHA-256 + Transaksi Atomik',
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      FilledButton.icon(
                        onPressed: isBackupRunning
                            ? null
                            : () async {
                                try {
                                  final created = await ref
                                      .read(backupControllerProvider.notifier)
                                      .createLocalBackup();
                                  if (!context.mounted) return;
                                  AppSnackBar.showSuccess(
                                    context,
                                    'Backup berhasil disimpan (${created.totalRecords} baris data).',
                                  );
                                } catch (e) {
                                  if (!context.mounted) return;
                                  AppSnackBar.showError(
                                    context,
                                    'Gagal membuat backup: $e',
                                  );
                                }
                              },
                        icon: const Icon(Icons.backup_outlined, size: 18),
                        label: const Text('Buat Backup Lokal'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: isBackupRunning
                            ? null
                            : () async {
                                try {
                                  await ref
                                      .read(backupControllerProvider.notifier)
                                      .createAndShareBackup();
                                } catch (e) {
                                  if (!context.mounted) return;
                                  AppSnackBar.showError(
                                    context,
                                    'Gagal membagikan backup: $e',
                                  );
                                }
                              },
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: const Text('Bagikan Backup'),
                      ),
                      if (canManageSettings)
                        OutlinedButton.icon(
                          onPressed: isBackupRunning
                              ? null
                              : () => _showRestoreBackupSheet(
                                    context,
                                    ref,
                                    backupInfo.savedFiles,
                                  ),
                          icon: const Icon(
                            Icons.settings_backup_restore_rounded,
                            size: 18,
                          ),
                          label: const Text('Pulihkan Data'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  title: 'Tampilan & Mode Tema',
                  subtitle:
                      'Pilih tampilan Terang, Gelap, atau mengikuti sistem Android',
                ),
                const SizedBox(height: AppSpacing.md),
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: Icon(Icons.light_mode_outlined),
                      label: Text('Terang'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: Icon(Icons.dark_mode_outlined),
                      label: Text('Gelap'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: Icon(Icons.brightness_auto_outlined),
                      label: Text('Sistem'),
                    ),
                  ],
                  selected: {themeMode},
                  onSelectionChanged: (selection) {
                    final chosen = selection.first;
                    ref.read(themeModeProvider.notifier).setThemeMode(chosen);
                    AppSnackBar.showSuccess(
                      context,
                      'Mode tampilan berhasil diperbarui.',
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  title: 'Aturan Alur Kerja Proses Laundry',
                  subtitle:
                      'Konfigurasi perpindahan 9 tahapan status pengerjaan di workshop',
                ),
                const SizedBox(height: AppSpacing.xs),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Mode Transisi Status Berurutan Ketat',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Jika aktif, status hanya boleh maju satu demi satu tanpa melompati tahapan',
                  ),
                  value:
                      strictAsync.maybeWhen(data: (v) => v, orElse: () => false),
                  onChanged: canManageSettings
                      ? (val) async {
                          await ref
                              .read(orderControllerProvider)
                              .setStrictStatusTransition(val);
                          if (context.mounted) {
                            AppSnackBar.showSuccess(
                              context,
                              val
                                  ? 'Mode berurutan ketat diaktifkan.'
                                  : 'Mode transisi fleksibel diaktifkan.',
                            );
                          }
                        }
                      : null,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: dbHealthAsync.when(
              loading: () =>
                  const AppLoadingState(message: 'Memeriksa database lokal...'),
              error: (err, _) => AppErrorState(
                title: 'Kesalahan SQLite',
                message: '$err',
                onRetry: () => ref.invalidate(databaseHealthProvider),
              ),
              data: (summary) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    title: 'Diagnostik Database Lokal SQLite',
                    subtitle: 'Engine SQLite Offline-First',
                    actionLabel: 'Segarkan',
                    onAction: () {
                      ref.invalidate(databaseHealthProvider);
                      ref.invalidate(syncOverviewStatsProvider);
                      AppSnackBar.showInfo(
                        context,
                        'Status database SQLite berhasil dimuat ulang.',
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _InfoRow(
                    label: 'Status Jaringan',
                    value: syncSummary.connectionLabel,
                  ),
                  _InfoRow(
                    label: 'Tabel SQLite Aktif',
                    value: '${summary.tableCount} tabel',
                  ),
                  _InfoRow(
                    label: 'Layanan Terdaftar',
                    value: '${summary.servicesCount} layanan',
                  ),
                  _InfoRow(
                    label: 'Antrean Sinkronisasi',
                    value: '${summary.pendingSyncCount} item',
                  ),
                  const SizedBox(height: AppSpacing.md),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final confirmed = await AppConfirmDialog.show(
                        context,
                        title: 'Reset Preferensi Tema?',
                        message:
                            'Tampilan aplikasi akan dikembalikan ke Mode Terang default tanpa mengubah data transaksi di SQLite.',
                        confirmLabel: 'Reset Tema',
                      );
                      if (confirmed && context.mounted) {
                        await ref
                            .read(themeModeProvider.notifier)
                            .setThemeMode(ThemeMode.light);
                        if (context.mounted) {
                          AppSnackBar.showSuccess(
                            context,
                            'Tema dikembalikan ke Mode Terang.',
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    label: const Text('Reset Preferensi Tampilan'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showConfigureServerSheet(
  BuildContext context,
  WidgetRef ref,
  String currentUrl,
) async {
  final urlCtrl = TextEditingController(text: currentUrl);
  bool isTesting = false;

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final inset = MediaQuery.viewInsetsOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.xl + inset,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Konfigurasi Server API Laravel',
                  style: Theme.of(ctx)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Masukkan alamat server Laravel (contoh: http://10.0.2.2:8000 pada emulator atau https://api.laundryanda.id). Kosongkan untuk mode offline penuh.',
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: urlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'URL Dasar Server API',
                    hintText: 'http://10.0.2.2:8000',
                    prefixIcon: Icon(Icons.dns_outlined),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                FilledButton.icon(
                  onPressed: isTesting
                      ? null
                      : () async {
                          setSheetState(() => isTesting = true);
                          final cleanUrl = urlCtrl.text.trim();
                          final healthy = await ref
                              .read(syncControllerProvider.notifier)
                              .updateAndTestServerUrl(cleanUrl);
                          if (ctx.mounted) {
                            Navigator.of(ctx).pop(healthy);
                          }
                        },
                  icon: isTesting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(
                    isTesting
                        ? 'Menyimpan & Menguji...'
                        : 'Simpan & Uji Koneksi Server',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  final savedText = urlCtrl.text.trim();
  urlCtrl.dispose();

  if (result != null && context.mounted) {
    if (savedText.isEmpty) {
      AppSnackBar.showInfo(
        context,
        'URL Server dikosongkan. Aplikasi berjalan dalam Mode Lokal Mandiri.',
      );
    } else if (result) {
      AppSnackBar.showSuccess(
        context,
        'URL Server tersimpan & endpoint /api/v1/health merespons aktif!',
      );
    } else {
      AppSnackBar.showInfo(
        context,
        'URL Server tersimpan lokal, namun server belum dapat dijangkau saat ini.',
      );
    }
  }
}

Future<void> _showSyncLogsSheet(
  BuildContext context,
  List<SyncLogModel> logs,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        minChildSize: 0.4,
        builder: (ctx, scrollCtrl) => Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Riwayat Log Sinkronisasi Terbaru',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Expanded(
                child: logs.isEmpty
                    ? const AppEmptyState(
                        icon: Icons.cloud_done_outlined,
                        title: 'Belum Ada Riwayat Sinkronisasi',
                        subtitle:
                            'Log pengiriman data ke server Laravel akan tercatat otomatis di sini.',
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        itemCount: logs.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (ctx, index) {
                          final item = logs[index];
                          final isFailed = item.status == 'failed';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: isFailed
                                  ? cs.errorContainer
                                  : cs.primaryContainer,
                              child: Icon(
                                isFailed
                                    ? Icons.sync_problem_rounded
                                    : Icons.cloud_done_rounded,
                                color: isFailed
                                    ? cs.onErrorContainer
                                    : cs.onPrimaryContainer,
                                size: 20,
                              ),
                            ),
                            title: Text(
                              '${item.entityType} • ${item.action.toUpperCase()}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              isFailed
                                  ? '${AppFormatters.dateTime(item.updatedAt)} • Retry #${item.retryCount}: ${item.errorMessage ?? "Gagal"}'
                                  : '${AppFormatters.dateTime(item.updatedAt)} • Status: ${item.status}',
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _showEditBusinessProfileDialog(
  BuildContext context,
  WidgetRef ref,
  String currentName,
  String currentAddr,
  String currentPhone,
  String currentFooter,
) async {
  final nameCtrl = TextEditingController(text: currentName);
  final addrCtrl = TextEditingController(text: currentAddr);
  final phoneCtrl = TextEditingController(text: currentPhone);
  final footerCtrl = TextEditingController(text: currentFooter);

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      final inset = MediaQuery.viewInsetsOf(ctx).bottom;
      return Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl + inset,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ubah Identitas Usaha & Nota',
                style: Theme.of(ctx)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Nama Usaha *'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: addrCtrl,
                decoration: const InputDecoration(labelText: 'Alamat Usaha'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration:
                    const InputDecoration(labelText: 'Nomor HP / WA Nota'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: footerCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Pesan Kaki Nota'),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: () async {
                  if (nameCtrl.text.trim().length < 2) return;
                  await ref
                      .read(settingsControllerProvider)
                      .updateBusinessProfile(
                        businessName: nameCtrl.text,
                        businessAddress: addrCtrl.text,
                        businessPhone: phoneCtrl.text,
                        receiptFooter: footerCtrl.text,
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('Simpan Identitas Nota'),
              ),
            ],
          ),
        ),
      );
    },
  );

  nameCtrl.dispose();
  addrCtrl.dispose();
  phoneCtrl.dispose();
  footerCtrl.dispose();

  if (saved == true && context.mounted) {
    AppSnackBar.showSuccess(context, 'Identitas usaha & nota diperbarui.');
  }
}

Future<void> _showRestoreBackupSheet(
  BuildContext context,
  WidgetRef ref,
  List<SavedBackupFileEntry> savedFiles,
) async {
  Future<void> confirmAndExecuteRestore(
    BuildContext hostContext,
    String rawJson,
    String sourceLabel,
    ValidatedBackupPreview preview,
  ) async {
    final confirmed = await AppConfirmDialog.show(
      hostContext,
      title: 'Pulihkan Database dari Backup?',
      message:
          'Sumber: $sourceLabel\n'
          'Outlet: ${preview.outletName}\n'
          'Dibuat: ${AppFormatters.dateTime(preview.createdAt)}\n'
          'Isi: ${preview.customersCount} pelanggan, ${preview.ordersCount} pesanan, ${preview.paymentsCount} pembayaran (${preview.totalRecords} total baris).\n\n'
          'Checksum SHA-256 terverifikasi valid. Data lokal saat ini akan digantikan secara atomik.',
      confirmLabel: 'Ya, Pulihkan Sekarang',
      isDestructive: true,
    );
    if (!confirmed || !hostContext.mounted) return;

    try {
      final restored = await ref
          .read(backupControllerProvider.notifier)
          .restoreFromRawJson(rawJson);
      if (hostContext.mounted) {
        AppSnackBar.showSuccess(
          hostContext,
          'Pemulihan berhasil! ${restored.totalRecords} baris data telah dikembalikan secara utuh.',
        );
      }
    } catch (e) {
      if (hostContext.mounted) {
        AppSnackBar.showError(hostContext, 'Pemulihan dibatalkan: $e');
      }
    }
  }

  final selectedPayload = await showModalBottomSheet<
      (String rawJson, String label, ValidatedBackupPreview preview)>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      maxChildSize: 0.9,
      minChildSize: 0.4,
      builder: (ctx, scrollCtrl) => Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Pulihkan (Restore) Cadangan Data',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'Pilih berkas cadangan `.json` dari daftar lokal di bawah atau impor berkas eksternal melalui File Manager.',
            ),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              onPressed: () async {
                try {
                  final picked = await ref
                      .read(localBackupServiceProvider)
                      .pickAndValidateExternalBackup();
                  if (picked != null && ctx.mounted) {
                    Navigator.of(ctx).pop(picked);
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    AppSnackBar.showError(ctx, '$e');
                  }
                }
              },
              icon: const Icon(Icons.folder_open_rounded),
              label: const Text('Pilih Berkas Backup (.json) dari Penyimpanan'),
            ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              child: savedFiles.isEmpty
                  ? const AppEmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: 'Belum Ada Berkas Cadangan Lokal',
                      subtitle:
                          'Gunakan tombol "Buat Backup Lokal" atau pilih berkas .json eksternal di atas.',
                    )
                  : ListView.separated(
                      controller: scrollCtrl,
                      itemCount: savedFiles.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (ctx, index) {
                        final entry = savedFiles[index];
                        final kb = (entry.sizeBytes / 1024).toStringAsFixed(1);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.description_outlined),
                          title: Text(
                            entry.fileName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${AppFormatters.dateTime(entry.modifiedAt)} • $kb KB',
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: () async {
                              try {
                                final raw = await entry.file.readAsString();
                                final preview = ref
                                    .read(localBackupServiceProvider)
                                    .validateBackupJson(raw);
                                if (ctx.mounted) {
                                  Navigator.of(ctx).pop((
                                    raw,
                                    entry.fileName,
                                    preview,
                                  ));
                                }
                              } catch (e) {
                                if (ctx.mounted) {
                                  AppSnackBar.showError(ctx, '$e');
                                }
                              }
                            },
                            child: const Text('Pilih'),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );

  if (selectedPayload != null && context.mounted) {
    final (rawJson, label, preview) = selectedPayload;
    await confirmAndExecuteRestore(context, rawJson, label, preview);
  }
}
