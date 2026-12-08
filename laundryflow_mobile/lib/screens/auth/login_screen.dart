import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/router/app_routes.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/settings_provider.dart';
import '../../repositories/auth_repository.dart';
import '../../widgets/widgets.dart';

/// Gerbang Keamanan Tunggal Pemilik Utama (OWNER ONLY):
/// - Mode 1 (Belum Diinisialisasi): Aktivasi Akun Pemilik Utama Satu-Kali dengan Password Kuat
///   (tanpa password default di source code, otomatis terkunci permanen sesudahnya).
/// - Mode 2 (Sudah Terkunci): Login Khusus Owner dengan Proteksi Brute-Force & Tanpa Registrasi Publik.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController(text: 'Pemilik Utama');
  final _businessController = TextEditingController(text: 'LaundryKita Utama');
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _businessController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleSetupOwner() async {
    if (!_formKey.currentState!.validate() || _isSubmitting) return;

    setState(() => _isSubmitting = true);
    try {
      final session = await ref
          .read(authGateSessionProvider.notifier)
          .setupInitialOwner(
            name: _nameController.text,
            email: _emailController.text,
            password: _passwordController.text,
            businessName: _businessController.text,
          );
      ref.invalidate(businessReceiptProfileProvider);
      if (!mounted) return;
      AppSnackBar.showSuccess(
        context,
        'Akun Owner (${session.user.email}) aktif & sistem telah dikunci permanen!',
      );
      context.go(AppRoutes.dashboard);
    } on AuthValidationException catch (e) {
      if (mounted) AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, 'Gagal aktivasi Owner: $e');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate() || _isSubmitting) return;

    setState(() => _isSubmitting = true);
    try {
      final session = await ref
          .read(authGateSessionProvider.notifier)
          .login(
            email: _emailController.text,
            password: _passwordController.text,
          );
      if (!mounted) return;
      AppSnackBar.showSuccess(
        context,
        'Selamat datang kembali, ${session.user.name} (Owner)!',
      );
      context.go(AppRoutes.dashboard);
    } on AuthValidationException catch (e) {
      if (mounted) AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, 'Gagal masuk: $e');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _showServerConfigDialog() async {
    final currentUrl = await ref.read(configuredApiBaseUrlProvider.future);
    if (!mounted) return;

    final urlCtrl = TextEditingController(text: currentUrl);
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
                'Konfigurasi Server Laravel API',
                style: Theme.of(ctx)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Kosongkan jika ingin beroperasi murni secara Offline lokal.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: urlCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Base URL Server Laravel',
                  hintText: 'Contoh: http://10.0.2.2:8000',
                  prefixIcon: Icon(Icons.dns_outlined),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: () async {
                  await ref
                      .read(authRepositoryProvider)
                      .saveApiBaseUrl(urlCtrl.text);
                  ref.invalidate(configuredApiBaseUrlProvider);
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('Simpan URL Server'),
              ),
            ],
          ),
        );
      },
    );

    urlCtrl.dispose();
    if (saved == true && mounted) {
      AppSnackBar.showInfo(context, 'Pengaturan URL Server API disimpan.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final connAsync = ref.watch(connectivityStatusProvider);
    final setupCompletedAsync = ref.watch(ownerSetupCompletedProvider);

    final connInfo = connAsync.maybeWhen(
      data: (v) => v,
      orElse: () => ConnectionStateInfo.offline,
    );
    final isSetupCompleted = setupCompletedAsync.maybeWhen(
      data: (v) => v,
      orElse: () => true,
    );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      ConnectionStatusPill(
                        isOnline: connInfo.isOnline,
                        label: connInfo.connectionLabel,
                      ),
                      TextButton.icon(
                        onPressed: _showServerConfigDialog,
                        icon: const Icon(Icons.dns_outlined, size: 18),
                        label: const Text('Server API'),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Center(
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        isSetupCompleted
                            ? Icons.shield_rounded
                            : Icons.admin_panel_settings_rounded,
                        color: colorScheme.onPrimary,
                        size: 36,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    AppConstants.appName,
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isSetupCompleted
                        ? 'Sistem Khusus Pemilik Tunggal (Owner Only • Tanpa Registrasi Publik)'
                        : 'Aktivasi Satu-Kali Akun Pemilik Utama (Owner Vault)',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 20,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isSetupCompleted
                                ? 'Akses terkunci untuk 1 akun Owner. Dilindungi hashing Salted SHA-256 & penguncian otomatis setelah 5x gagal login.'
                                : 'Aplikasi ini tidak memiliki password bawaan demi keamanan Anda. Buat kredensial Owner pertama & satu-satunya di bawah ini.',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!isSetupCompleted) ...[
                              TextFormField(
                                controller: _nameController,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Nama Pemilik Utama (Owner) *',
                                  prefixIcon: Icon(Icons.person_outline_rounded),
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().length < 2)
                                        ? 'Nama minimal 2 karakter'
                                        : null,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                controller: _businessController,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Nama Usaha Laundry *',
                                  prefixIcon: Icon(Icons.storefront_outlined),
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().length < 2)
                                        ? 'Nama usaha minimal 2 karakter'
                                        : null,
                              ),
                              const SizedBox(height: AppSpacing.md),
                            ],
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Email Owner *',
                                hintText: 'owner@laundrykita.id',
                                prefixIcon: Icon(Icons.alternate_email_rounded),
                              ),
                              validator: (v) {
                                if (v == null ||
                                    !v.trim().contains('@') ||
                                    !v.trim().contains('.')) {
                                  return 'Masukkan email Owner yang valid';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              textInputAction: isSetupCompleted
                                  ? TextInputAction.done
                                  : TextInputAction.next,
                              onFieldSubmitted: (_) {
                                if (isSetupCompleted) _handleLogin();
                              },
                              decoration: InputDecoration(
                                labelText: isSetupCompleted
                                    ? 'Password Owner *'
                                    : 'Buat Password Kuat (Min. 8 Karakter) *',
                                helperText: isSetupCompleted
                                    ? null
                                    : 'Wajib kombinasi huruf besar, huruf kecil, dan angka',
                                prefixIcon:
                                    const Icon(Icons.lock_outline_rounded),
                                suffixIcon: IconButton(
                                  tooltip: 'Tampilkan Password',
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: (v) {
                                if (v == null || v.isEmpty) {
                                  return 'Masukkan password Owner';
                                }
                                if (!isSetupCompleted) {
                                  try {
                                    AuthRepository.validateStrongPassword(v);
                                  } on AuthValidationException catch (e) {
                                    return e.message;
                                  }
                                }
                                return null;
                              },
                            ),
                            if (!isSetupCompleted) ...[
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                controller: _confirmPasswordController,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _handleSetupOwner(),
                                decoration: const InputDecoration(
                                  labelText: 'Konfirmasi Password Owner *',
                                  prefixIcon:
                                      Icon(Icons.lock_person_outlined),
                                ),
                                validator: (v) {
                                  if (v != _passwordController.text) {
                                    return 'Konfirmasi password tidak sama';
                                  }
                                  return null;
                                },
                              ),
                            ],
                            const SizedBox(height: AppSpacing.xl),
                            FilledButton.icon(
                              onPressed: _isSubmitting
                                  ? null
                                  : (isSetupCompleted
                                        ? _handleLogin
                                        : _handleSetupOwner),
                              icon: _isSubmitting
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      isSetupCompleted
                                          ? Icons.login_rounded
                                          : Icons.lock_outline_rounded,
                                    ),
                              label: Text(
                                _isSubmitting
                                    ? 'Memproses...'
                                    : (isSetupCompleted
                                          ? 'Masuk Dashboard Owner'
                                          : 'Aktifkan & Kunci Akun Owner'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
