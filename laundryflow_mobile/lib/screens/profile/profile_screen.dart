import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../models/models.dart';
import '../../providers/session_provider.dart';
import '../../repositories/auth_repository.dart';
import '../../widgets/widgets.dart';

/// Halaman 11: Profil Pengguna, Ubah Password/PIN, Manajemen Pengguna Multi-Role (Owner), & Logout.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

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
                'Ubah Password / PIN',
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
                  labelText: 'Password / PIN Saat Ini *',
                  prefixIcon: Icon(Icons.lock_outline_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: newCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password / PIN Baru (min. 6 karakter) *',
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
                    ref.invalidate(initialPinHintProvider);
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
        'Password berhasil diperbarui secara terenkripsi.',
      );
    }
  }

  Future<void> _showCreateStaffSheet(
    BuildContext context,
    WidgetRef ref,
    String outletId,
  ) async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    UserRole selectedRole = UserRole.kasir;

    final created = await showModalBottomSheet<UserModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final inset = MediaQuery.viewInsetsOf(ctx).bottom;
        return StatefulBuilder(
          builder: (ctx, setModalState) => Padding(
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
                    'Tambah Pengguna Staf Baru',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Lengkap *',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Login *',
                      hintText: 'kasir1@laundrykita.local',
                      prefixIcon: Icon(Icons.alternate_email_rounded),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Nomor HP (Opsional)',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  DropdownButtonFormField<UserRole>(
                    initialValue: selectedRole,
                    decoration: const InputDecoration(
                      labelText: 'Role Akses',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                    items: [
                      for (final r in UserRole.values)
                        DropdownMenuItem(value: r, child: Text(r.label)),
                    ],
                    onChanged: (val) {
                      if (val != null) setModalState(() => selectedRole = val);
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password / PIN Awal (min. 6 karakter) *',
                      prefixIcon: Icon(Icons.lock_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton.icon(
                    onPressed: () async {
                      try {
                        final user = await ref
                            .read(authRepositoryProvider)
                            .createStaffUser(
                              outletId: outletId,
                              name: nameCtrl.text,
                              email: emailCtrl.text,
                              phone: phoneCtrl.text,
                              password: passCtrl.text,
                              role: selectedRole,
                            );
                        ref.invalidate(outletStaffUsersProvider);
                        if (ctx.mounted) Navigator.of(ctx).pop(user);
                      } on AuthValidationException catch (e) {
                        if (ctx.mounted) AppSnackBar.showError(ctx, e.message);
                      }
                    },
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Simpan Pengguna'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    nameCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();
    passCtrl.dispose();

    if (created != null && context.mounted) {
      AppSnackBar.showSuccess(
        context,
        'Akun "${created.name}" (${created.role.label}) berhasil dibuat.',
      );
    }
  }

  Future<void> _handleLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Keluar dari Sesi?',
      message:
          'Data lokal SQLite Anda tetap tersimpan utuh. Anda dapat masuk kembali kapan saja baik saat online maupun offline.',
      confirmLabel: 'Keluar Sesi',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;

    await ref.read(authGateSessionProvider.notifier).logout();
    if (!context.mounted) return;
    if (ref.read(requireLoginGateProvider)) {
      context.go(AppRoutes.login);
    } else {
      AppSnackBar.showInfo(context, 'Sesi berhasil diakhiri.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionAsync = ref.watch(activeSessionProvider);
    final staffAsync = ref.watch(outletStaffUsersProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return sessionAsync.when(
      loading: () =>
          const AppLoadingState(message: 'Memuat profil pengguna...'),
      error: (err, _) => AppErrorState(
        title: 'Gagal Memuat Profil',
        message: '$err',
        onRetry: () => ref.invalidate(activeSessionProvider),
      ),
      data: (session) {
        final user = session.user;
        final outlet = session.outlet;

        return ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            // 1. Kartu Profil Pengguna Aktif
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
                            Icons.person_rounded,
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
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      session.hasRemoteToken
                                          ? 'Sanctum Token Aktif'
                                          : 'Sesi Lokal Offline',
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
                        OutlinedButton.icon(
                          onPressed: () =>
                              _showChangePasswordSheet(context, ref, user),
                          icon: const Icon(Icons.key_rounded, size: 18),
                          label: const Text('Ubah Password / PIN'),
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

            // 2. Informasi Outlet Aktif
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader(
                      title: 'Informasi Outlet Aktif',
                      subtitle: 'Siap mendukung ekspansi multi-outlet',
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
                  ],
                ),
              ),
            ),

            // 3. Manajemen Pengguna & Role (Khusus Owner)
            if (user.role.canManageUsers) ...[
              const SizedBox(height: AppSpacing.lg),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader(
                        title: 'Kelola Pengguna & Role Outlet',
                        subtitle: 'Owner, Admin, Kasir, dan Operator',
                        actionLabel: '+ Tambah Staf',
                        onAction: () =>
                            _showCreateStaffSheet(context, ref, outlet.id),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      staffAsync.when(
                        loading: () =>
                            const LinearProgressIndicator(),
                        error: (err, _) => Text('Gagal memuat pengguna: $err'),
                        data: (users) => Column(
                          children: [
                            for (var i = 0; i < users.length; i++) ...[
                              if (i > 0) const Divider(height: 1),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                  Icons.account_circle_outlined,
                                ),
                                title: Text(
                                  users[i].name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  '${users[i].email} • ${users[i].role.label}',
                                ),
                                trailing: users[i].id == user.id
                                    ? const Chip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text('Anda'),
                                      )
                                    : Switch(
                                        value: users[i].isActive,
                                        onChanged: (val) async {
                                          await ref
                                              .read(authRepositoryProvider)
                                              .toggleStaffActive(
                                                targetUserId: users[i].id,
                                                currentUserId: user.id,
                                                isActive: val,
                                              );
                                          ref.invalidate(
                                            outletStaffUsersProvider,
                                          );
                                        },
                                      ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
          ],
        );
      },
    );
  }
}
