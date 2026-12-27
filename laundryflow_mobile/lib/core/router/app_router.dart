import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/session_provider.dart';
import '../../screens/auth/login_screen.dart';
import '../../screens/customers/customer_detail_screen.dart';
import '../../screens/customers/customers_screen.dart';
import '../../screens/dashboard/dashboard_screen.dart';
import '../../screens/expenses/expenses_screen.dart';
import '../../screens/inventory/inventory_screen.dart';
import '../../screens/orders/order_detail_screen.dart';
import '../../screens/orders/orders_screen.dart';
import '../../screens/orders/receipt_preview_screen.dart';
import '../../screens/owner/owner_control_center_screen.dart';
import '../../screens/payments/payments_screen.dart';
import '../../screens/process/laundry_process_screen.dart';
import '../../screens/profile/profile_screen.dart';
import '../../screens/reports/reports_screen.dart';
import '../../screens/services/services_screen.dart';
import '../../screens/settings/settings_screen.dart';
import '../../screens/transactions/transactions_screen.dart';
import '../../widgets/main_app_shell.dart';
import 'app_routes.dart';

/// Konfigurasi utama GoRouter LaundryKita untuk seluruh 11 Menu Resmi + Gerbang Login.
/// Menggunakan `refreshListenable` agar instance `GoRouter` tidak pernah di-dispose ulang saat login/logout.
final appRouterProvider = Provider<GoRouter>((ref) {
  final requireGate = ref.watch(requireLoginGateProvider);
  final refreshNotifier = ValueNotifier<int>(0);
  ref.onDispose(refreshNotifier.dispose);

  ref.listen<AsyncValue<dynamic>>(
    authGateSessionProvider,
    (_, _) => refreshNotifier.value++,
  );

  return GoRouter(
    initialLocation: requireGate ? AppRoutes.login : AppRoutes.dashboard,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      if (!requireGate) return null;

      final authGateAsync = ref.read(authGateSessionProvider);
      if (authGateAsync.isLoading) {
        return state.uri.path == AppRoutes.login ? null : AppRoutes.login;
      }

      final isLoggedIn = authGateAsync.value != null;
      final isOnLogin = state.uri.path == AppRoutes.login;

      if (!isLoggedIn && !isOnLogin) {
        return AppRoutes.login;
      }
      if (isLoggedIn && isOnLogin) {
        return AppRoutes.dashboard;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) {
          return MainAppShell(
            currentLocation: state.uri.path,
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: AppRoutes.dashboard,
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: AppRoutes.transactions,
            builder: (context, state) => const TransactionsScreen(),
          ),
          GoRoute(
            path: AppRoutes.orders,
            builder: (context, state) => const OrdersScreen(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (context, state) => OrderDetailScreen(
                  orderId: state.pathParameters['id']!,
                ),
                routes: [
                  GoRoute(
                    path: 'receipt',
                    builder: (context, state) => ReceiptPreviewScreen(
                      orderId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          GoRoute(
            path: AppRoutes.customers,
            builder: (context, state) => const CustomersScreen(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (context, state) => CustomerDetailScreen(
                  customerId: state.pathParameters['id']!,
                ),
              ),
            ],
          ),
          GoRoute(
            path: AppRoutes.services,
            builder: (context, state) => const ServicesScreen(),
          ),
          GoRoute(
            path: AppRoutes.process,
            builder: (context, state) => const LaundryProcessScreen(),
          ),
          GoRoute(
            path: AppRoutes.payments,
            builder: (context, state) => const PaymentsScreen(),
          ),
          GoRoute(
            path: AppRoutes.expenses,
            builder: (context, state) => const ExpensesScreen(),
          ),
          GoRoute(
            path: AppRoutes.reports,
            builder: (context, state) => const ReportsScreen(),
          ),
          GoRoute(
            path: AppRoutes.settings,
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: AppRoutes.profile,
            builder: (context, state) => const ProfileScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerControl,
            builder: (context, state) => const OwnerControlCenterScreen(),
          ),
          GoRoute(
            path: AppRoutes.inventory,
            builder: (context, state) => const InventoryScreen(),
          ),
        ],
      ),
    ],
  );
});
