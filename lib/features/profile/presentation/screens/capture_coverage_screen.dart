import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/profile/data/capture_coverage.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';

class CaptureCoverageScreen extends StatefulWidget {
  final TransactionRepository transactionRepository;
  final ProfileRepository profileRepository;
  final DateTime Function()? nowProvider;

  const CaptureCoverageScreen({
    super.key,
    required this.transactionRepository,
    required this.profileRepository,
    this.nowProvider,
  });

  @override
  State<CaptureCoverageScreen> createState() => _CaptureCoverageScreenState();
}

class _CaptureCoverageScreenState extends State<CaptureCoverageScreen> {
  CaptureCoverageReport? _report;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final txs = await widget.transactionRepository.getAll(limit: 5000);
    final accounts = await widget.profileRepository.listAccounts();
    final report = CaptureCoverageCalculator.compute(
      transactions: txs,
      userAccounts: accounts,
      now: widget.nowProvider?.call(),
    );
    if (!mounted) return;
    setState(() {
      _report = report;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Capture coverage'),
      ),
      body: SafeArea(
        child: _loading
            ? Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.accent,
                ),
              )
            : _report == null || _report!.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No automatic SMS or notification payments recorded in the last 30 days.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                    children: [
                      PremiumCard(
                        padding: const EdgeInsets.all(16),
                        color: colors.surfaceSoft,
                        child: Text(
                          'Last 30 days on this device. Shows which payments arrived by SMS, by payment-app notification, or merged from both.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                            height: 1.45,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'OVERALL (30 DAYS)',
                        style: AppTypography.sectionLabel(context),
                      ),
                      const SizedBox(height: 8),
                      _CoverageRowCard(
                        key: const Key('capture_coverage_total_card'),
                        row: _report!.total,
                        highlight: true,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'PER BANK / ACCOUNT',
                        style: AppTypography.sectionLabel(context),
                      ),
                      const SizedBox(height: 8),
                      for (int i = 0; i < _report!.rows.length; i++) ...[
                        _CoverageRowCard(row: _report!.rows[i]),
                        if (i < _report!.rows.length - 1)
                          const SizedBox(height: 10),
                      ],
                    ],
                  ),
      ),
    );
  }
}

class _CoverageRowCard extends StatelessWidget {
  final BankCaptureCoverage row;
  final bool highlight;

  const _CoverageRowCard({
    super.key,
    required this.row,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);

    return PremiumCard(
      padding: const EdgeInsets.all(16),
      color: highlight ? colors.surfaceSoft : colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  row.label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                fit: FlexFit.loose,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: colors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.borderHairline),
                  ),
                  child: Text(
                    '${row.notificationOnlyPercent}% notif-only',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
              _MetricBadge(label: 'SMS only', count: row.smsOnlyCount),
              _MetricBadge(label: 'Notif only', count: row.notificationOnlyCount),
              _MetricBadge(label: 'Both', count: row.bothCount),
              _MetricBadge(label: 'Total', count: row.totalCount),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricBadge extends StatelessWidget {
  final String label;
  final int count;

  const _MetricBadge({required this.label, required this.count});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          count.toString(),
          style: AppTypography.amount(
            context,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: colors.textPrimary,
          ),
        ),
      ],
    );
  }
}
