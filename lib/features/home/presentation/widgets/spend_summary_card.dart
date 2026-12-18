import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';

class SpendSummaryCard extends StatelessWidget {
  final AnalyticsTotals totals;
  final PeriodComparison comparison;
  final bool includeTransfers;
  final ValueChanged<bool> onToggleTransfers;

  const SpendSummaryCard({
    super.key,
    required this.totals,
    required this.comparison,
    required this.includeTransfers,
    required this.onToggleTransfers,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    final comparisonColor = comparison.delta == 0
        ? c.textSecondary
        : (comparison.isIncrease ? c.debit : c.credit);

    return PremiumCard(
      padding: const EdgeInsets.all(20),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [c.summaryGradientStart, c.summaryGradientEnd],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TOTAL SPENT',
                      style: AppTypography.sectionLabel(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: AnimatedPaiseText(
                        paise: totals.spent,
                        style: AppTypography.heroAmount(
                          context,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (comparison.isCovered) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: comparison.delta == 0
                        ? c.surface
                        : comparisonColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: comparison.delta == 0
                          ? c.borderHairline
                          : comparisonColor.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        comparison.delta == 0
                            ? Icons.remove_outlined
                            : (comparison.isIncrease
                                ? Icons.arrow_upward_outlined
                                : Icons.arrow_downward_outlined),
                        size: 13,
                        color: comparisonColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        comparison.previousSpent == 0 &&
                                comparison.currentSpent == 0
                            ? 'No change'
                            : '${comparison.percentageChange.abs()}% vs prev',
                        style: AppTypography.amount(
                          context,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: comparisonColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Debit ${CurrencyUtils.formatPaiseToRupees(totals.spent)}',
                style: AppTypography.amount(
                  context,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: c.debit,
                ),
              ),
              Text(
                '·',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: c.textSecondary,
                ),
              ),
              Text(
                'Credit ${CurrencyUtils.formatPaiseToRupees(totals.received)}',
                style: AppTypography.amount(
                  context,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: c.credit,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: c.borderHairline),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: _buildStatColumn(
                  context,
                  label: 'Received',
                  value: CurrencyUtils.formatPaiseToRupees(totals.received),
                  color: c.credit,
                ),
              ),
              Container(
                height: 28,
                width: 1,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                color: c.borderHairline,
              ),
              Expanded(
                child: _buildStatColumn(
                  context,
                  label: 'Net Cash Flow',
                  value: CurrencyUtils.formatPaiseToRupees(
                    totals.net,
                    showPositiveSign: true,
                  ),
                  color: totals.net >= 0 ? c.credit : c.debit,
                ),
              ),
              Container(
                height: 28,
                width: 1,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                color: c.borderHairline,
              ),
              SizedBox(
                width: 52,
                child: _buildStatColumn(
                  context,
                  label: 'Txns',
                  value: '${totals.txnCount}',
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      Icons.swap_horiz_outlined,
                      size: 18,
                      color: c.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Include self-transfers',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: c.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 48,
                child: Transform.scale(
                  scale: 0.82,
                  child: Switch(
                    value: includeTransfers,
                    onChanged: onToggleTransfers,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatColumn(
    BuildContext context, {
    required String label,
    required String value,
    required Color color,
  }) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: c.textSecondary,
              ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: AppTypography.amount(
              context,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: color,
            ),
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}
