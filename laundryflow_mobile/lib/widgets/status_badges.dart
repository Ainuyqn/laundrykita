import 'package:material_ui/material_ui.dart';

import '../core/constants/app_spacing.dart';
import '../models/enums.dart';

/// Badge visual untuk 9 status pengerjaan laundry.
class LaundryStatusBadge extends StatelessWidget {
  const LaundryStatusBadge({
    super.key,
    required this.status,
    this.compact = false,
  });

  final LaundryStatus status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (status) {
      LaundryStatus.received => (
          const Color(0xFFE0F2FE),
          const Color(0xFF0369A1),
          Icons.inbox_rounded,
        ),
      LaundryStatus.queued => (
          const Color(0xFFF1F5F9),
          const Color(0xFF475569),
          Icons.schedule_rounded,
        ),
      LaundryStatus.washing => (
          const Color(0xFFDBEAFE),
          const Color(0xFF1D4ED8),
          Icons.local_laundry_service_rounded,
        ),
      LaundryStatus.drying => (
          const Color(0xFFFEF3C7),
          const Color(0xFFB45309),
          Icons.wb_sunny_outlined,
        ),
      LaundryStatus.ironing => (
          const Color(0xFFFFEDD5),
          const Color(0xFFC2410C),
          Icons.iron_rounded,
        ),
      LaundryStatus.packing => (
          const Color(0xFFEDE9FE),
          const Color(0xFF6D28D9),
          Icons.inventory_2_outlined,
        ),
      LaundryStatus.readyForPickup => (
          const Color(0xFFD1FAE5),
          const Color(0xFF047857),
          Icons.check_circle_outline_rounded,
        ),
      LaundryStatus.pickedUp => (
          const Color(0xFFCCFBF1),
          const Color(0xFF0F766E),
          Icons.shopping_bag_outlined,
        ),
      LaundryStatus.completed => (
          const Color(0xFFDCFCE7),
          const Color(0xFF15803D),
          Icons.verified_rounded,
        ),
    };

    return _PillBadge(
      backgroundColor: bg,
      foregroundColor: fg,
      icon: icon,
      label: status.label,
      compact: compact,
    );
  }
}

/// Badge visual untuk status pembayaran pesanan (terpisah dari status proses).
class PaymentStatusBadge extends StatelessWidget {
  const PaymentStatusBadge({
    super.key,
    required this.status,
    this.compact = false,
  });

  final PaymentStatus status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (status) {
      PaymentStatus.unpaid => (
          const Color(0xFFFEE2E2),
          const Color(0xFFB91C1C),
          Icons.error_outline_rounded,
        ),
      PaymentStatus.partial => (
          const Color(0xFFFEF3C7),
          const Color(0xFFB45309),
          Icons.timelapse_rounded,
        ),
      PaymentStatus.paid => (
          const Color(0xFFDCFCE7),
          const Color(0xFF15803D),
          Icons.paid_outlined,
        ),
    };

    return _PillBadge(
      backgroundColor: bg,
      foregroundColor: fg,
      icon: icon,
      label: status.label,
      compact: compact,
    );
  }
}

/// Badge visual status sinkronisasi record lokal.
class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({
    super.key,
    required this.status,
    this.compact = true,
  });

  final SyncStatus status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (status) {
      SyncStatus.pending => (
          const Color(0xFFFEF3C7),
          const Color(0xFFB45309),
          Icons.cloud_upload_outlined,
        ),
      SyncStatus.syncing => (
          const Color(0xFFDBEAFE),
          const Color(0xFF1D4ED8),
          Icons.sync_rounded,
        ),
      SyncStatus.synced => (
          const Color(0xFFDCFCE7),
          const Color(0xFF15803D),
          Icons.cloud_done_outlined,
        ),
      SyncStatus.failed => (
          const Color(0xFFFEE2E2),
          const Color(0xFFB91C1C),
          Icons.cloud_off_rounded,
        ),
    };

    return _PillBadge(
      backgroundColor: bg,
      foregroundColor: fg,
      icon: icon,
      label: status.label,
      compact: compact,
    );
  }
}

/// Indikator pil koneksi Online / Offline pada AppBar atau Dashboard.
class ConnectionStatusPill extends StatelessWidget {
  const ConnectionStatusPill({
    super.key,
    required this.isOnline,
    this.label,
    this.onTap,
  });

  final bool isOnline;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = isOnline ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7);
    final fg = isOnline ? const Color(0xFF15803D) : const Color(0xFFB45309);
    final icon = isOnline ? Icons.wifi_rounded : Icons.wifi_off_rounded;
    final text = label ?? (isOnline ? 'Online' : 'Offline');

    final pill = _PillBadge(
      backgroundColor: bg,
      foregroundColor: fg,
      icon: icon,
      label: text,
      compact: true,
    );

    if (onTap == null) return pill;
    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
      onTap: onTap,
      child: pill,
    );
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    required this.backgroundColor,
    required this.foregroundColor,
    required this.icon,
    required this.label,
    required this.compact,
  });

  final Color backgroundColor;
  final Color foregroundColor;
  final IconData icon;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 13 : 15, color: foregroundColor),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: foregroundColor,
              fontSize: compact ? 11.5 : 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
