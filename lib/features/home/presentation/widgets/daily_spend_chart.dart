import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';

class DailySpendChart extends StatelessWidget {
  final List<DailyTotal> dailyTotals;
  final void Function(DailyTotal)? onDayTapped;

  const DailySpendChart({
    super.key,
    required this.dailyTotals,
    this.onDayTapped,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    if (dailyTotals.isEmpty) {
      return PremiumCard(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
        child: Center(
          child: Text(
            'No spend activity recorded for this period.',
            style: theme.textTheme.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ),
      );
    }

    int maxSpentPaise = 0;
    for (final d in dailyTotals) {
      if (d.spent > maxSpentPaise) maxSpentPaise = d.spent;
    }

    final maxRupees = math.max(10.0, maxSpentPaise / 100.0);
    final count = dailyTotals.length;
    final step = (count / 7).ceil();

    final barGroups = <BarChartGroupData>[];
    for (int i = 0; i < count; i++) {
      final item = dailyTotals[i];
      final spentRupees = item.spent / 100.0;

      barGroups.add(
        BarChartGroupData(
          x: i,
          barRods: [
            BarChartRodData(
              toY: spentRupees,
              color: spentRupees > 0 ? c.accent : c.silverLight,
              width: count <= 7 ? 16 : (count <= 14 ? 10 : 6),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
            ),
          ],
        ),
      );
    }

    return PremiumCard(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Daily Spend',
            trailing: Text(
              'Tap bar for details',
              style: theme.textTheme.labelSmall?.copyWith(
                color: c.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 176,
            child: BarChart(
              BarChartData(
                maxY: maxRupees * 1.15,
                minY: 0,
                alignment: BarChartAlignment.spaceAround,
                barTouchData: BarTouchData(
                  enabled: true,
                  touchCallback: (event, response) {
                    if (event is FlTapUpEvent &&
                        response != null &&
                        response.spot != null &&
                        onDayTapped != null) {
                      final idx = response.spot!.touchedBarGroupIndex;
                      if (idx >= 0 && idx < dailyTotals.length) {
                        onDayTapped!(dailyTotals[idx]);
                      }
                    }
                  },
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => c.accent,
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      final item = dailyTotals[groupIndex];
                      final dateStr = '${item.date.day}/${item.date.month}';
                      final amt = CurrencyUtils.formatPaiseToRupees(item.spent);
                      return BarTooltipItem(
                        '$dateStr\n$amt',
                        AppTypography.amount(
                          context,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.onAccent,
                        ),
                      );
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  show: true,
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 26,
                      getTitlesWidget: (val, meta) {
                        final idx = val.toInt();
                        if (idx < 0 || idx >= count) {
                          return const SizedBox.shrink();
                        }
                        if (idx % step != 0 && idx != count - 1) {
                          return const SizedBox.shrink();
                        }
                        final d = dailyTotals[idx].date;
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${d.day}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: c.textSecondary,
                              fontFeatures: AppTypography.tabularFeatures,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                barGroups: barGroups,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
