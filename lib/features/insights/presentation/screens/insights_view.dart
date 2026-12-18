import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:rautrex_test/core/constants/date_range_preset.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/core/utils/date_format_utils.dart';
import 'package:rautrex_test/core/utils/period_utils.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

class InsightsView extends StatefulWidget {
  final AnalyticsRepository analyticsRepository;
  final TransactionRepository? repository;
  final int monthStartDay;

  const InsightsView({
    super.key,
    required this.analyticsRepository,
    this.repository,
    this.monthStartDay = 1,
  });

  @override
  State<InsightsView> createState() => _InsightsViewState();
}

class _InsightsViewState extends State<InsightsView> {
  DateRangePreset _selectedPreset = DateRangePreset.thirtyDays;
  DateTimeRange? _customRange;
  bool _includeTransfers = false;

  bool _isLoading = true;
  StreamSubscription<void>? _repoSub;
  List<CategoryTotal> _categoryTotals = <CategoryTotal>[];
  List<MonthlyTotal> _monthlyTrends = <MonthlyTotal>[];
  List<Transaction> _largestTransactions = <Transaction>[];
  List<WeekdaySpend> _weekdayPattern = <WeekdaySpend>[];

  @override
  void initState() {
    super.initState();
    _repoSub = widget.repository?.changes.listen((_) {
      if (mounted) _loadInsights();
    });
    _loadInsights();
  }

  @override
  void didUpdateWidget(covariant InsightsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _repoSub?.cancel();
      _repoSub = widget.repository?.changes.listen((_) {
        if (mounted) _loadInsights();
      });
    }
    if (oldWidget.monthStartDay != widget.monthStartDay) {
      _loadInsights();
    }
  }

  @override
  void dispose() {
    _repoSub?.cancel();
    super.dispose();
  }

  Future<void> _loadInsights() async {
    setState(() => _isLoading = true);
    final now = DateTime.now();
    final monthStartDay = widget.monthStartDay;
    final range = _selectedPreset.calculateRange(
      now,
      customRange: _customRange,
      monthStartDay: monthStartDay,
    );

    // 6 periods ago for monthly trend, honouring monthStartDay
    final currentPeriodStart = PeriodUtils.periodStartFor(now, monthStartDay);
    final endOfThisPeriod = PeriodUtils.periodEndFor(now, monthStartDay);
    final sixPeriodsAgo = DateTime(
      currentPeriodStart.year,
      currentPeriodStart.month - 5,
      currentPeriodStart.day,
    );

    final catFuture = widget.analyticsRepository.categoryTotals(
      range.start,
      range.end,
      includeTransfers: _includeTransfers,
    );
    final monthlyFuture = widget.analyticsRepository.monthlyTotals(
      sixPeriodsAgo,
      endOfThisPeriod,
      includeTransfers: _includeTransfers,
      monthStartDay: monthStartDay,
    );
    final largestFuture = widget.analyticsRepository.largestTransactions(
      range.start,
      range.end,
      limit: 10,
      includeTransfers: _includeTransfers,
    );
    final weekdayFuture = widget.analyticsRepository.weekdaySpendPattern(
      range.start,
      range.end,
      includeTransfers: _includeTransfers,
    );

    final results = await Future.wait([
      catFuture,
      monthlyFuture,
      largestFuture,
      weekdayFuture,
    ]);

    if (mounted) {
      setState(() {
        _categoryTotals = results[0] as List<CategoryTotal>;
        _monthlyTrends = results[1] as List<MonthlyTotal>;
        _largestTransactions = results[2] as List<Transaction>;
        _weekdayPattern = results[3] as List<WeekdaySpend>;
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
      _loadInsights();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 88),
      children: [
        // Range Chips & Transfers Toggle
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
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
                            _loadInsights();
                          }
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            IconButton(
              tooltip: _includeTransfers
                  ? 'Transfers Included'
                  : 'Transfers Excluded',
              icon: Icon(
                Icons.swap_horiz_outlined,
                color: _includeTransfers ? c.accent : c.silverDark,
              ),
              onPressed: () {
                setState(() => _includeTransfers = !_includeTransfers);
                _loadInsights();
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_isLoading)
          const HomeLoadingSkeleton()
        else ...[
          FadeSlideIn(index: 0, child: _buildCategoryBreakdownCard(context)),
          const SizedBox(height: 16),
          FadeSlideIn(index: 1, child: _buildMonthlyTrendCard(context)),
          const SizedBox(height: 16),
          FadeSlideIn(index: 2, child: _buildLargestTransactionsCard(context)),
          const SizedBox(height: 16),
          FadeSlideIn(index: 3, child: _buildWeekdayPatternCard(context)),
        ],
      ],
    );
  }

  Widget _buildCategoryBreakdownCard(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    return PremiumCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Category Breakdown',
            trailing: Text(
              '${_categoryTotals.length} categories',
              style: theme.textTheme.labelSmall?.copyWith(color: c.textSecondary),
            ),
          ),
          const SizedBox(height: 16),
          if (_categoryTotals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No category spend for this period.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ),
            )
          else
            ..._categoryTotals.map((cat) {
              final ratio = (cat.percentage / 100.0).clamp(0.0, 1.0);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            cat.category,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                              color: c.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 180),
                          child: Text(
                            '${CurrencyUtils.formatPaiseToRupees(cat.total)} (${cat.percentage}%)',
                            style: AppTypography.amount(
                              context,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 6,
                        backgroundColor: c.silverLight,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          c.colorForCategory(cat.category),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildMonthlyTrendCard(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    int maxMonthlyPaise = 0;
    for (final m in _monthlyTrends) {
      if (m.spent > maxMonthlyPaise) maxMonthlyPaise = m.spent;
      if (m.received > maxMonthlyPaise) maxMonthlyPaise = m.received;
    }
    final maxRupees = math.max(100.0, maxMonthlyPaise / 100.0);

    return PremiumCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  'Monthly Trend (Last 6 Months)',
                  style: AppTypography.sectionLabel(context),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildLegendDot(c.debit, 'Spent'),
                    const SizedBox(width: 10),
                    _buildLegendDot(c.credit, 'Received'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_monthlyTrends.isEmpty)
            Center(
              child: Text(
                'No monthly data recorded.',
                style: theme.textTheme.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            )
          else
            ..._monthlyTrends.map((m) {
              final monthName = _monthName(m.monthStart.month);
              final spentRatio = (m.spent / 100.0) / maxRupees;
              final recRatio = (m.received / 100.0) / maxRupees;

              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            '$monthName ${m.monthStart.year}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'S: ${CurrencyUtils.formatPaiseToRupees(m.spent)}  |  R: ${CurrencyUtils.formatPaiseToRupees(m.received)}',
                            style: AppTypography.amount(
                              context,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: c.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: spentRatio.clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: c.silverLight,
                        valueColor: AlwaysStoppedAnimation<Color>(c.debit),
                      ),
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: recRatio.clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: c.silverLight,
                        valueColor: AlwaysStoppedAnimation<Color>(c.credit),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildLegendDot(Color color, String label) {
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildLargestTransactionsCard(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    return PremiumCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Largest Transactions',
            trailing: Text(
              'Top ${_largestTransactions.length}',
              style: theme.textTheme.labelSmall?.copyWith(color: c.textSecondary),
            ),
          ),
          const SizedBox(height: 12),
          if (_largestTransactions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  'No debits in this range.',
                  style: theme.textTheme.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ),
            )
          else
            for (int i = 0; i < _largestTransactions.length; i++) ...[
              if (i > 0) Divider(height: 1, color: c.borderHairline),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${i + 1}',
                        style: AppTypography.amount(
                          context,
                          fontSize: 11,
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
                            _largestTransactions[i].displayMerchant,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                              color: c.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            DateFormatUtils.formatDateTime(
                              _largestTransactions[i].timestamp,
                            ),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: c.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: Text(
                        _largestTransactions[i].formattedAmount,
                        style: AppTypography.amount(
                          context,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: c.debit,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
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

  Widget _buildWeekdayPatternCard(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    int maxAvg = 0;
    for (final w in _weekdayPattern) {
      if (w.averageSpent > maxAvg) maxAvg = w.averageSpent;
    }
    final maxRupees = math.max(10.0, maxAvg / 100.0);

    return PremiumCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Weekday Spend Pattern',
            trailing: Text(
              'Mon–Sun Avg',
              style: theme.textTheme.labelSmall?.copyWith(color: c.textSecondary),
            ),
          ),
          const SizedBox(height: 16),
          ..._weekdayPattern.map((w) {
            final name = dayNames[(w.weekday - 1).clamp(0, 6)];
            final ratio = (w.averageSpent / 100.0) / maxRupees;

            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 36,
                    child: Text(
                      name,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ratio.clamp(0.0, 1.0),
                        minHeight: 7,
                        backgroundColor: c.silverLight,
                        valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 84,
                    child: Text(
                      CurrencyUtils.formatPaiseToRupees(w.averageSpent),
                      style: AppTypography.amount(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  String _monthName(int month) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return months[(month - 1).clamp(0, 11)];
  }
}
