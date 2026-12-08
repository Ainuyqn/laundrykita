import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../models/models.dart';
import '../../providers/session_provider.dart';
import '../../repositories/auth_repository.dart';
import '../../widgets/widgets.dart';

/// Halaman Profil Khusus Pemilik Utama (OWNER ONLY):
/// Mengelola identitas profil Owner, rotasi password kuat, pintasan Pusat Kendali, dan Logout aman.
/// Tanpa fitur pendaftaran akun publik maupun pembuatan pengguna staf tambahan.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _showEditOwnerProfileSheet(
    BuildContext context,
    WidgetRef ref,
    UserModel owner,
  ) async {
    final nameCtrl = TextEditingController(text: owner.name);
    final emailCtrl = TextEditingController(text: owner.email);
    final phoneCtrl = TextEditingController(text: owner.phone ?? '');

    final updated = await showModalBottomSheet<bool>(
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
                  'Ubah Profil Pemilik Utama (Owner)',
                  style: Theme.of(ctx)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Lengkap Owner *',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email Login Owner *',
                    prefixIcon: Icon(Icons.alternate_email_rounded),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Nomor Telepon / WhatsApp',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                FilledButton.icon(
                  onPressed: () async {
                    try {
                      await ref.read(authRepositoryProvider).updateOwnerProfile(
                            userId: owner.id,
                            name: nameCtrl.text,
                            email: emailCtrl.text,
                            phone: phoneCtrl.text,
                          );
                      await ref
                          .read(authGateSessionProvider.notifier)
                          .refreshSession();
                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                    } on AuthValidationException catch (e) {
                      if (ctx.mounted) AppSnackBar.showError(ctx, e.message);
                    }
                  },
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Simpan Profil Owner'),
                ),
              ],
            ),
          ),
        );
      },
    );

    nameCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();

    if (updated == true && context.mounted) {
      AppSnackBar.showSuccess(context, 'Profil Owner berhasil diperbarui.');
    }
  }

  Future<void> _showChangePasswordSheet(
    BuildContext context,
    WidgetRef ref,
    UserModel user,
  ) async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();

    final changed = await showModalBottomSheet<bool>(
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
                'Rotasi Password Kuat Owner',
                style: Theme.of(ctx)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: currentCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password Saat Ini *',
                  prefixIcon: Icon(Icons.lock_outline_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: newCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password Baru (Min. 8 karakter, A-Z, a-z, 0-9) *',
                  prefixIcon: Icon(Icons.key_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: () async {
                  try {
                    await ref.read(authRepositoryProvider).changePassword(
                          userId: user.id,
                          currentPassword: currentCtrl.text,
                          newPassword: newCtrl.text,
                        );
                    ref.invalidate(ownerSystemControlProvider);
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  } on AuthValidationException catch (e) {
                    if (ctx.mounted) AppSnackBar.showError(ctx, e.message);
                  }
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('Simpan Password Baru'),
              ),
            ],
          ),
        );
      },
    );

    currentCtrl.dispose();
    newCtrl.dispose();

    if (changed == true && context.mounted) {
      AppSnackBar.showSuccess(
        context,
        'Password Owner berhasil diperbarui secara terenkripsi.',
      );
    }
  }

  Future<void> _handleLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Keluar dari Sesi Owner?',
      message:
          'Sesi aktif akan ditutup dan seluruh halaman aplikasi dikunci kembali hingga Owner login ulang.',
      confirmLabel: 'Keluar Sesi',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;

    await ref.read(authGateSessionProvider.notifier).logout();
    if (!context.mounted) return;
    if (ref.read(requireLoginGateProvider)) {
      context.go(AppRoutes.login);
    } else {
      AppSnackBar.showInfo(context, 'Sesi Owner berhasil diakhiri.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionAsync = ref.watch(activeSessionProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return sessionAsync.when(
      loading: () =>
          const AppLoadingState(message: 'Memuat profil Pemilik Utama...'),
      error: (err, _) => AppErrorState(
        title: 'Gagal Memuat Profil Owner',
        message: '$err',
        onRetry: () => ref.invalidate(activeSessionProvider),
      ),
      data: (session) {
        final user = session.user;
        final outlet = session.outlet;

        return ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: colorScheme.primaryContainer,
                          child: Icon(
                            Icons.shield_rounded,
                            size: 30,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.name,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(user.email),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text('Role: ${user.role.label}'),
                                  ),
                                  const Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text('Akses Tunggal Owner-Only'),
                                  ),
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      session.hasRemoteToken
                                          ? 'Sanctum Token Aktif'
                                          : 'Vault Lokal Offline',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        FilledButton.icon(
                          onPressed: () =>
                              _showEditOwnerProfileSheet(context, ref, user),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Edit Profil Owner'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _showChangePasswordSheet(context, ref, user),
                          icon: const Icon(Icons.key_rounded, size: 18),
                          label: const Text('Ubah Password'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () => _handleLogout(context, ref),
                          icon: Icon(
                            Icons.logout_rounded,
                            size: 18,
                            color: colorScheme.error,
                          ),
                          label: Text(
                            'Keluar Sesi',
                            style: TextStyle(color: colorScheme.error),
                          ),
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
                      title: 'Kendali Penuh Pemilik Usaha',
                      subtitle:
                          'Aplikasi dikunci dalam mode Owner-Only (tanpa registrasi publik & tanpa akun tambahan)',
                      actionLabel: 'Pusat Kendali',
                      onAction: () => context.go(AppRoutes.ownerControl),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      '${outlet.name} (${outlet.code})',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (outlet.address != null) ...[
                      const SizedBox(height: 4),
                      Text(outlet.address!),
                    ],
                    if (outlet.phone != null) ...[
                      const SizedBox(height: 4),
                      Text('Telp: ${outlet.phone}'),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      onPressed: () => context.go(AppRoutes.ownerControl),
                      icon: const Icon(
                        Icons.admin_panel_settings_outlined,
                        size: 18,
                      ),
                      label: const Text(
                        'Buka Pusat Kendali Database, File & Keamanan',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
          ],
        );
      },
    );
  }
}
