import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rautrex_test/core/rules/account_matcher.dart';
import 'package:rautrex_test/core/rules/category_rule.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/core/utils/atm_utils.dart';
import 'package:rautrex_test/core/utils/date_format_utils.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/transactions/presentation/widgets/transaction_detail_sheet.dart';

class TransactionsView extends StatefulWidget {
  final TransactionRepository repository;
  final VoidCallback? onTransactionChanged;
  final DateTime? filterDay;
  final List<UserAccount> userAccounts;

  const TransactionsView({
    super.key,
    required this.repository,
    this.onTransactionChanged,
    this.filterDay,
    this.userAccounts = const <UserAccount>[],
  });

  @override
  State<TransactionsView> createState() => _TransactionsViewState();
}

class _TransactionsViewState extends State<TransactionsView> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<Transaction> _allTransactions = <Transaction>[];
  List<Transaction> _filteredTransactions = <Transaction>[];
  bool _isLoading = true;

  // Filters
  String _selectedDirection = 'all'; // all, debit, credit
  String _selectedKind = 'all'; // all, spend, income, transfer
  String _selectedCategory = 'all'; // all, Food, Groceries, ...

  // Paging
  static const int _pageSize = 30;
  int _displayedCount = _pageSize;
  StreamSubscription<void>? _repoSub;

  @override
  void initState() {
    super.initState();
    _repoSub = widget.repository.changes.listen((_) {
      if (mounted) _loadTransactions();
    });
    _loadTransactions();
    _searchController.addListener(_applyFilters);
    _scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant TransactionsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _repoSub?.cancel();
      _repoSub = widget.repository.changes.listen((_) {
        if (mounted) _loadTransactions();
      });
    }
    if (widget.filterDay != oldWidget.filterDay) {
      _applyFilters();
    }
  }

  @override
  void dispose() {
    _repoSub?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      if (_displayedCount < _filteredTransactions.length) {
        setState(() {
          _displayedCount = (_displayedCount + _pageSize).clamp(0, _filteredTransactions.length);
        });
      }
    }
  }

  Future<void> _loadTransactions() async {
    setState(() => _isLoading = true);
    final list = await widget.repository.getAll();
    if (mounted) {
      setState(() {
        _allTransactions = list;
        _isLoading = false;
        _applyFilters();
      });
    }
  }

  void _applyFilters() {
    final query = _searchController.text.trim().toLowerCase();

    final result = _allTransactions.where((tx) {
      // 1. Filter by specific day (if requested, e.g. tapped from chart)
      if (widget.filterDay != null) {
        final txDay = DateTime(tx.timestamp.year, tx.timestamp.month, tx.timestamp.day);
        final targetDay = DateTime(widget.filterDay!.year, widget.filterDay!.month, widget.filterDay!.day);
        if (txDay != targetDay) return false;
      }

      // 2. Filter by direction
      if (_selectedDirection == 'debit' && !tx.isDebit) return false;
      if (_selectedDirection == 'credit' && !tx.isCredit) return false;

      // 3. Filter by kind
      if (_selectedKind == 'spend' && tx.kind != TransactionKind.spend) return false;
      if (_selectedKind == 'income' && tx.kind != TransactionKind.income) return false;
      if (_selectedKind == 'transfer' && tx.kind != TransactionKind.transfer) return false;

      // 4. Filter by category
      if (_selectedCategory != 'all' && (tx.category ?? 'Other') != _selectedCategory) return false;

      // 5. Search query (matches merchant or formatted amount or paise)
      if (query.isNotEmpty) {
        final matchesMerchant = tx.merchant.toLowerCase().contains(query) ||
            tx.displayMerchant.toLowerCase().contains(query);
        final matchesAmount = tx.amount.toString().contains(query) ||
            tx.formattedAmount.toLowerCase().contains(query);
        final matchesUpi = tx.upiRef?.toLowerCase().contains(query) ?? false;
        if (!matchesMerchant && !matchesAmount && !matchesUpi) return false;
      }

      return true;
    }).toList();

    setState(() {
      _filteredTransactions = result;
      _displayedCount = _pageSize.clamp(0, result.isEmpty ? 0 : result.length);
    });
  }

  void _onRowTapped(Transaction tx) {
    TransactionDetailSheet.show(
      context,
      transaction: tx,
      repository: widget.repository,
      userAccounts: widget.userAccounts,
      onUpdated: () {
        _loadTransactions();
        widget.onTransactionChanged?.call();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    return Column(
      children: [
        // Search & Filters Header
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Column(
            children: [
              TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Search merchant, amount, or UPI ref...',
                  prefixIcon: Icon(Icons.search_outlined, color: c.textSecondary),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: Icon(Icons.clear_outlined, color: c.textSecondary),
                          onPressed: () {
                            _searchController.clear();
                            _applyFilters();
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: c.surfaceSubtle,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Filter Chips Carousel
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildFilterChip('All', _selectedDirection == 'all', () {
                      setState(() => _selectedDirection = 'all');
                      _applyFilters();
                    }),
                    _buildFilterChip('Debits', _selectedDirection == 'debit', () {
                      setState(() => _selectedDirection = 'debit');
                      _applyFilters();
                    }),
                    _buildFilterChip('Credits', _selectedDirection == 'credit', () {
                      setState(() => _selectedDirection = 'credit');
                      _applyFilters();
                    }),
                    const SizedBox(width: 6),
                    Container(height: 18, width: 1, color: c.borderHairline),
                    const SizedBox(width: 10),
                    _buildFilterChip('Transfers', _selectedKind == 'transfer', () {
                      setState(() {
                        _selectedKind =
                            _selectedKind == 'transfer' ? 'all' : 'transfer';
                      });
                      _applyFilters();
                    }),
                    const SizedBox(width: 6),
                    Container(height: 18, width: 1, color: c.borderHairline),
                    const SizedBox(width: 10),
                    ...CategoryRule.defaultCategories.map((cat) {
                      return _buildFilterChip(cat, _selectedCategory == cat, () {
                        setState(() {
                          _selectedCategory =
                              _selectedCategory == cat ? 'all' : cat;
                        });
                        _applyFilters();
                      });
                    }),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Transactions List View (Lazy Paging with Day Grouping)
        Expanded(
          child: _isLoading
              ? const TransactionsLoadingSkeleton()
              : _filteredTransactions.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.search_off_outlined,
                            size: 44,
                            color: c.silverDark,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No transactions match the filter.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    )
                  : _buildGroupedListView(),
        ),
      ],
    );
  }

  Widget _buildFilterChip(String label, bool isSelected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: RautrexFilterChip(
        label: label,
        selected: isSelected,
        onSelected: (_) => onTap(),
      ),
    );
  }

  Widget _buildGroupedListView() {
    final displayedItems = _filteredTransactions.take(_displayedCount).toList();

    // Group displayed items by day
    final dayGroups = <DateTime, List<Transaction>>{};
    for (final tx in displayedItems) {
      final dayKey = DateTime(tx.timestamp.year, tx.timestamp.month, tx.timestamp.day);
      dayGroups.putIfAbsent(dayKey, () => []).add(tx);
    }

    final sortedDays = dayGroups.keys.toList()
      ..sort((a, b) => b.compareTo(a)); // newest first

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 88),
      itemCount:
          sortedDays.length + (_displayedCount < _filteredTransactions.length ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == sortedDays.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: SilverShimmer(child: ShimmerBox(height: 56, radius: 16)),
          );
        }

        final day = sortedDays[index];
        final txnsInDay = dayGroups[day]!;
        final dayLabel = _formatDayHeader(day);

        return FadeSlideIn(
          index: index,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8, left: 2),
                  child: Text(
                    dayLabel.toUpperCase(),
                    style: AppTypography.sectionLabel(context),
                  ),
                ),
                PremiumCard(
                  child: Column(
                    children: [
                      for (int i = 0; i < txnsInDay.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            color: context.colors.borderHairline,
                          ),
                        _buildTransactionRow(txnsInDay[i]),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatDayHeader(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));

    if (day == today) {
      return 'Today • ${day.day}/${day.month}';
    } else if (day == yesterday) {
      return 'Yesterday • ${day.day}/${day.month}';
    } else {
      return '${day.day} ${_monthName(day.month)} ${day.year}';
    }
  }

  String _monthName(int month) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return months[(month - 1).clamp(0, 11)];
  }

  Widget _buildTransactionRow(Transaction tx) {
    final c = context.colors;
    final theme = Theme.of(context);
    final matchedAccount = AccountMatcher.match(
      tx.accountHint,
      widget.userAccounts,
      rawText: tx.rawText,
    );

    String? thirdLine;
    if (tx.category == 'Cash' || tx.merchant == 'ATM withdrawal') {
      thirdLine = AtmUtils.extractAtmLocation(tx.rawText);
    } else if (tx.upiRef != null && tx.upiRef!.isNotEmpty) {
      thirdLine = 'UPI: ${tx.upiRef}';
    }

    final amountColor = tx.isTransfer
        ? c.transfer
        : (tx.isDebit ? c.debit : c.credit);

    return InkWell(
      onTap: () => _onRowTapped(tx),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        DateFormatUtils.formatTime(tx.timestamp),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: c.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: c.borderHairline, width: 1),
                        ),
                        child: Text(
                          tx.category ?? 'Other',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: c.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (matchedAccount != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceSubtle,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: c.silver, width: 1),
                          ),
                          child: Text(
                            matchedAccount.displayLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: c.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (tx.isTransfer)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.transfer.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'TRANSFER',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4,
                              color: c.transfer,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                  if (thirdLine != null && thirdLine.isNotEmpty) ...[
                    const SizedBox(height: 3),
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
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 104),
              child: Text(
                tx.formattedAmount,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
      ),
    );
  }
}
