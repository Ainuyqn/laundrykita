import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/dashboard_models.dart';

/// Widget Grafik Batang Pendapatan vs Pengeluaran 7 Hari Terakhir menggunakan `fl_chart`.
class RevenueBarChart extends StatelessWidget {
  const RevenueBarChart({
    super.key,
    required this.points,
  });

  final List<DailyRevenuePoint> points;

  static String _compactRupiah(double value) {
    if (value <= 0) return '0';
    if (value >= 1000000) {
      final jt = value / 1000000;
      return '${jt.toStringAsFixed(jt == jt.roundToDouble() ? 0 : 1)}jt';
    }
    if (value >= 1000) {
      return '${(value / 1000).round()}rb';
    }
    return value.round().toString();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final revenueColor = colorScheme.primary;
    final expenseColor = const Color(0xFFEA580C);

    double maxVal = 0;
    for (final p in points) {
      maxVal = math.max(maxVal, p.revenueAmount.toDouble());
      maxVal = math.max(maxVal, p.expenseAmount.toDouble());
    }
    final effectiveMaxY = maxVal <= 0 ? 100000.0 : (maxVal * 1.25);
    final interval = effectiveMaxY / 4;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _LegendDot(color: revenueColor, label: 'Pendapatan'),
            const SizedBox(width: AppSpacing.lg),
            _LegendDot(color: expenseColor, label: 'Pengeluaran'),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        SizedBox(
          height: 210,
          child: BarChart(
            BarChartData(
              maxY: effectiveMaxY,
              alignment: BarChartAlignment.spaceAround,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: interval,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              barTouchData: BarTouchData(
                enabled: true,
                touchTooltipData: BarTouchTooltipData(
                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                    final point = points[group.x];
                    final kind = rodIndex == 0 ? 'Pendapatan' : 'Pengeluaran';
                    final amount = rodIndex == 0
                        ? point.revenueAmount
                        : point.expenseAmount;
                    return BarTooltipItem(
                      '${AppFormatters.dateOnly(point.date)}\n$kind: ${AppFormatters.rupiah(amount)}',
                      const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                  },
                ),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    interval: interval,
                    getTitlesWidget: (value, meta) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Text(
                          _compactRupiah(value),
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                        ),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 30,
                    getTitlesWidget: (value, meta) {
                      final idx = value.toInt();
                      if (idx < 0 || idx >= points.length) {
                        return const SizedBox.shrink();
                      }
                      final isToday = idx == points.length - 1;
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          points[idx].shortDayLabel,
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    fontWeight: isToday
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: isToday
                                        ? colorScheme.primary
                                        : colorScheme.onSurfaceVariant,
                                  ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < points.length; i++)
                  BarChartGroupData(
                    x: i,
                    barsSpace: 4,
                    barRods: [
                      BarChartRodData(
                        toY: points[i].revenueAmount.toDouble(),
                        color: revenueColor,
                        width: 11,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(5),
                        ),
                      ),
                      BarChartRodData(
                        toY: points[i].expenseAmount.toDouble(),
                        color: expenseColor,
                        width: 11,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(5),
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

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
        ),
      ],
    );
  }
}
