import 'package:rautrex_test/core/utils/period_utils.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

class AnalyticsTotals {
  final int spent; // in paise
  final int received; // in paise
  final int net; // in paise (received - spent)
  final int txnCount;

  const AnalyticsTotals({
    required this.spent,
    required this.received,
    required this.net,
    required this.txnCount,
  });

  static const zero = AnalyticsTotals(spent: 0, received: 0, net: 0, txnCount: 0);
}

class DailyTotal {
  final DateTime date; // start of day (local timezone)
  final int spent; // in paise
  final int received; // in paise
  final int txnCount;

  const DailyTotal({
    required this.date,
    required this.spent,
    required this.received,
    this.txnCount = 0,
  });
}

class WeeklyTotal {
  final DateTime weekStart; // Monday of week (local timezone)
  final int spent; // in paise
  final int received; // in paise
  final int txnCount;

  const WeeklyTotal({
    required this.weekStart,
    required this.spent,
    required this.received,
    this.txnCount = 0,
  });
}

class MonthlyTotal {
  final DateTime monthStart; // 1st of month (local timezone)
  final int spent; // in paise
  final int received; // in paise
  final int txnCount;

  const MonthlyTotal({
    required this.monthStart,
    required this.spent,
    required this.received,
    this.txnCount = 0,
  });
}

class MerchantTotal {
  final String merchant;
  final int total; // in paise
  final int count;

  const MerchantTotal({
    required this.merchant,
    required this.total,
    required this.count,
  });
}

class CategoryTotal {
  final String category;
  final int total; // in paise
  final double percentage; // 0.0 to 100.0

  const CategoryTotal({
    required this.category,
    required this.total,
    required this.percentage,
  });
}

class PeriodComparison {
  final int currentSpent; // in paise
  final int previousSpent; // in paise
  final int delta; // currentSpent - previousSpent (in paise)
  final double percentageChange; // signed percentage
  final bool isIncrease;
  final bool isCovered;

  const PeriodComparison({
    required this.currentSpent,
    required this.previousSpent,
    required this.delta,
    required this.percentageChange,
    required this.isIncrease,
    this.isCovered = true,
  });

  static const zero = PeriodComparison(
    currentSpent: 0,
    previousSpent: 0,
    delta: 0,
    percentageChange: 0.0,
    isIncrease: false,
    isCovered: false,
  );
}

class WeekdaySpend {
  final int weekday; // 1 (Mon) to 7 (Sun)
  final int totalSpent; // in paise
  final int averageSpent; // in paise
  final int count;

  const WeekdaySpend({
    required this.weekday,
    required this.totalSpent,
    required this.averageSpent,
    required this.count,
  });
}

abstract class AnalyticsRepository {
  /// Returns spent, received, net, and txn count for [start, end) range.
  Future<AnalyticsTotals> totalsForRange(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  });

  /// Returns list of daily totals for each active day in [start, end).
  Future<List<DailyTotal>> dailyTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  });

  /// Returns weekly totals (weeks start Monday, device local timezone).
  Future<List<WeeklyTotal>> weeklyTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  });

  /// Returns monthly totals ([monthStartDay] of month, default 1, device local timezone).
  Future<List<MonthlyTotal>> monthlyTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
    int monthStartDay = 1,
  });

  /// Returns top spending merchants/payees limited to [limit].
  Future<List<MerchantTotal>> topMerchants(
    DateTime start,
    DateTime end, {
    int limit = 5,
    bool includeTransfers = false,
  });

  /// Returns spend totals and percentage grouped by category.
  Future<List<CategoryTotal>> categoryTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  });

  /// Returns largest transactions in [start, end).
  Future<List<Transaction>> largestTransactions(
    DateTime start,
    DateTime end, {
    int limit = 10,
    bool includeTransfers = false,
  });

  /// Compares current range with previous equivalent duration period
  /// (or [previousStart] to [start] if explicitly provided).
  Future<PeriodComparison> comparison(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
    DateTime? previousStart,
  });

  /// Returns average spend pattern across weekdays Monday-Sunday (1-7).
  Future<List<WeekdaySpend>> weekdaySpendPattern(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  });
}

/// Helper methods for analytics calculation in pure Dart.
class AnalyticsCalculator {
  AnalyticsCalculator._();

  static List<Transaction> filterTransactions(
    List<Transaction> transactions,
    DateTime start,
    DateTime end, {
    required bool includeTransfers,
  }) {
    if (start.isAfter(end) || start.isAtSameMomentAs(end)) {
      return <Transaction>[];
    }

    final startMs = start.millisecondsSinceEpoch;
    final endMs = end.millisecondsSinceEpoch;

    return transactions.where((tx) {
      // Exclude seed transactions ALWAYS
      if (tx.category == 'seed') return false;

      // Exclude transfers by default
      if (!includeTransfers && tx.isTransfer) return false;

      final ts = tx.timestamp.millisecondsSinceEpoch;
      // Inclusive start, exclusive end
      return ts >= startMs && ts < endMs;
    }).toList();
  }

  static AnalyticsTotals computeTotals(List<Transaction> filtered) {
    if (filtered.isEmpty) return AnalyticsTotals.zero;

    int spent = 0;
    int received = 0;

    for (final tx in filtered) {
      if (tx.isDebit) {
        spent += tx.amount;
      } else {
        received += tx.amount;
      }
    }

    return AnalyticsTotals(
      spent: spent,
      received: received,
      net: received - spent,
      txnCount: filtered.length,
    );
  }

  static List<DailyTotal> computeDailyTotals(List<Transaction> filtered) {
    if (filtered.isEmpty) return <DailyTotal>[];

    final map = <DateTime, _MutableDailyTotal>{};

    for (final tx in filtered) {
      final local = tx.timestamp.toLocal();
      final dayKey = DateTime(local.year, local.month, local.day);

      final entry = map.putIfAbsent(
        dayKey,
        () => _MutableDailyTotal(date: dayKey),
      );

      if (tx.isDebit) {
        entry.spent += tx.amount;
      } else {
        entry.received += tx.amount;
      }
      entry.txnCount++;
    }

    final list = map.values
        .map((e) => DailyTotal(
              date: e.date,
              spent: e.spent,
              received: e.received,
              txnCount: e.txnCount,
            ))
        .toList();

    list.sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  static List<WeeklyTotal> computeWeeklyTotals(List<Transaction> filtered) {
    if (filtered.isEmpty) return <WeeklyTotal>[];

    final map = <DateTime, _MutableWeeklyTotal>{};

    for (final tx in filtered) {
      final local = tx.timestamp.toLocal();
      final dayStart = DateTime(local.year, local.month, local.day);
      // Monday = 1, Sunday = 7
      final weekStart = dayStart.subtract(Duration(days: local.weekday - 1));

      final entry = map.putIfAbsent(
        weekStart,
        () => _MutableWeeklyTotal(weekStart: weekStart),
      );

      if (tx.isDebit) {
        entry.spent += tx.amount;
      } else {
        entry.received += tx.amount;
      }
      entry.txnCount++;
    }

    final list = map.values
        .map((e) => WeeklyTotal(
              weekStart: e.weekStart,
              spent: e.spent,
              received: e.received,
              txnCount: e.txnCount,
            ))
        .toList();

    list.sort((a, b) => a.weekStart.compareTo(b.weekStart));
    return list;
  }

  static List<MonthlyTotal> computeMonthlyTotals(
    List<Transaction> filtered, {
    int monthStartDay = 1,
  }) {
    if (filtered.isEmpty) return <MonthlyTotal>[];

    final map = <DateTime, _MutableMonthlyTotal>{};

    for (final tx in filtered) {
      final local = tx.timestamp.toLocal();
      final monthStart = monthStartDay == 1
          ? DateTime(local.year, local.month, 1)
          : PeriodUtils.periodStartFor(local, monthStartDay);

      final entry = map.putIfAbsent(
        monthStart,
        () => _MutableMonthlyTotal(monthStart: monthStart),
      );

      if (tx.isDebit) {
        entry.spent += tx.amount;
      } else {
        entry.received += tx.amount;
      }
      entry.txnCount++;
    }

    final list = map.values
        .map((e) => MonthlyTotal(
              monthStart: e.monthStart,
              spent: e.spent,
              received: e.received,
              txnCount: e.txnCount,
            ))
        .toList();

    list.sort((a, b) => a.monthStart.compareTo(b.monthStart));
    return list;
  }

  static List<MerchantTotal> computeTopMerchants(
    List<Transaction> filtered, {
    int limit = 5,
  }) {
    if (filtered.isEmpty) return <MerchantTotal>[];

    final map = <String, _MutableMerchant>{};

    for (final tx in filtered) {
      if (!tx.isDebit) continue; // Merchant spend is based on debit transactions

      final merchant = tx.merchant.trim().isEmpty ? 'Unknown' : tx.merchant.trim();
      final entry = map.putIfAbsent(
        merchant,
        () => _MutableMerchant(merchant: merchant),
      );

      entry.total += tx.amount;
      entry.count++;
    }

    final list = map.values
        .map((e) => MerchantTotal(
              merchant: e.merchant,
              total: e.total,
              count: e.count,
            ))
        .toList();

    list.sort((a, b) => b.total.compareTo(a.total));
    return list.take(limit).toList();
  }

  static List<CategoryTotal> computeCategoryTotals(List<Transaction> filtered) {
    if (filtered.isEmpty) return <CategoryTotal>[];

    final map = <String, int>{};
    int totalSpendPaise = 0;

    for (final tx in filtered) {
      if (!tx.isDebit) continue; // Categories aggregate spend (debits)

      final cat = tx.category ?? 'Other';
      map[cat] = (map[cat] ?? 0) + tx.amount;
      totalSpendPaise += tx.amount;
    }

    if (totalSpendPaise == 0) return <CategoryTotal>[];

    final list = map.entries.map((e) {
      final pct = (e.value / totalSpendPaise) * 100.0;
      return CategoryTotal(
        category: e.key,
        total: e.value,
        percentage: double.parse(pct.toStringAsFixed(1)),
      );
    }).toList();

    list.sort((a, b) => b.total.compareTo(a.total));
    return list;
  }

  static List<Transaction> computeLargest(
    List<Transaction> filtered, {
    int limit = 10,
  }) {
    if (filtered.isEmpty) return <Transaction>[];

    final debits = filtered.where((tx) => tx.isDebit).toList();
    debits.sort((a, b) => b.amount.compareTo(a.amount));
    return debits.take(limit).toList();
  }

  static PeriodComparison computeComparison(
    int currentSpent,
    int previousSpent, {
    bool isCovered = true,
  }) {
    final delta = currentSpent - previousSpent;
    double pct = 0.0;
    if (previousSpent > 0) {
      pct = (delta / previousSpent) * 100.0;
    } else if (currentSpent > 0) {
      pct = 100.0;
    }

    return PeriodComparison(
      currentSpent: currentSpent,
      previousSpent: previousSpent,
      delta: delta,
      percentageChange: double.parse(pct.toStringAsFixed(1)),
      isIncrease: delta > 0,
      isCovered: isCovered,
    );
  }

  static List<WeekdaySpend> computeWeekdayPattern(List<Transaction> filtered) {
    final weekdayTotals = List.filled(8, 0); // 1-7
    final weekdayCounts = List.filled(8, 0);

    for (final tx in filtered) {
      if (!tx.isDebit) continue;
      final wd = tx.timestamp.toLocal().weekday;
      weekdayTotals[wd] += tx.amount;
      weekdayCounts[wd]++;
    }

    final result = <WeekdaySpend>[];
    for (int wd = 1; wd <= 7; wd++) {
      final total = weekdayTotals[wd];
      final count = weekdayCounts[wd];
      final avg = count > 0 ? (total ~/ count) : 0;
      result.add(WeekdaySpend(
        weekday: wd,
        totalSpent: total,
        averageSpent: avg,
        count: count,
      ));
    }
    return result;
  }
}

class _MutableDailyTotal {
  final DateTime date;
  int spent = 0;
  int received = 0;
  int txnCount = 0;

  _MutableDailyTotal({required this.date});
}

class _MutableWeeklyTotal {
  final DateTime weekStart;
  int spent = 0;
  int received = 0;
  int txnCount = 0;

  _MutableWeeklyTotal({required this.weekStart});
}

class _MutableMonthlyTotal {
  final DateTime monthStart;
  int spent = 0;
  int received = 0;
  int txnCount = 0;

  _MutableMonthlyTotal({required this.monthStart});
}

class _MutableMerchant {
  final String merchant;
  int total = 0;
  int count = 0;

  _MutableMerchant({required this.merchant});
}

class SqliteAnalyticsRepository implements AnalyticsRepository {
  final AppDatabase _dbProvider;

  SqliteAnalyticsRepository({AppDatabase? dbProvider})
      : _dbProvider = dbProvider ?? AppDatabase.instance;

  Future<List<Transaction>> _fetchRangeTransactions(
    DateTime start,
    DateTime end, {
    required bool includeTransfers,
  }) async {
    if (start.isAfter(end) || start.isAtSameMomentAs(end)) {
      return <Transaction>[];
    }

    final db = await _dbProvider.database;
    final startMs = start.millisecondsSinceEpoch;
    final endMs = end.millisecondsSinceEpoch;

    final whereBuffer = StringBuffer('timestamp >= ? AND timestamp < ? AND (category IS NULL OR category != "seed")');
    final args = <dynamic>[startMs, endMs];

    if (!includeTransfers) {
      whereBuffer.write(' AND (kind IS NULL OR kind != "transfer")');
    }

    final maps = await db.query(
      AppDatabase.tableTransactions,
      where: whereBuffer.toString(),
      whereArgs: args,
      orderBy: 'timestamp DESC',
    );

    return maps.map(Transaction.fromMap).toList();
  }

  @override
  Future<AnalyticsTotals> totalsForRange(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _fetchRangeTransactions(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeTotals(list);
  }

  @override
  Future<List<DailyTotal>> dailyTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _fetchRangeTransactions(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeDailyTotals(list);
  }

  @override
  Future<List<WeeklyTotal>> weeklyTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _fetchRangeTransactions(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeWeeklyTotals(list);
  }

  @override
  Future<List<MonthlyTotal>> monthlyTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
    int monthStartDay = 1,
  }) async {
    final list = await _fetchRangeTransactions(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeMonthlyTotals(list, monthStartDay: monthStartDay);
  }

  @override
  Future<List<MerchantTotal>> topMerchants(
    DateTime start,
    DateTime end, {
    int limit = 5,
    bool includeTransfers = false,
  }) async {
    final list = await _fetchRangeTransactions(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeTopMerchants(list, limit: limit);
  }

  @override
  Future<List<CategoryTotal>> categoryTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _fetchRangeTransactions(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeCategoryTotals(list);
  }

  @override
  Future<List<Transaction>> largestTransactions(
    DateTime start,
    DateTime end, {
    int limit = 10,
    bool includeTransfers = false,
  }) async {
    final list = await _fetchRangeTransactions(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeLargest(list, limit: limit);
  }

  @override
  Future<PeriodComparison> comparison(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
    DateTime? previousStart,
  }) async {
    final duration = end.difference(start);
    if (duration <= Duration.zero) {
      return PeriodComparison.zero;
    }

    final prevStart = previousStart ?? start.subtract(duration);
    final prevEnd = start;

    final db = await _dbProvider.database;
    final earliestRow = await db.rawQuery(
      "SELECT MIN(timestamp) as min_ts FROM ${AppDatabase.tableTransactions} WHERE category IS NULL OR category != 'seed'",
    );
    final minTsMs = earliestRow.isNotEmpty ? earliestRow.first['min_ts'] as int? : null;
    final isCovered = minTsMs != null && minTsMs <= prevStart.millisecondsSinceEpoch;

    final currentTotals = await totalsForRange(start, end, includeTransfers: includeTransfers);
    final previousTotals = await totalsForRange(prevStart, prevEnd, includeTransfers: includeTransfers);

    return AnalyticsCalculator.computeComparison(
      currentTotals.spent,
      previousTotals.spent,
      isCovered: isCovered,
    );
  }

  @override
  Future<List<WeekdaySpend>> weekdaySpendPattern(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _fetchRangeTransactions(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeWeekdayPattern(list);
  }
}

class InMemoryAnalyticsRepository implements AnalyticsRepository {
  final TransactionRepository transactionRepository;

  InMemoryAnalyticsRepository({required this.transactionRepository});

  Future<List<Transaction>> _getFiltered(
    DateTime start,
    DateTime end, {
    required bool includeTransfers,
  }) async {
    final all = await transactionRepository.getAll();
    return AnalyticsCalculator.filterTransactions(
      all,
      start,
      end,
      includeTransfers: includeTransfers,
    );
  }

  @override
  Future<AnalyticsTotals> totalsForRange(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _getFiltered(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeTotals(list);
  }

  @override
  Future<List<DailyTotal>> dailyTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _getFiltered(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeDailyTotals(list);
  }

  @override
  Future<List<WeeklyTotal>> weeklyTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _getFiltered(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeWeeklyTotals(list);
  }

  @override
  Future<List<MonthlyTotal>> monthlyTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
    int monthStartDay = 1,
  }) async {
    final list = await _getFiltered(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeMonthlyTotals(list, monthStartDay: monthStartDay);
  }

  @override
  Future<List<MerchantTotal>> topMerchants(
    DateTime start,
    DateTime end, {
    int limit = 5,
    bool includeTransfers = false,
  }) async {
    final list = await _getFiltered(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeTopMerchants(list, limit: limit);
  }

  @override
  Future<List<CategoryTotal>> categoryTotals(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _getFiltered(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeCategoryTotals(list);
  }

  @override
  Future<List<Transaction>> largestTransactions(
    DateTime start,
    DateTime end, {
    int limit = 10,
    bool includeTransfers = false,
  }) async {
    final list = await _getFiltered(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeLargest(list, limit: limit);
  }

  @override
  Future<PeriodComparison> comparison(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
    DateTime? previousStart,
  }) async {
    final duration = end.difference(start);
    if (duration <= Duration.zero) {
      return PeriodComparison.zero;
    }

    final prevStart = previousStart ?? start.subtract(duration);
    final prevEnd = start;

    final allRows = await transactionRepository.getAll();
    final nonSeed = allRows.where((tx) => tx.category != 'seed').toList();
    final minTsMs = nonSeed.isEmpty
        ? null
        : nonSeed
            .map((t) => t.timestamp.millisecondsSinceEpoch)
            .reduce((a, b) => a < b ? a : b);
    final isCovered = minTsMs != null && minTsMs <= prevStart.millisecondsSinceEpoch;

    final currentTotals = await totalsForRange(start, end, includeTransfers: includeTransfers);
    final previousTotals = await totalsForRange(prevStart, prevEnd, includeTransfers: includeTransfers);

    return AnalyticsCalculator.computeComparison(
      currentTotals.spent,
      previousTotals.spent,
      isCovered: isCovered,
    );
  }

  @override
  Future<List<WeekdaySpend>> weekdaySpendPattern(
    DateTime start,
    DateTime end, {
    bool includeTransfers = false,
  }) async {
    final list = await _getFiltered(start, end, includeTransfers: includeTransfers);
    return AnalyticsCalculator.computeWeekdayPattern(list);
  }
}
