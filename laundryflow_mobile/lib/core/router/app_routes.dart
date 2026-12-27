import 'package:material_ui/material_ui.dart';

/// Definisi metadata satu menu navigasi LaundryKita.
class AppMenuDestination {
  const AppMenuDestination({
    required this.path,
    required this.title,
    required this.shortLabel,
    required this.section,
    required this.icon,
    required this.selectedIcon,
    this.showInBottomNav = false,
  });

  final String path;
  final String title;
  final String shortLabel;
  final String section;
  final IconData icon;
  final IconData selectedIcon;
  final bool showInBottomNav;
}

/// Konstanta rute dan daftar lengkap 11 Menu Resmi LaundryKita (Bagian 4 Master Prompt).
class AppRoutes {
  AppRoutes._();

  static const String login = '/login';
  static const String dashboard = '/dashboard';
  static const String transactions = '/transactions';
  static const String orders = '/orders';
  static const String customers = '/customers';
  static const String services = '/services';
  static const String process = '/process';
  static const String payments = '/payments';
  static const String expenses = '/expenses';
  static const String reports = '/reports';
  static const String settings = '/settings';
  static const String profile = '/profile';
  static const String ownerControl = '/owner-control';
  static const String inventory = '/inventory';

  static const List<AppMenuDestination> allMenus = [
    // 1. Dashboard
    AppMenuDestination(
      path: dashboard,
      title: 'Dashboard',
      shortLabel: 'Dashboard',
      section: 'Utama & Kasir',
      icon: Icons.space_dashboard_outlined,
      selectedIcon: Icons.space_dashboard_rounded,
      showInBottomNav: true,
    ),
    // 2. Transaksi
    AppMenuDestination(
      path: transactions,
      title: 'Transaksi Laundry',
      shortLabel: 'Transaksi',
      section: 'Utama & Kasir',
      icon: Icons.add_shopping_cart_outlined,
      selectedIcon: Icons.add_shopping_cart_rounded,
      showInBottomNav: true,
    ),
    // 3. Pesanan Laundry
    AppMenuDestination(
      path: orders,
      title: 'Pesanan Laundry',
      shortLabel: 'Pesanan',
      section: 'Utama & Kasir',
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long_rounded,
      showInBottomNav: true,
    ),
    // 4. Pelanggan
    AppMenuDestination(
      path: customers,
      title: 'Pelanggan',
      shortLabel: 'Pelanggan',
      section: 'Operasional & Katalog',
      icon: Icons.people_alt_outlined,
      selectedIcon: Icons.people_alt_rounded,
      showInBottomNav: true,
    ),
    // 5. Layanan dan Harga
    AppMenuDestination(
      path: services,
      title: 'Layanan dan Harga',
      shortLabel: 'Layanan',
      section: 'Operasional & Katalog',
      icon: Icons.local_laundry_service_outlined,
      selectedIcon: Icons.local_laundry_service_rounded,
    ),
    // 6. Proses Laundry
    AppMenuDestination(
      path: process,
      title: 'Proses Laundry',
      shortLabel: 'Proses',
      section: 'Operasional & Katalog',
      icon: Icons.autorenew_rounded,
      selectedIcon: Icons.published_with_changes_rounded,
      showInBottomNav: true,
    ),
    // 7. Pembayaran
    AppMenuDestination(
      path: payments,
      title: 'Pembayaran',
      shortLabel: 'Pembayaran',
      section: 'Keuangan & Analitik',
      icon: Icons.payments_outlined,
      selectedIcon: Icons.payments_rounded,
    ),
    // 8. Pengeluaran
    AppMenuDestination(
      path: expenses,
      title: 'Pengeluaran',
      shortLabel: 'Pengeluaran',
      section: 'Keuangan & Analitik',
      icon: Icons.account_balance_wallet_outlined,
      selectedIcon: Icons.account_balance_wallet_rounded,
    ),
    // 9. Laporan
    AppMenuDestination(
      path: reports,
      title: 'Laporan',
      shortLabel: 'Laporan',
      section: 'Keuangan & Analitik',
      icon: Icons.bar_chart_outlined,
      selectedIcon: Icons.bar_chart_rounded,
    ),
    // 10. Pengaturan
    AppMenuDestination(
      path: settings,
      title: 'Pengaturan',
      shortLabel: 'Pengaturan',
      section: 'Sistem & Akun',
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
    ),
    // 11. Profil Pengguna (Owner)
    AppMenuDestination(
      path: profile,
      title: 'Profil Owner',
      shortLabel: 'Profil',
      section: 'Sistem & Akun',
      icon: Icons.person_outline_rounded,
      selectedIcon: Icons.person_rounded,
    ),
    // 12. Pusat Kendali Owner (Database, File, Konfigurasi, Monitoring, Keamanan)
    AppMenuDestination(
      path: ownerControl,
      title: 'Pusat Kendali Owner',
      shortLabel: 'Kendali',
      section: 'Sistem & Akun',
      icon: Icons.admin_panel_settings_outlined,
      selectedIcon: Icons.admin_panel_settings_rounded,
    ),
    // 13. Stok Bahan Operasional (Sprint 2 — Backlog PB-06: Deterjen & Pewangi)
    AppMenuDestination(
      path: inventory,
      title: 'Stok Bahan',
      shortLabel: 'Stok Bahan',
      section: 'Operasional & Katalog',
      icon: Icons.inventory_2_outlined,
      selectedIcon: Icons.inventory_2_rounded,
    ),
  ];

  static List<AppMenuDestination> get bottomNavMenus =>
      allMenus.where((m) => m.showInBottomNav).toList(growable: false);

  static AppMenuDestination fromLocation(String location) {
    for (final menu in allMenus) {
      if (location == menu.path || location.startsWith('${menu.path}/')) {
        return menu;
      }
    }
    return allMenus.first;
  }
}
