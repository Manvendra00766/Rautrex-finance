import 'package:flutter/material.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';

class TopMerchantsList extends StatelessWidget {
  final List<MerchantTotal> merchants;

  const TopMerchantsList({
    super.key,
    required this.merchants,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    if (merchants.isEmpty) {
      return const SizedBox.shrink();
    }

    return PremiumCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Top Merchants',
            trailing: Text(
              'Top ${merchants.length}',
              style: theme.textTheme.labelSmall?.copyWith(color: c.textSecondary),
            ),
          ),
          const SizedBox(height: 12),
          for (int i = 0; i < merchants.length; i++) ...[
            if (i > 0) Divider(height: 1, color: c.borderHairline),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${i + 1}',
                      style: AppTypography.amount(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          MerchantNormaliser.formatDisplay(
                            merchants[i].merchant,
                          ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: c.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${merchants[i].count} payment${merchants[i].count > 1 ? "s" : ""}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyUtils.formatPaiseToRupees(merchants[i].total),
                    style: AppTypography.amount(
                      context,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.debit,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
