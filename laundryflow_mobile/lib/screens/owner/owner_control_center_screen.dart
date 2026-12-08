import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../core/utils/formatters.dart';
import '../../models/models.dart';
import '../../providers/backup_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/settings_provider.dart';
import '../../repositories/auth_repository.dart';
import '../../widgets/widgets.dart';

/// Pusat Kendali Khusus Pemilik Utama (OWNER ONLY):
/// Mengintegrasikan Manajemen Aplikasi, Manajemen Konfigurasi, Manajemen Database,
/// Manajemen File & Backup, Monitoring Aktivitas & Riwayat Perubahan, serta Manajemen Keamanan.
class OwnerControlCenterScreen extends ConsumerStatefulWidget {
  const OwnerControlCenterScreen({super.key});

  @override
  ConsumerState<OwnerControlCenterScreen> createState() =>
      _OwnerControlCenterScreenState();
}

class _OwnerControlCenterScreenState
    extends ConsumerState<OwnerControlCenterScreen> {
  bool _isBusy = false;

  Future<void> _runDbMaintenance() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final (ok, tablesCount) = await ref
          .read(authRepositoryProvider)
          .runDatabaseMaintenance();
      ref.invalidate(ownerSystemControlProvider);
      ref.invalidate(databaseHealthProvider);
      if (!mounted) return;
      if (ok) {
        AppSnackBar.showSuccess(
          context,
          'Pemeriksaan Foreign Key ($tablesCount tabel) OK & optimasi VACUUM selesai.',
        );
      } else {
        AppSnackBar.showError(
          context,
          'Ditemukan peringatan integritas relasi pada database.',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Pemeliharaan database gagal: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _showEditConfigDialog(
    String key,
    String currentValue,
  ) async {
    final ctrl = TextEditingController(text: currentValue);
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ubah Konfigurasi: $key',
                style: Theme.of(ctx)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: ctrl,
                decoration: InputDecoration(
                  labelText: 'Nilai Konfigurasi ($key)',
                  prefixIcon: const Icon(Icons.tune_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: () async {
                  try {
                    await ref
                        .read(authRepositoryProvider)
                        .updateSystemConfiguration(
                          key: key,
                          value: ctrl.text,
                        );
                    ref.invalidate(ownerSystemControlProvider);
                    ref.invalidate(businessReceiptProfileProvider);
                    ref.invalidate(configuredApiBaseUrlProvider);
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  } on AuthValidationException catch (e) {
                    if (ctx.mounted) AppSnackBar.showError(ctx, e.message);
                  }
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('Simpan Konfigurasi'),
              ),
            ],
          ),
        );
      },
    );
    ctrl.dispose();
    if (saved == true && mounted) {
      AppSnackBar.showSuccess(context, 'Konfigurasi "$key" berhasil disimpan.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controlAsync = ref.watch(ownerSystemControlProvider);

    return DefaultTabController(
      length: 5,
      child: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(
                  icon: Icon(Icons.apps_rounded, size: 18),
                  text: 'Aplikasi & Konfigurasi',
                ),
                Tab(
                  icon: Icon(Icons.storage_rounded, size: 18),
                  text: 'Manajemen Database',
                ),
                Tab(
                  icon: Icon(Icons.folder_copy_outlined, size: 18),
                  text: 'File & Backup',
                ),
                Tab(
                  icon: Icon(Icons.monitor_heart_outlined, size: 18),
                  text: 'Monitoring & Riwayat',
                ),
                Tab(
                  icon: Icon(Icons.security_rounded, size: 18),
                  text: 'Manajemen Keamanan',
                ),
              ],
            ),
          ),
          Expanded(
            child: controlAsync.when(
              loading: () => const AppLoadingState(
                message: 'Memuat Pusat Kendali Sistem Owner...',
              ),
              error: (err, _) => AppErrorState(
                title: 'Gagal Memuat Pusat Kendali',
                message: '$err',
                onRetry: () => ref.invalidate(ownerSystemControlProvider),
              ),
              data: (bundle) => TabBarView(
                children: [
                  _buildAppsAndConfigTab(context, bundle),
                  _buildDatabaseTab(context, bundle),
                  _buildFilesAndBackupTab(context, bundle),
                  _buildMonitoringAndHistoryTab(context, bundle),
                  _buildSecurityTab(context, bundle),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppsAndConfigTab(
    BuildContext context,
    OwnerSystemControlBundle bundle,
  ) {
    const editableKeys = {
      'business_name',
      'business_address',
      'business_phone',
      'receipt_footer',
      'device_code',
      'multi_device_order_code',
      'strict_status_transition',
      'session_timeout_minutes',
      'api_base_url',
    };

    final operationalModules = AppRoutes.allMenus
        .where((m) => m.path != AppRoutes.ownerControl)
        .toList();

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  title: 'Manajemen Modul Aplikasi LaundryKita',
                  subtitle:
                      'Seluruh modul operasional berada di bawah kendali tunggal Owner',
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final menu in operationalModules)
                      ActionChip(
                        avatar: Icon(menu.icon, size: 18),
                        label: Text(menu.title),
                        onPressed: () => context.go(menu.path),
                      ),
                  ],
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
                SectionHeader(
                  title: 'Manajemen Konfigurasi Sistem',
                  subtitle:
                      'Parameter aktif yang tersimpan di tabel settings SQLite',
                  actionLabel: 'Pengaturan UI',
                  onAction: () => context.go(AppRoutes.settings),
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final entry in bundle.configEntries.entries) ...[
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      entry.key,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      entry.value.isEmpty ? '(kosong)' : entry.value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: editableKeys.contains(entry.key)
                        ? IconButton(
                            tooltip: 'Ubah ${entry.key}',
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: () =>
                                _showEditConfigDialog(entry.key, entry.value),
                          )
                        : const Icon(Icons.lock_outline_rounded, size: 16),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDatabaseTab(
    BuildContext context,
    OwnerSystemControlBundle bundle,
  ) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  title: 'Kesehatan & Pemeliharaan Database SQLite',
                  subtitle:
                      'Skema v${bundle.schemaVersion} • ${bundle.totalTablesCount} Tabel Terkelola • ${bundle.totalRowsAcrossTables} Total Baris',
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Icon(
                      bundle.foreignKeyIntegrityOk
                          ? Icons.check_circle_rounded
                          : Icons.warning_amber_rounded,
                      color: bundle.foreignKeyIntegrityOk
                          ? const Color(0xFF15803D)
                          : const Color(0xFFB91C1C),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        bundle.foreignKeyIntegrityOk
                            ? 'Integritas Relasi Foreign Key: VALID (100% Konsisten)'
                            : 'Peringatan: Ditemukan ketidaksesuaian relasi Foreign Key',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                FilledButton.icon(
                  onPressed: _isBusy ? null : _runDbMaintenance,
                  icon: const Icon(Icons.build_circle_outlined, size: 18),
                  label: Text(
                    _isBusy
                        ? 'Memeriksa & Mengoptimalkan...'
                        : 'Cek Integritas FK & Optimalkan (VACUUM)',
                  ),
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
                  title: 'Rincian Baris Seluruh Tabel Database',
                  subtitle: 'Data langsung dari engine SQLite aktif',
                ),
                const SizedBox(height: AppSpacing.sm),
                for (var i = 0; i < bundle.tableStats.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.table_chart_outlined, size: 20),
                    title: Text(
                      bundle.tableStats[i].tableName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    trailing: Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('${bundle.tableStats[i].rowCount} baris'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilesAndBackupTab(
    BuildContext context,
    OwnerSystemControlBundle bundle,
  ) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  title: 'Backup & Pemulihan Cepat Owner',
                  subtitle:
                      'Cadangan terenkripsi integritas SHA-256 (14 tabel lengkap)',
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  bundle.lastBackupAt != null
                      ? 'Backup Terakhir: ${AppFormatters.dateTime(bundle.lastBackupAt!)}'
                      : 'Backup Terakhir: Belum pernah dibuat',
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FilledButton.icon(
                      onPressed: () async {
                        final res = await ref
                            .read(backupControllerProvider.notifier)
                            .createLocalBackup();
                        ref.invalidate(ownerSystemControlProvider);
                        if (!context.mounted) return;
                        AppSnackBar.showSuccess(
                          context,
                          'Berkas backup dibuat: ${res.file.fileName} (${res.totalRecords} baris).',
                        );
                      },
                      icon: const Icon(Icons.backup_outlined, size: 18),
                      label: const Text('Buat Backup Sekarang'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go(AppRoutes.settings),
                      icon: const Icon(
                        Icons.settings_backup_restore_rounded,
                        size: 18,
                      ),
                      label: const Text('Menu Restore & Pengaturan'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go(AppRoutes.reports),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: const Text('Ekspor Laporan PDF/CSV'),
                    ),
                  ],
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
                SectionHeader(
                  title:
                      'Manajemen File Cadangan (${bundle.managedFiles.length})',
                  subtitle:
                      'Daftar berkas .json cadangan yang tersimpan di penyimpanan lokal / browser',
                ),
                const SizedBox(height: AppSpacing.sm),
                if (bundle.managedFiles.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                    child: Text(
                      'Belum ada berkas cadangan tersimpan. Klik "Buat Backup Sekarang" di atas.',
                    ),
                  )
                else
                  for (var i = 0; i < bundle.managedFiles.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.description_outlined),
                      title: Text(
                        bundle.managedFiles[i].fileName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${AppFormatters.dateTime(bundle.managedFiles[i].modifiedAt)} • ${(bundle.managedFiles[i].sizeBytes / 1024).toStringAsFixed(1)} KB',
                      ),
                      trailing: IconButton(
                        tooltip: 'Bagikan / Unduh Berkas',
                        icon: const Icon(Icons.download_rounded),
                        onPressed: () => ref
                            .read(backupControllerProvider.notifier)
                            .shareExistingFile(bundle.managedFiles[i]),
                      ),
                    ),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMonitoringAndHistoryTab(
    BuildContext context,
    OwnerSystemControlBundle bundle,
  ) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  title:
                      'Monitoring Aktivitas Keamanan (${bundle.securityAuditLogs.length})',
                  subtitle:
                      'Log login, penguncian brute-force, perubahan password, dan konfigurasi Owner',
                ),
                const SizedBox(height: AppSpacing.sm),
                if (bundle.securityAuditLogs.isEmpty)
                  const Text('Belum ada catatan audit keamanan.')
                else
                  for (var i = 0; i < bundle.securityAuditLogs.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        bundle.securityAuditLogs[i].severity == 'INFO'
                            ? Icons.verified_user_outlined
                            : Icons.gpp_maybe_rounded,
                        color: bundle.securityAuditLogs[i].severity == 'INFO'
                            ? cs.primary
                            : cs.error,
                      ),
                      title: Text(
                        bundle.securityAuditLogs[i].eventType,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${AppFormatters.dateTime(bundle.securityAuditLogs[i].createdAt)} — ${bundle.securityAuditLogs[i].description}',
                      ),
                    ),
                  ],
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
                SectionHeader(
                  title:
                      'Riwayat Perubahan Status Pesanan (${bundle.recentOrderChanges.length})',
                  subtitle:
                      'Jejak audit transisi 9 tahapan pengerjaan pesanan laundry',
                ),
                const SizedBox(height: AppSpacing.sm),
                if (bundle.recentOrderChanges.isEmpty)
                  const Text('Belum ada riwayat perubahan status pesanan.')
                else
                  for (var i = 0;
                      i < bundle.recentOrderChanges.length;
                      i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history_rounded, size: 20),
                      title: Text(
                        '${bundle.recentOrderChanges[i].previousStatus?.label ?? "Baru"} → ${bundle.recentOrderChanges[i].newStatus.label}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${AppFormatters.dateTime(bundle.recentOrderChanges[i].changedAt)} • Oleh: ${bundle.recentOrderChanges[i].changedByName}',
                      ),
                      onTap: () => context.go(
                        '${AppRoutes.orders}/${bundle.recentOrderChanges[i].orderId}',
                      ),
                    ),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSecurityTab(
    BuildContext context,
    OwnerSystemControlBundle bundle,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    const timeoutChoices = [15, 30, 60, 120, 480];

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  title: 'Status Kebijakan Keamanan OWNER ONLY',
                  subtitle:
                      'Perlindungan berlapis pada Frontend (SQLite/Web) & Backend (Laravel Sanctum)',
                ),
                const SizedBox(height: AppSpacing.md),
                _SecurityItemRow(
                  label: 'Mode Akses Sistem',
                  value: 'OWNER ONLY (1 Akun Tunggal)',
                ),
                _SecurityItemRow(
                  label: 'Registrasi Akun Publik / Staf',
                  value: 'DINONAKTIFKAN PERMANEN',
                ),
                _SecurityItemRow(
                  label: 'Algoritma Hashing Lokal',
                  value: 'Salted Iterated SHA-256 (10.000x)',
                ),
                _SecurityItemRow(
                  label: 'Proteksi Brute-Force Login',
                  value:
                      'Maks ${AuthRepository.maxLoginAttempts}x gagal → Kunci 5 Menit',
                ),
                _SecurityItemRow(
                  label: 'Percobaan Gagal Terakhir',
                  value: '${bundle.failedLoginAttempts} percobaan',
                ),
                _SecurityItemRow(
                  label: 'Token Server Sanctum',
                  value: bundle.hasRemoteToken
                      ? 'Terhubung (Bearer Aktif)'
                      : 'Mode Lokal Mandiri',
                ),
                if (bundle.lastLoginAt != null)
                  _SecurityItemRow(
                    label: 'Login Owner Terakhir',
                    value: AppFormatters.dateTime(bundle.lastLoginAt!),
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
                  title: 'Batas Waktu Kunci Sesi Otomatis',
                  subtitle:
                      'Sesi Owner otomatis kedaluwarsa apabila melewati batas waktu ini',
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final mins in timeoutChoices)
                      ChoiceChip(
                        label: Text(
                          mins >= 60 ? '${mins ~/ 60} Jam' : '$mins Menit',
                        ),
                        selected: bundle.sessionTimeoutMinutes == mins,
                        onSelected: (_) async {
                          await ref
                              .read(authRepositoryProvider)
                              .updateSessionTimeoutMinutes(mins);
                          ref.invalidate(ownerSystemControlProvider);
                          if (context.mounted) {
                            AppSnackBar.showSuccess(
                              context,
                              'Batas waktu sesi diperbarui ke $mins menit.',
                            );
                          }
                        },
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => context.go(AppRoutes.profile),
                      icon: const Icon(Icons.manage_accounts_outlined, size: 18),
                      label: const Text('Profil & Ubah Password Owner'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final confirmed = await AppConfirmDialog.show(
                          context,
                          title: 'Keluar & Cabut Seluruh Sesi?',
                          message:
                              'Sesi aktif pada perangkat ini dan seluruh token server Sanctum akan dicabut seketika.',
                          confirmLabel: 'Cabut Sesi & Keluar',
                          isDestructive: true,
                        );
                        if (!confirmed || !context.mounted) return;
                        await ref
                            .read(authGateSessionProvider.notifier)
                            .logout(revokeAllServerSessions: true);
                        if (!context.mounted) return;
                        if (ref.read(requireLoginGateProvider)) {
                          context.go(AppRoutes.login);
                        }
                      },
                      icon: Icon(
                        Icons.logout_rounded,
                        size: 18,
                        color: colorScheme.error,
                      ),
                      label: Text(
                        'Cabut Semua Sesi & Logout',
                        style: TextStyle(color: colorScheme.error),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SecurityItemRow extends StatelessWidget {
  const _SecurityItemRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(label)),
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
