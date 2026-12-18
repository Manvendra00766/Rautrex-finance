import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/core/utils/date_format_utils.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

enum BalanceGapDirection {
  dropped,
  rose;

  static BalanceGapDirection fromString(String? raw) {
    if (raw != null && raw.toLowerCase() == 'rose') {
      return BalanceGapDirection.rose;
    }
    return BalanceGapDirection.dropped;
  }
}

class BalanceGapEvent {
  static const List<String> _months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  final int? id;
  final String accountSuffix;
  final int gapAmountPaise;
  final BalanceGapDirection direction;
  final DateTime windowStart;
  final DateTime windowEnd;
  final bool dismissed;
  final DateTime createdAt;

  const BalanceGapEvent({
    this.id,
    required this.accountSuffix,
    required this.gapAmountPaise,
    this.direction = BalanceGapDirection.dropped,
    required this.windowStart,
    required this.windowEnd,
    this.dismissed = false,
    required this.createdAt,
  });

  String get dedupeKey =>
      '$accountSuffix:${windowStart.millisecondsSinceEpoch}:${windowEnd.millisecondsSinceEpoch}';

  static String formatShortDateTime(DateTime dt) {
    final month = _months[dt.month - 1];
    return '${dt.day} $month ${DateFormatUtils.formatTime(dt)}';
  }

  String get homeCardTitle {
    final startStr = formatShortDateTime(windowStart);
    final endStr = formatShortDateTime(windowEnd);
    if (direction == BalanceGapDirection.rose) {
      return summaryMessage;
    }
    final raw = CurrencyUtils.formatPaiseToRupees(gapAmountPaise, includeSymbol: false);
    final clean = raw.endsWith('.00') ? raw.substring(0, raw.length - 3) : raw;
    return 'Rs $clean untracked spend between $startStr and $endStr (XX$accountSuffix)';
  }

  String get summaryMessage {
    final amountText = CurrencyUtils.formatPaiseToRupees(gapAmountPaise);
    final startStr = formatShortDateTime(windowStart);
    final endStr = formatShortDateTime(windowEnd);
    if (direction == BalanceGapDirection.rose) {
      return 'Balance rose: $amountText (a credit may be missing) on account XX$accountSuffix from $startStr to $endStr. Could also be a bank charge or auto-debit.';
    }
    return 'Balance dropped: $amountText (a payment may be missing) from account XX$accountSuffix from $startStr to $endStr. Could also be a bank charge or auto-debit.';
  }

  BalanceGapEvent copyWith({
    int? id,
    bool? dismissed,
  }) {
    return BalanceGapEvent(
      id: id ?? this.id,
      accountSuffix: accountSuffix,
      gapAmountPaise: gapAmountPaise,
      direction: direction,
      windowStart: windowStart,
      windowEnd: windowEnd,
      dismissed: dismissed ?? this.dismissed,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'account_suffix': accountSuffix,
      'gap_amount_paise': gapAmountPaise,
      'direction': direction.name,
      'window_start': windowStart.millisecondsSinceEpoch,
      'window_end': windowEnd.millisecondsSinceEpoch,
      'dismissed': dismissed ? 1 : 0,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  factory BalanceGapEvent.fromMap(Map<String, dynamic> map) {
    return BalanceGapEvent(
      id: map['id'] as int?,
      accountSuffix: map['account_suffix'] as String,
      gapAmountPaise: (map['gap_amount_paise'] as num).toInt(),
      direction: BalanceGapDirection.fromString(map['direction'] as String?),
      windowStart:
          DateTime.fromMillisecondsSinceEpoch((map['window_start'] as num).toInt()),
      windowEnd:
          DateTime.fromMillisecondsSinceEpoch((map['window_end'] as num).toInt()),
      dismissed: (map['dismissed'] as int? ?? 0) == 1,
      createdAt:
          DateTime.fromMillisecondsSinceEpoch((map['created_at'] as num).toInt()),
    );
  }
}

/// Pure Dart best-effort detector comparing consecutive SMS-derived available
/// balances for the same account suffix. Never creates transactions on its own.
class BalanceGapDetector {
  BalanceGapDetector._();

  /// Minimum unexplained delta before raising a prompt (Rs 1 = 100 paise).
  static const int minGapPaise = 100;

  /// Events older than 30 days are auto-expired.
  static const int expiryDays = 30;

  static List<BalanceGapEvent> detectGaps({
    required List<Transaction> transactions,
    DateTime? now,
    Set<int> sameRunBackfillIds = const <int>{},
    List<DateTime> skipWindowCrossingTimestamps = const <DateTime>[],
    int? knownAccountCount,
  }) {
    final currentNow = now ?? DateTime.now();
    final cutoff = currentNow.subtract(const Duration(days: expiryDays));

    final distinctTxSuffixes = <String>{};
    // Safeguards (a) & (b):
    // Only compare SMS rows with a same-account suffix and a balance strictly
    // parsed from an explicit "Avl Bal" / "Available balance" field.
    final smsAnchorsByAccount =
        <String, List<({Transaction tx, int balancePaise})>>{};
    for (final tx in transactions) {
      final anySuffix = _normalizedSuffix(tx);
      if (anySuffix != null) {
        distinctTxSuffixes.add(anySuffix);
      }
      if (tx.sourceType != TransactionSourceType.sms) continue;
      if (tx.isManual) continue;
      if (anySuffix == null) continue;

      // Strict privacy invariant: BalanceGapDetector reads balance_paise ONLY,
      // never raw_text.
      final balance = tx.balancePaise;
      if (balance == null) continue;

      smsAnchorsByAccount
          .putIfAbsent(
            anySuffix,
            () => <({Transaction tx, int balancePaise})>[],
          )
          .add((tx: tx, balancePaise: balance));
    }

    var effectiveAccountCount = distinctTxSuffixes.length;
    if (smsAnchorsByAccount.length > effectiveAccountCount) {
      effectiveAccountCount = smsAnchorsByAccount.length;
    }
    if (knownAccountCount != null && knownAccountCount > effectiveAccountCount) {
      effectiveAccountCount = knownAccountCount;
    }

    // Sort anchors per account first and record every balance-changing window so
    // multi-account attribution can tell whether unknown-suffix notifications are
    // unambiguous in a given window.
    final sortedAnchorsByAccount =
        <String, List<({Transaction tx, int balancePaise})>>{};
    final allBalanceWindows = <({
      String suffix,
      DateTime start,
      DateTime end,
      bool balanceChanged,
    })>[];

    for (final entry in smsAnchorsByAccount.entries) {
      final suffix = entry.key;
      final anchors = entry.value
        ..sort((a, b) {
          final cmp = a.tx.timestamp.compareTo(b.tx.timestamp);
          if (cmp != 0) return cmp;
          return (a.tx.id ?? 0).compareTo(b.tx.id ?? 0);
        });
      sortedAnchorsByAccount[suffix] = anchors;
      for (int i = 1; i < anchors.length; i++) {
        final prev = anchors[i - 1];
        final curr = anchors[i];
        if (!curr.tx.timestamp.isAfter(prev.tx.timestamp)) continue;
        allBalanceWindows.add((
          suffix: suffix,
          start: prev.tx.timestamp,
          end: curr.tx.timestamp,
          balanceChanged: curr.balancePaise != prev.balancePaise,
        ));
      }
    }

    final events = <BalanceGapEvent>[];

    for (final entry in sortedAnchorsByAccount.entries) {
      final suffix = entry.key;
      // Safeguards (c) & (d): order strictly by SMS received/txn timestamp, not DB insertion id.
      final anchors = entry.value;

      for (int i = 1; i < anchors.length; i++) {
        final prev = anchors[i - 1];
        final curr = anchors[i];

        if (curr.tx.timestamp.isBefore(cutoff)) continue;
        // Skip ambiguous ordering when timestamps are equal.
        if (!curr.tx.timestamp.isAfter(prev.tx.timestamp)) continue;

        // Skip if either SMS came from backfill insertion in the same run,
        // or both came from historical backfill.
        if (prev.tx.id != null && sameRunBackfillIds.contains(prev.tx.id)) {
          continue;
        }
        if (curr.tx.id != null && sameRunBackfillIds.contains(curr.tx.id)) {
          continue;
        }
        if (prev.tx.captureSource == TransactionCaptureSource.backfill &&
            curr.tx.captureSource == TransactionCaptureSource.backfill) {
          continue;
        }

        // Skip if the window crosses a backfill or DB migration timestamp.
        final crossesBoundary = skipWindowCrossingTimestamps.any(
          (boundary) =>
              boundary.isAfter(prev.tx.timestamp) &&
              boundary.isBefore(curr.tx.timestamp),
        );
        if (crossesBoundary) continue;

        final attributedRows = <Transaction>[];
        final unknownRows = <Transaction>[];
        for (final row in transactions) {
          if (identical(row, prev.tx) || identical(row, curr.tx)) continue;
          if (row.id != null &&
              (row.id == prev.tx.id || row.id == curr.tx.id)) {
            continue;
          }
          if (!row.timestamp.isAfter(prev.tx.timestamp) ||
              row.timestamp.isAfter(curr.tx.timestamp)) {
            continue;
          }
          final rowSuffix = _normalizedSuffix(row);
          if (rowSuffix == null) {
            unknownRows.add(row);
          } else if (rowSuffix == suffix) {
            attributedRows.add(row);
          }
        }

        // Notification-only rows have no account suffix:
        // - Single account: count unknown-account rows against that account.
        // - Multiple accounts: count unknown-account rows ONLY when this window
        //   has a single balance-changing account; otherwise skip to avoid false alarms.
        if (unknownRows.isNotEmpty && effectiveAccountCount > 1) {
          final hasOtherBalanceChangingAccount = allBalanceWindows.any(
            (w) =>
                w.suffix != suffix &&
                w.balanceChanged &&
                w.start.isBefore(curr.tx.timestamp) &&
                w.end.isAfter(prev.tx.timestamp),
          );
          if (hasOtherBalanceChangingAccount) {
            continue;
          }
        }

        // Later SMS's own transaction impact:
        // expectedBalance = previousBalance - debit + credit
        final currDebit = curr.tx.isDebit ? curr.tx.amount : 0;
        final currCredit = curr.tx.isCredit ? curr.tx.amount : 0;
        final expectedBeforeRows = prev.balancePaise - currDebit + currCredit;

        var expectedAfterRows = expectedBeforeRows;
        final explainedSummary = <String>[];

        // Count all captured rows inside (prev, curr] for this account (and
        // unambiguous unattributed notification/manual rows), including
        // self-transfers, ATM, seed, manual, SMS, and notification sources.
        for (final row in [...attributedRows, ...unknownRows]) {
          if (row.isDebit) {
            expectedAfterRows -= row.amount;
          } else {
            expectedAfterRows += row.amount;
          }
          if (kDebugMode) {
            explainedSummary.add(
              '(id=${row.id}, amt=${row.amount}, dir=${row.direction.value}, src=${row.sourceType.value})',
            );
          }
        }

        // gap = actualBalance - expectedBalance
        // Negative => balance DROPPED; Positive => balance ROSE.
        final gapPaise = curr.balancePaise - expectedAfterRows;

        if (kDebugMode) {
          debugPrint(
            '[BalanceGap] acct=XX$suffix '
            'prev(id=${prev.tx.id}, bal=${prev.balancePaise}, amt=${prev.tx.amount}, dir=${prev.tx.direction.value}) -> '
            'curr(id=${curr.tx.id}, bal=${curr.balancePaise}, amt=${curr.tx.amount}, dir=${curr.tx.direction.value}) | '
            'expected=$expectedBeforeRows explained=${explainedSummary.join(",")} '
            'expectedWithRows=$expectedAfterRows actual=${curr.balancePaise} gap=$gapPaise',
          );
        }

        if (gapPaise.abs() >= minGapPaise) {
          events.add(
            BalanceGapEvent(
              accountSuffix: suffix,
              gapAmountPaise: gapPaise.abs(),
              direction: gapPaise < 0
                  ? BalanceGapDirection.dropped
                  : BalanceGapDirection.rose,
              windowStart: prev.tx.timestamp,
              windowEnd: curr.tx.timestamp,
              createdAt: currentNow,
            ),
          );
        }
      }
    }

    events.sort((a, b) => b.windowEnd.compareTo(a.windowEnd));
    return events;
  }

  static String? _normalizedSuffix(Transaction tx) {
    final direct = tx.accountSuffix;
    if (direct != null && direct.isNotEmpty) return direct;
    return null;
  }
}

abstract class BalanceGapStore {
  Future<List<BalanceGapEvent>> syncAndListActiveGaps(
    List<Transaction> transactions, {
    DateTime? now,
    Set<int> sameRunBackfillIds = const <int>{},
    List<DateTime> skipWindowCrossingTimestamps = const <DateTime>[],
    int? knownAccountCount,
  });

  Future<void> dismissGap(BalanceGapEvent gap);
  Future<void> clearAll();
}

class SqliteBalanceGapStore implements BalanceGapStore {
  final AppDatabase _dbProvider;

  SqliteBalanceGapStore({AppDatabase? dbProvider})
      : _dbProvider = dbProvider ?? AppDatabase.instance;

  @override
  Future<List<BalanceGapEvent>> syncAndListActiveGaps(
    List<Transaction> transactions, {
    DateTime? now,
    Set<int> sameRunBackfillIds = const <int>{},
    List<DateTime> skipWindowCrossingTimestamps = const <DateTime>[],
    int? knownAccountCount,
  }) async {
    final currentNow = now ?? DateTime.now();
    final cutoffMs = currentNow
        .subtract(const Duration(days: BalanceGapDetector.expiryDays))
        .millisecondsSinceEpoch;
    final detected = BalanceGapDetector.detectGaps(
      transactions: transactions,
      now: currentNow,
      sameRunBackfillIds: sameRunBackfillIds,
      skipWindowCrossingTimestamps: skipWindowCrossingTimestamps,
      knownAccountCount: knownAccountCount,
    );
    final detectedMap = <String, BalanceGapEvent>{
      for (final g in detected) g.dedupeKey: g,
    };

    try {
      final db = await _dbProvider.database;

      await db.delete(
        AppDatabase.tableBalanceGaps,
        where: 'window_end < ?',
        whereArgs: [cutoffMs],
      );

      final existingRows = await db.query(AppDatabase.tableBalanceGaps);
      for (final row in existingRows) {
        final existing = BalanceGapEvent.fromMap(row);
        if (existing.dismissed) continue;
        final updated = detectedMap[existing.dedupeKey];
        if (updated == null) {
          await db.delete(
            AppDatabase.tableBalanceGaps,
            where: 'id = ?',
            whereArgs: [existing.id],
          );
        } else if (updated.gapAmountPaise != existing.gapAmountPaise ||
            updated.direction != existing.direction) {
          await db.update(
            AppDatabase.tableBalanceGaps,
            {
              'gap_amount_paise': updated.gapAmountPaise,
              'direction': updated.direction.name,
            },
            where: 'id = ?',
            whereArgs: [existing.id],
          );
        }
      }

      for (final gap in detected) {
        await db.insert(
          AppDatabase.tableBalanceGaps,
          gap.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }

      final activeRows = await db.query(
        AppDatabase.tableBalanceGaps,
        where: 'dismissed = 0 AND window_end >= ?',
        whereArgs: [cutoffMs],
        orderBy: 'window_end DESC, id DESC',
      );
      return activeRows.map(BalanceGapEvent.fromMap).toList();
    } catch (_) {
      return detected;
    }
  }

  @override
  Future<void> dismissGap(BalanceGapEvent gap) async {
    try {
      final db = await _dbProvider.database;
      await db.update(
        AppDatabase.tableBalanceGaps,
        {'dismissed': 1},
        where:
            'account_suffix = ? AND window_start = ? AND window_end = ?',
        whereArgs: [
          gap.accountSuffix,
          gap.windowStart.millisecondsSinceEpoch,
          gap.windowEnd.millisecondsSinceEpoch,
        ],
      );
    } catch (_) {
      // Non-fatal SQLite error
    }
  }

  @override
  Future<void> clearAll() async {
    try {
      final db = await _dbProvider.database;
      await db.delete(AppDatabase.tableBalanceGaps);
    } catch (_) {
      // Safe if DB not initialized
    }
  }
}

class InMemoryBalanceGapStore implements BalanceGapStore {
  final Map<String, BalanceGapEvent> _events = <String, BalanceGapEvent>{};

  @override
  Future<List<BalanceGapEvent>> syncAndListActiveGaps(
    List<Transaction> transactions, {
    DateTime? now,
    Set<int> sameRunBackfillIds = const <int>{},
    List<DateTime> skipWindowCrossingTimestamps = const <DateTime>[],
    int? knownAccountCount,
  }) async {
    final currentNow = now ?? DateTime.now();
    final cutoff =
        currentNow.subtract(const Duration(days: BalanceGapDetector.expiryDays));
    final detected = BalanceGapDetector.detectGaps(
      transactions: transactions,
      now: currentNow,
      sameRunBackfillIds: sameRunBackfillIds,
      skipWindowCrossingTimestamps: skipWindowCrossingTimestamps,
      knownAccountCount: knownAccountCount,
    );
    final detectedKeys = detected.map((g) => g.dedupeKey).toSet();

    _events.removeWhere(
      (k, v) =>
          v.windowEnd.isBefore(cutoff) ||
          (!v.dismissed && !detectedKeys.contains(k)),
    );

    for (final gap in detected) {
      final existing = _events[gap.dedupeKey];
      if (existing == null) {
        _events[gap.dedupeKey] = gap;
      } else if (!existing.dismissed &&
          (existing.gapAmountPaise != gap.gapAmountPaise ||
              existing.direction != gap.direction)) {
        _events[gap.dedupeKey] = gap;
      }
    }

    final active = _events.values
        .where((g) => !g.dismissed && !g.windowEnd.isBefore(cutoff))
        .toList()
      ..sort((a, b) => b.windowEnd.compareTo(a.windowEnd));
    return active;
  }

  @override
  Future<void> dismissGap(BalanceGapEvent gap) async {
    final existing = _events[gap.dedupeKey];
    if (existing != null) {
      _events[gap.dedupeKey] = existing.copyWith(dismissed: true);
    } else {
      _events[gap.dedupeKey] = gap.copyWith(dismissed: true);
    }
  }

  @override
  Future<void> clearAll() async {
    _events.clear();
  }
}
