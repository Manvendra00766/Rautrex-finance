import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/constants/date_range_preset.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/core/utils/atm_utils.dart';
import 'package:rautrex_test/core/utils/date_format_utils.dart';
import 'package:rautrex_test/core/utils/period_utils.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/budget/domain/budget_models.dart';
import 'package:rautrex_test/features/home/presentation/widgets/budget_card.dart';
import 'package:rautrex_test/features/home/presentation/widgets/daily_spend_chart.dart';
import 'package:rautrex_test/features/home/presentation/widgets/spend_summary_card.dart';
import 'package:rautrex_test/features/home/presentation/widgets/top_merchants_list.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';

class HomeView extends StatefulWidget {
  final TransactionRepository repository;
  final AnalyticsRepository analyticsRepository;
  final void Function(DateTime day) onDaySelected;
  final VoidCallback onSeedRequested;
  final VoidCallback onBackfillRequested;
  final VoidCallback onPermissionRequested;
  final bool hasSmsPermission;
  final UserProfile userProfile;
  final BudgetRepository? budgetRepository;
  final VoidCallback? onEditBudgetRequested;

  const HomeView({
    super.key,
    required this.repository,
    required this.analyticsRepository,
    required this.onDaySelected,
    required this.onSeedRequested,
    required this.onBackfillRequested,
    required this.onPermissionRequested,
    required this.hasSmsPermission,
    this.userProfile = UserProfile.empty,
    this.budgetRepository,
    this.onEditBudgetRequested,
  });

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  DateRangePreset _selectedPreset = DateRangePreset.today;
  DateTimeRange? _customRange;
  bool _includeTransfers = false;

  bool _isLoading = true;
  StreamSubscription<void>? _repoSub;
  StreamSubscription<BudgetStatus>? _budgetSub;
  BudgetStatus _budgetStatus = BudgetStatus.empty();
  AnalyticsTotals _totals = AnalyticsTotals.zero;
  PeriodComparison _comparison = PeriodComparison.zero;
  int _currentPeriodSpentExclTransfers = 0;
  List<DailyTotal> _dailyTotals = <DailyTotal>[];
  List<MerchantTotal> _topMerchants = <MerchantTotal>[];
  List<Transaction> _recentTransactions = <Transaction>[];

  @override
  void initState() {
    super.initState();
    _repoSub = widget.repository.changes.listen((_) {
      if (mounted) _loadData();
    });
    if (widget.budgetRepository != null) {
      _budgetStatus = widget.budgetRepository!.currentStatus;
      _budgetSub = widget.budgetRepository!.watchBudgetStatus().listen((status) {
        if (mounted) {
          setState(() => _budgetStatus = status);
        }
      });
    }
    _loadData();
  }

  @override
  void didUpdateWidget(covariant HomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _repoSub?.cancel();
      _repoSub = widget.repository.changes.listen((_) {
        if (mounted) _loadData();
      });
    }
    if (oldWidget.budgetRepository != widget.budgetRepository) {
      _budgetSub?.cancel();
      if (widget.budgetRepository != null) {
        _budgetStatus = widget.budgetRepository!.currentStatus;
        _budgetSub =
            widget.budgetRepository!.watchBudgetStatus().listen((status) {
          if (mounted) {
            setState(() => _budgetStatus = status);
          }
        });
      }
    }
    if (oldWidget.userProfile != widget.userProfile) {
      _loadData();
    }
  }

  @override
  void dispose() {
    _repoSub?.cancel();
    _budgetSub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final now = DateTime.now();
    final monthStartDay = widget.userProfile.monthStartDay;
    final range = _selectedPreset.calculateRange(
      now,
      customRange: _customRange,
      monthStartDay: monthStartDay,
    );
    final DateTime? prevStart = _selectedPreset == DateRangePreset.thisMonth
        ? PeriodUtils.previousPeriodStartFor(range.start, monthStartDay)
        : null;

    final periodStart = PeriodUtils.periodStartFor(now, monthStartDay);
    final periodEnd = PeriodUtils.periodEndFor(now, monthStartDay);

    final totalsFuture = widget.analyticsRepository.totalsForRange(
      range.start,
      range.end,
      includeTransfers: _includeTransfers,
    );
    final comparisonFuture = widget.analyticsRepository.comparison(
      range.start,
      range.end,
      includeTransfers: _includeTransfers,
      previousStart: prevStart,
    );
    final dailyFuture = widget.analyticsRepository.dailyTotals(
      range.start,
      range.end,
      includeTransfers: _includeTransfers,
    );
    final merchantsFuture = widget.analyticsRepository.topMerchants(
      range.start,
      range.end,
      limit: 5,
      includeTransfers: _includeTransfers,
    );
    final recentFuture = widget.repository.getAll(limit: 5);
    final currentMonthTotalsFuture = widget.analyticsRepository.totalsForRange(
      periodStart,
      periodEnd,
      includeTransfers: false,
    );

    final results = await Future.wait([
      totalsFuture,
      comparisonFuture,
      dailyFuture,
      merchantsFuture,
      recentFuture,
      currentMonthTotalsFuture,
      if (widget.budgetRepository != null)
        widget.budgetRepository!.getBudgetStatus(),
    ]);

    if (mounted) {
      setState(() {
        _totals = results[0] as AnalyticsTotals;
        _comparison = results[1] as PeriodComparison;
        _dailyTotals = results[2] as List<DailyTotal>;
        _topMerchants = results[3] as List<MerchantTotal>;
        _recentTransactions = results[4] as List<Transaction>;
        _currentPeriodSpentExclTransfers =
            (results[5] as AnalyticsTotals).spent;
        if (widget.budgetRepository != null && results.length > 6) {
          _budgetStatus = results[6] as BudgetStatus;
        }
        _isLoading = false;
      });
    }
  }

  Future<void> _selectCustomRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: _customRange ??
          DateTimeRange(
            start: DateTime.now().subtract(const Duration(days: 30)),
            end: DateTime.now(),
          ),
    );

    if (picked != null) {
      setState(() {
        _customRange = picked;
        _selectedPreset = DateRangePreset.custom;
      });
      _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    if (_isLoading) {
      return const SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 88),
        child: HomeLoadingSkeleton(),
      );
    }

    if (_totals.txnCount == 0 && _recentTransactions.isEmpty) {
      return _buildEmptyState(context);
    }

    final showSalaryOrIncomeCard = widget.userProfile.salaryDay != null ||
        (widget.userProfile.monthlyIncomePaise != null &&
            widget.userProfile.monthlyIncomePaise! > 0);
    final greeting = PeriodUtils.greetingForTime(
      DateTime.now(),
      widget.userProfile.displayName,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 88),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            greeting,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w500,
              color: c.textPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (!widget.hasSmsPermission) _buildPermissionPrompt(context),
        if (showSalaryOrIncomeCard) ...[
          _buildSalaryIncomeCard(context),
          const SizedBox(height: 16),
        ],
        if (widget.budgetRepository != null) ...[
          BudgetCard(
            status: _budgetStatus,
            onEditBudget: widget.onEditBudgetRequested ?? () {},
          ),
          const SizedBox(height: 16),
        ],
        // Range Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: DateRangePreset.values.map((preset) {
              final isSelected = _selectedPreset == preset;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: RautrexFilterChip(
                  label: preset.label,
                  selected: isSelected,
                  onSelected: (_) {
                    if (preset == DateRangePreset.custom) {
                      _selectCustomRange();
                    } else {
                      setState(() => _selectedPreset = preset);
                      _loadData();
                    }
                  },
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 16),
        // Summary Card
        FadeSlideIn(
          index: 0,
          child: SpendSummaryCard(
            totals: _totals,
            comparison: _comparison,
            includeTransfers: _includeTransfers,
            onToggleTransfers: (val) {
              setState(() => _includeTransfers = val);
              _loadData();
            },
          ),
        ),
        const SizedBox(height: 16),
        // Daily Spend Bar Chart
        FadeSlideIn(
          index: 1,
          child: DailySpendChart(
            dailyTotals: _dailyTotals,
            onDayTapped: (day) => widget.onDaySelected(day.date),
          ),
        ),
        const SizedBox(height: 16),
        // Top Merchants
        if (_topMerchants.isNotEmpty) ...[
          FadeSlideIn(
            index: 2,
            child: TopMerchantsList(merchants: _topMerchants),
          ),
          const SizedBox(height: 16),
        ],
        // Recent Transactions Section
        if (_recentTransactions.isNotEmpty) ...[
          FadeSlideIn(
            index: 3,
            child: PremiumCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    title: 'Recent Activity',
                    trailing: Text(
                      'Latest ${_recentTransactions.length}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (int i = 0; i < _recentTransactions.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: c.borderHairline),
                    _buildRecentTxTile(_recentTransactions[i]),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRecentTxTile(Transaction tx) {
    final c = context.colors;
    final theme = Theme.of(context);

    String? thirdLine;
    if (tx.category == 'Cash' || tx.merchant == 'ATM withdrawal') {
      thirdLine = AtmUtils.extractAtmLocation(tx.rawText);
    } else if (tx.upiRef != null && tx.upiRef!.isNotEmpty) {
      thirdLine = 'UPI: ${tx.upiRef}';
    }

    final amountColor = tx.isTransfer
        ? c.transfer
        : (tx.isDebit ? c.debit : c.credit);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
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
              tx.isTransfer
                  ? Icons.swap_horiz_outlined
                  : (tx.isDebit
                      ? Icons.north_east_outlined
                      : Icons.south_west_outlined),
              color: amountColor,
              size: 17,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tx.displayMerchant,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: c.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  tx.category != null && tx.category!.isNotEmpty
                      ? '${DateFormatUtils.formatDateTime(tx.timestamp)} · ${tx.category}'
                      : DateFormatUtils.formatDateTime(tx.timestamp),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: c.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (thirdLine != null && thirdLine.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    thirdLine,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: c.textSecondary,
                      fontSize: 11,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 0,
            child: Text(
              tx.formattedAmount,
              textAlign: TextAlign.right,
              maxLines: 1,
              style: AppTypography.amount(
                context,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: amountColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSalaryIncomeCard(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    final salaryDay = widget.userProfile.salaryDay;
    final incomePaise = widget.userProfile.monthlyIncomePaise;

    final int? daysLeft = salaryDay != null
        ? PeriodUtils.daysUntilSalary(DateTime.now(), salaryDay)
        : null;

    int? spentPercent;
    double progressRatio = 0.0;
    if (incomePaise != null && incomePaise > 0) {
      spentPercent =
          ((_currentPeriodSpentExclTransfers * 100) / incomePaise).round();
      progressRatio =
          (_currentPeriodSpentExclTransfers / incomePaise).clamp(0.0, 1.0);
    }

    return PremiumCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (daysLeft != null)
            Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: c.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Salary in $daysLeft ${daysLeft == 1 ? 'day' : 'days'}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          if (spentPercent != null) ...[
            if (daysLeft != null) const SizedBox(height: 8),
            Text(
              'Spent $spentPercent% of monthly income this period',
              style: theme.textTheme.bodySmall?.copyWith(color: c.textSecondary),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progressRatio,
                minHeight: 5,
                backgroundColor: c.silverLight,
                valueColor: AlwaysStoppedAnimation<Color>(c.accent),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPermissionPrompt(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    return PremiumCard(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      color: c.surfaceSoft,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.bolt_outlined, color: c.accent, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Automated SMS Tracking',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  'Enable SMS access to scan 30 days and capture payments live.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: widget.onPermissionRequested,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('Enable'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 108,
              height: 108,
              decoration: BoxDecoration(
                color: c.surface,
                shape: BoxShape.circle,
                border: Border.all(color: c.borderHairline, width: 1),
              ),
              child: Center(
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: c.surfaceSubtle,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.receipt_long_outlined,
                    size: 36,
                    color: c.accent,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              AppConstants.emptyTransactionsTitle,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                AppConstants.emptyTransactionsSubtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: c.textSecondary,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: widget.hasSmsPermission
                  ? widget.onBackfillRequested
                  : widget.onPermissionRequested,
              icon: Icon(
                widget.hasSmsPermission
                    ? Icons.history_outlined
                    : Icons.bolt_outlined,
              ),
              label: Text(
                widget.hasSmsPermission
                    ? 'Backfill Past 30 Days'
                    : 'Enable SMS Tracking',
              ),
            ),
            if (kDebugMode) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: widget.onSeedRequested,
                icon: const Icon(Icons.add_circle_outline_outlined),
                label: const Text('Seed Sample Transactions'),
              ),
            ],
            if (widget.budgetRepository != null) ...[
              const SizedBox(height: 20),
              BudgetCard(
                status: _budgetStatus,
                onEditBudget: widget.onEditBudgetRequested ?? () {},
              ),
            ],
          ],
        ),
      ),
    );
  }
}
