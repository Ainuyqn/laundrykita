import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'providers/theme_provider.dart';

/// Mode tampilan khusus saat dijalankan di Browser Web agar pengguna dapat
/// mengecek tampilan identik APK HP Android (`412x892`) maupun Layar Penuh Web.
enum WebViewportPreviewMode { mobileApkFrame, fullWeb }

class _WebViewportPreviewNotifier extends Notifier<WebViewportPreviewMode> {
  @override
  WebViewportPreviewMode build() => WebViewportPreviewMode.mobileApkFrame;

  void setMode(WebViewportPreviewMode mode) => state = mode;
}

final webViewportPreviewProvider =
    NotifierProvider<_WebViewportPreviewNotifier, WebViewportPreviewMode>(
      _WebViewportPreviewNotifier.new,
    );

/// Root widget utama aplikasi LaundryKita berbasis Material Design 3 + GoRouter + Riverpod.
class LaundryKitaApp extends ConsumerWidget {
  const LaundryKitaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final router = ref.watch(appRouterProvider);
    final webPreviewMode = ref.watch(webViewportPreviewProvider);

    final coreApp = MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      routerConfig: router,
    );

    if (!kIsWeb) {
      return coreApp;
    }

    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Jika jendela browser sempit seperti HP asli, tampilkan penuh langsung
          if (constraints.maxWidth < 600) {
            return coreApp;
          }

          final isMobileFrame =
              webPreviewMode == WebViewportPreviewMode.mobileApkFrame;

          return ColoredBox(
            color: const Color(0xFF0F172A),
            child: Column(
              children: [
                // Bar Pengalih Pratinjau Web vs APK Mobile
                Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: const BoxDecoration(
                    color: Color(0xFF1E293B),
                    border: Border(
                      bottom: BorderSide(color: Color(0xFF334155)),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.local_laundry_service_rounded,
                        color: Color(0xFF2DD4BF),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'LaundryKita Live Preview • Kode identik 100% dengan APK Android',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                      _PreviewModeChip(
                        icon: Icons.smartphone_rounded,
                        label: 'Tampilan HP APK',
                        selected: isMobileFrame,
                        onTap: () => ref
                            .read(webViewportPreviewProvider.notifier)
                            .setMode(WebViewportPreviewMode.mobileApkFrame),
                      ),
                      const SizedBox(width: 8),
                      _PreviewModeChip(
                        icon: Icons.desktop_windows_rounded,
                        label: 'Layar Penuh Web',
                        selected: !isMobileFrame,
                        onTap: () => ref
                            .read(webViewportPreviewProvider.notifier)
                            .setMode(WebViewportPreviewMode.fullWeb),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: isMobileFrame
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Container(
                              width: 412,
                              constraints: const BoxConstraints(maxHeight: 900),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(32),
                                border: Border.all(
                                  color: const Color(0xFF475569),
                                  width: 8,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x66000000),
                                    blurRadius: 28,
                                    offset: Offset(0, 12),
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: MediaQuery(
                                data: MediaQueryData.fromView(
                                  View.of(context),
                                ).copyWith(
                                  size: const Size(396, 860),
                                  padding: const EdgeInsets.only(
                                    top: 12,
                                    bottom: 8,
                                  ),
                                ),
                                child: coreApp,
                              ),
                            ),
                          ),
                        )
                      : coreApp,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PreviewModeChip extends StatelessWidget {
  const _PreviewModeChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF0D9488) : const Color(0xFF334155),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: Colors.white),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
