import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/features/budget/domain/budget_models.dart';

class BudgetCard extends StatelessWidget {
  final BudgetStatus status;
  final VoidCallback onEditBudget;

  const BudgetCard({
    super.key,
    required this.status,
    required this.onEditBudget,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    if (!status.hasBudget || status.state == BudgetHealthState.none) {
      return PremiumCard(
        key: const Key('home_budget_card_empty'),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: c.surfaceSubtle,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.borderHairline, width: 1),
                  ),
                  child: Icon(
                    Icons.track_changes_outlined,
                    size: 19,
                    color: c.accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Monthly budget',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Set a spending cap with live progress alerts.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: c.textSecondary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                key: const Key('budget_set_button'),
                onPressed: onEditBudget,
                style: FilledButton.styleFrom(
                  backgroundColor: c.accent,
                  foregroundColor: c.onAccent,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                ),
                child: const Text('Set budget'),
              ),
            ),
          ],
        ),
      );
    }

    final budgetPaise = status.budget!;
    final spentText = BudgetCalculator.formatCompactRupees(status.spent);
    final budgetText = BudgetCalculator.formatCompactRupees(budgetPaise);
    final ratio = (status.spent / budgetPaise).clamp(0.0, 1.0);

    final Color barColor;
    final Color badgeBg;
    final Color badgeFg;
    switch (status.state) {
      case BudgetHealthState.exceeded:
        barColor = c.debit;
        badgeBg = c.debit.withValues(alpha: 0.12);
        badgeFg = c.debit;
      case BudgetHealthState.warning:
        barColor = c.warning;
        badgeBg = c.warningBg;
        badgeFg = c.warning;
      case BudgetHealthState.ok:
      case BudgetHealthState.none:
        barColor = c.accent;
        badgeBg = c.surfaceSubtle;
        badgeFg = c.textSecondary;
    }

    final String remainingText;
    final String allowanceText;
    if (status.state == BudgetHealthState.exceeded) {
      final overText =
          BudgetCalculator.formatCompactRupees(status.overBudgetPaise);
      remainingText = '$overText over budget';
      allowanceText = '₹0/day left';
    } else {
      final remText = BudgetCalculator.formatCompactRupees(status.remaining);
      final perDayText = BudgetCalculator.formatCompactRupees(
        status.dailyAllowancePaise ?? 0,
      );
      remainingText = '$remText left';
      allowanceText = '$perDayText/day left';
    }

    return PremiumCard(
      key: const Key('home_budget_card'),
      onTap: onEditBudget,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'MONTHLY BUDGET',
                  style: AppTypography.sectionLabel(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${status.percent.round()}%',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: badgeFg,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTypography.tabularFeatures,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                key: const Key('budget_edit_button'),
                tooltip: 'Edit budget',
                onPressed: onEditBudget,
                icon: Icon(
                  Icons.edit_outlined,
                  size: 16,
                  color: c.textSecondary,
                ),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$spentText of $budgetText',
            style: AppTypography.amount(
              context,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: c.silverLight,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                remainingText,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: status.state == BudgetHealthState.exceeded
                      ? c.debit
                      : c.textSecondary,
                  fontWeight: FontWeight.w500,
                  fontFeatures: AppTypography.tabularFeatures,
                ),
              ),
              Text(
                '· $allowanceText',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: c.textSecondary,
                  fontWeight: FontWeight.w500,
                  fontFeatures: AppTypography.tabularFeatures,
                ),
              ),
              Text(
                '· ${status.daysLeft} ${status.daysLeft == 1 ? 'day' : 'days'} left in period',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
