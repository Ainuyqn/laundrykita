import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/constants/app_spacing.dart';
import '../core/router/app_routes.dart';
import '../providers/connectivity_provider.dart';
import '../providers/session_provider.dart';
import '../providers/sync_provider.dart';
import '../providers/theme_provider.dart';
import 'app_dialogs.dart';
import 'status_badges.dart';

/// Kerangka navigasi adaptif Material Design 3:
/// - AppBar bisnis bersih + indikator Online/Offline + antrean sinkronisasi + Dark Mode toggle.
/// - Banner Mode Offline informatif saat tidak ada internet.
/// - NavigationDrawer lengkap untuk 11 Menu Resmi (mobile) atau Sidebar permanen pada tablet lebar.
/// - Bottom NavigationBar untuk 5 menu operasional harian tersering pada layar mobile.
class MainAppShell extends ConsumerWidget {
  const MainAppShell({
    super.key,
    required this.currentLocation,
    required this.child,
  });

  final String currentLocation;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeMenu = AppRoutes.fromLocation(currentLocation);
    final bottomMenus = AppRoutes.bottomNavMenus;
    final bottomIndex = bottomMenus.indexWhere((m) => m.path == activeMenu.path);
    final syncSummary = ref.watch(syncHeaderSummaryProvider);
    final themeMode = ref.watch(themeModeProvider);

    // Sinkronisasi latar belakang otomatis saat jaringan pulih dari Offline -> Online
    ref.listen<AsyncValue<ConnectionStateInfo>>(
      connectivityStatusProvider,
      (previous, next) {
        final wasOffline = previous?.maybeWhen(
              data: (v) => !v.isOnline,
              orElse: () => false,
            ) ??
            false;
        final isNowOnline = next.maybeWhen(
          data: (v) => v.isOnline,
          orElse: () => false,
        );
        if (wasOffline && isNowOnline && syncSummary.pendingSyncCount > 0) {
          ref
              .read(syncControllerProvider.notifier)
              .syncNow(forceManualRetry: false);
        }
      },
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWideScreen = constraints.maxWidth >= AppSpacing.desktopBreakpoint;

        return Scaffold(
          appBar: AppBar(
            leading: isWideScreen
                ? null
                : Builder(
                    builder: (innerContext) => IconButton(
                      tooltip: 'Buka Menu Navigasi',
                      icon: const Icon(Icons.menu_rounded),
                      onPressed: () => Scaffold.of(innerContext).openDrawer(),
                    ),
                  ),
            title: Text(activeMenu.title),
            actions: [
              ConnectionStatusPill(
                isOnline: syncSummary.isOnline,
                label: syncSummary.isOnline ? 'Online' : 'Offline',
                onTap: () {
                  final msg = syncSummary.isOnline
                      ? 'Terhubung (${syncSummary.connectionLabel}). Antrean lokal: ${syncSummary.pendingSyncCount} item.'
                      : 'Mode Offline Aktif. Data tetap tersimpan aman di SQLite (${syncSummary.pendingSyncCount} item menunggu sinkron).';
                  AppSnackBar.showInfo(context, msg);
                },
              ),
              const SizedBox(width: 4),
              if (syncSummary.pendingSyncCount > 0)
                IconButton(
                  tooltip:
                      '${syncSummary.pendingSyncCount} data menunggu sinkronisasi',
                  onPressed: () => context.go(AppRoutes.settings),
                  icon: Badge.count(
                    count: syncSummary.pendingSyncCount,
                    child: const Icon(Icons.cloud_sync_outlined),
                  ),
                ),
              IconButton(
                tooltip: 'Ubah Mode Tema',
                onPressed: () =>
                    ref.read(themeModeProvider.notifier).toggleTheme(),
                icon: Icon(
                  themeMode == ThemeMode.dark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          drawer: isWideScreen
              ? null
              : _LaundryKitaDrawer(
                  activePath: activeMenu.path,
                  closeOnSelect: true,
                ),
          body: Column(
            children: [
              if (!syncSummary.isOnline)
                _OfflineNoticeBanner(pendingCount: syncSummary.pendingSyncCount),
              Expanded(
                child: isWideScreen
                    ? Row(
                        children: [
                          SizedBox(
                            width: 280,
                            child: _LaundryKitaDrawer(
                              activePath: activeMenu.path,
                              closeOnSelect: false,
                            ),
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(child: child),
                        ],
                      )
                    : child,
              ),
            ],
          ),
          bottomNavigationBar: (!isWideScreen && bottomIndex >= 0)
              ? NavigationBar(
                  selectedIndex: bottomIndex,
                  onDestinationSelected: (idx) {
                    final target = bottomMenus[idx];
                    if (target.path != activeMenu.path) {
                      context.go(target.path);
                    }
                  },
                  destinations: [
                    for (final menu in bottomMenus)
                      NavigationDestination(
                        icon: Icon(menu.icon),
                        selectedIcon: Icon(menu.selectedIcon),
                        label: menu.shortLabel,
                      ),
                  ],
                )
              : null,
        );
      },
    );
  }
}

class _OfflineNoticeBanner extends StatelessWidget {
  const _OfflineNoticeBanner({required this.pendingCount});

  final int pendingCount;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFEF3C7),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: 6,
        ),
        child: Row(
          children: [
            const Icon(
              Icons.offline_bolt_rounded,
              size: 16,
              color: Color(0xFFB45309),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                pendingCount > 0
                    ? 'Mode Offline • Operasional tetap berjalan normal ($pendingCount perubahan tersimpan lokal)'
                    : 'Mode Offline • Operasional tetap berjalan normal dengan database SQLite lokal',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF92400E),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LaundryKitaDrawer extends ConsumerWidget {
  const _LaundryKitaDrawer({
    required this.activePath,
    required this.closeOnSelect,
  });

  final String activePath;
  final bool closeOnSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final sessionAsync = ref.watch(activeSessionProvider);

    // Kelompokkan 11 menu berdasarkan section agar rapi dan mudah dipindai
    final sections = <String, List<AppMenuDestination>>{};
    for (final menu in AppRoutes.allMenus) {
      sections.putIfAbsent(menu.section, () => []).add(menu);
    }

    return Drawer(
      elevation: closeOnSelect ? null : 0,
      shape: closeOnSelect
          ? null
          : const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                border: Border(
                  bottom: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: sessionAsync.when(
                loading: () => const Text(
                  AppConstants.appName,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                error: (_, _) => const Text(
                  AppConstants.appName,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                data: (session) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.local_laundry_service_rounded,
                            color: colorScheme.onPrimary,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                session.outlet.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              Text(
                                '${session.user.name} • ${session.user.role.label}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                children: [
                  for (final entry in sections.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: Text(
                        entry.key.toUpperCase(),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                      ),
                    ),
                    for (final menu in entry.value)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          selected: activePath == menu.path,
                          selectedTileColor: colorScheme.primaryContainer,
                          selectedColor: colorScheme.onPrimaryContainer,
                          leading: Icon(
                            activePath == menu.path
                                ? menu.selectedIcon
                                : menu.icon,
                          ),
                          title: Text(
                            menu.title,
                            style: TextStyle(
                              fontWeight: activePath == menu.path
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          onTap: () {
                            if (closeOnSelect) {
                              Navigator.of(context).pop();
                            }
                            if (activePath != menu.path) {
                              context.go(menu.path);
                            }
                          },
                        ),
                      ),
                  ],
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: ListTile(
                dense: true,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(Icons.logout_rounded, color: colorScheme.error),
                title: Text(
                  'Logout Owner',
                  style: TextStyle(
                    color: colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () async {
                  if (closeOnSelect) {
                    Navigator.of(context).pop();
                  }
                  final confirmed = await AppConfirmDialog.show(
                    context,
                    title: 'Keluar dari Dashboard Owner?',
                    message:
                        'Sesi aktif akan ditutup dan seluruh halaman aplikasi dikunci kembali.',
                    confirmLabel: 'Logout',
                    isDestructive: true,
                  );
                  if (!confirmed || !context.mounted) return;
                  await ref.read(authGateSessionProvider.notifier).logout();
                  if (context.mounted &&
                      ref.read(requireLoginGateProvider)) {
                    context.go(AppRoutes.login);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
