import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/features/permissions/data/balance_gap_detector.dart';

class _FakeV6Database implements Database {
  final List<String> executedSql = <String>[];
  final Set<String> createdTables = <String>{
    AppDatabase.tableTransactions,
    AppDatabase.tableMetadata,
    AppDatabase.tableUserProfile,
    AppDatabase.tableUserAccounts,
    AppDatabase.tableMerchantAliases,
    AppDatabase.tableBudgetSettings,
    AppDatabase.tableBudgetAlertState,
  };
  final Set<String> transactionColumns = <String>{
    'id',
    'amount',
    'direction',
    'merchant',
    'account_hint',
    'timestamp',
    'raw_text',
    'source_type',
    'source',
    'category',
    'upi_ref',
    'dedupe_hash',
    'kind',
    'is_manual',
  };
  final List<Map<String, dynamic>> existingTransactions = <Map<String, dynamic>>[
    {
      'id': 1,
      'amount': 80000,
      'direction': 'debit',
      'merchant': 'Coffee Bar',
      'timestamp': 1765000000000,
      'raw_text': 'HDFC: Rs 800 debited from XX1234',
      'source_type': 'sms',
      'source': 'receiver',
      'dedupe_hash': 'upi:111222333444:debit',
      'kind': 'spend',
      'is_manual': 0,
    },
  ];
  final Map<String, dynamic> existingBudget = <String, dynamic>{
    'id': 1,
    'monthly_budget_paise': 1000000,
    'notifications_enabled': 1,
    'alert_at_percent': 80,
  };

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    executedSql.add(sql);
    final upper = sql.toUpperCase();
    if (upper.contains('DROP TABLE')) {
      throw StateError('Migration must preserve existing tables and data');
    }
    if (upper.contains('CREATE TABLE') && upper.contains('BALANCE_GAPS')) {
      createdTables.add(AppDatabase.tableBalanceGaps);
    }
    if (upper.contains('ALTER TABLE TRANSACTIONS ADD COLUMN BALANCE_PAISE')) {
      transactionColumns.add('balance_paise');
    }
    if (upper.contains('ALTER TABLE TRANSACTIONS ADD COLUMN SOURCE_APP')) {
      transactionColumns.add('source_app');
    }
    if (upper.contains('ALTER TABLE TRANSACTIONS ADD COLUMN NOTIFICATION_KEY')) {
      transactionColumns.add('notification_key');
    }
    if (upper.contains('ALTER TABLE TRANSACTIONS ADD COLUMN CROSS_SOURCE_MATCHED')) {
      transactionColumns.add('cross_source_matched');
    }
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    if (sql.toUpperCase().startsWith('PRAGMA TABLE_INFO')) {
      return transactionColumns
          .map((c) => <String, Object?>{'name': c})
          .toList();
    }
    return <Map<String, Object?>>[];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Transaction makeSms({
    required int id,
    required int amountPaise,
    TransactionDirection direction = TransactionDirection.debit,
    required String suffix,
    int? balancePaise,
    required DateTime timestamp,
    String? upiRef,
  }) {
    final balStr = balancePaise != null
        ? ' Avl Bal INR ${(balancePaise / 100.0).toStringAsFixed(2)}'
        : '';
    return Transaction(
      id: id,
      amount: amountPaise,
      direction: direction,
      merchant: 'Merchant $id',
      accountHint: 'XX$suffix',
      timestamp: timestamp,
      rawText: 'A/c XX$suffix ${direction.value} Rs.${(amountPaise / 100.0).toStringAsFixed(2)}.$balStr',
      sourceType: TransactionSourceType.sms,
      upiRef: upiRef,
      balancePaise: balancePaise,
    );
  }

  group('BalanceGapDetector', () {
    final now = DateTime(2026, 12, 15, 18, 0);

    test('consecutive SMS with consistent balance creates no gap event', () {
      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          makeSms(
            id: 1,
            amountPaise: 60000,
            suffix: '1234',
            balancePaise: 500000, // Rs 5000
            timestamp: DateTime(2026, 12, 15, 10, 0),
          ),
          makeSms(
            id: 2,
            amountPaise: 70000,
            suffix: '1234',
            balancePaise: 430000, // 5000 - 700 = 4300 exact
            timestamp: DateTime(2026, 12, 15, 14, 0),
          ),
        ],
        now: now,
      );

      expect(gaps, isEmpty);
    });

    test('missing Rs 120 payment creates one balance gap event', () {
      final t1 = DateTime(2026, 12, 15, 10, 0);
      final t2 = DateTime(2026, 12, 15, 14, 0);
      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          makeSms(
            id: 1,
            amountPaise: 60000,
            suffix: '1234',
            balancePaise: 500000, // Rs 5000
            timestamp: t1,
          ),
          makeSms(
            id: 2,
            amountPaise: 70000,
            suffix: '1234',
            balancePaise: 418000, // 5000 - 700 - 120 = 4180
            timestamp: t2,
          ),
        ],
        now: now,
      );

      expect(gaps.length, 1);
      final g = gaps.single;
      expect(g.accountSuffix, '1234');
      expect(g.gapAmountPaise, 12000);
      expect(g.direction, BalanceGapDirection.dropped);
      expect(g.windowStart, t1);
      expect(g.windowEnd, t2);
      expect(g.summaryMessage.toLowerCase(), contains('dropped'));
      expect(g.summaryMessage, contains('a payment may be missing'));
      expect(g.summaryMessage, contains('15 Dec 10:00 AM to 15 Dec 2:00 PM'));
      expect(
        g.summaryMessage.toLowerCase(),
        contains('could also be a bank charge or auto-debit'),
      );
    });

    test('missed credit creates one event worded as rose with date+time range', () {
      final t1 = DateTime(2026, 12, 15, 19, 19);
      final t2 = DateTime(2026, 12, 16, 11, 42);
      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          makeSms(
            id: 1,
            amountPaise: 50000,
            suffix: '8910',
            balancePaise: 1000000, // Rs 10,000
            timestamp: t1,
          ),
          makeSms(
            id: 2,
            amountPaise: 10000,
            suffix: '8910',
            balancePaise: 1490000, // 10,000 - 100 + 5,000 = 14,900
            timestamp: t2,
          ),
        ],
        now: DateTime(2026, 12, 16, 12, 0),
      );

      expect(gaps.length, 1);
      final g = gaps.single;
      expect(g.direction, BalanceGapDirection.rose);
      expect(g.gapAmountPaise, 500000);
      expect(g.summaryMessage.toLowerCase(), contains('rose'));
      expect(g.summaryMessage, contains('a credit may be missing'));
      expect(g.summaryMessage, contains('15 Dec 7:19 PM to 16 Dec 11:42 AM'));
      expect(
        g.summaryMessage.toLowerCase(),
        contains('could also be a bank charge or auto-debit'),
      );
    });

    test('reproduction: Rs 20,000 IMPS credit captured between SMS A and SMS B produces no false gap', () {
      final t1 = DateTime(2026, 12, 15, 19, 19);
      final tCredit = DateTime(2026, 12, 15, 22, 10);
      final t2 = DateTime(2026, 12, 16, 11, 42);

      // Variant 1: SMS A (B1), Rs 20,000 IMPS credit row (captured), SMS B debit Rs 100 (B1 + 20,000 - 100)
      final gapsWithIntermediateDebit = BalanceGapDetector.detectGaps(
        transactions: [
          makeSms(
            id: 1,
            amountPaise: 50000,
            suffix: '8910',
            balancePaise: 523000, // Rs 5,230 (B1)
            timestamp: t1,
          ),
          Transaction(
            id: 2,
            amount: 2000000, // Rs 20,000 IMPS credit
            direction: TransactionDirection.credit,
            merchant: 'IMPS Credit',
            accountHint: 'XX8910',
            timestamp: tCredit,
            rawText: 'INR 20,000.00 credited to A/c XX8910 via IMPS',
            sourceType: TransactionSourceType.sms,
            kind: TransactionKind.transfer,
          ),
          makeSms(
            id: 3,
            amountPaise: 10000,
            suffix: '8910',
            balancePaise: 2513000, // 5,230 + 20,000 - 100 = 25,130
            timestamp: t2,
          ),
        ],
        now: DateTime(2026, 12, 16, 12, 0),
      );
      expect(gapsWithIntermediateDebit, isEmpty);

      // Variant 2: SMS A (B1) -> SMS B IS the Rs 20,000 IMPS credit with Avl Bal = B1 + 20,000
      final gapsWhenSmsBIsCredit = BalanceGapDetector.detectGaps(
        transactions: [
          makeSms(
            id: 10,
            amountPaise: 52300,
            suffix: '8910',
            balancePaise: 523000,
            timestamp: t1,
          ),
          makeSms(
            id: 11,
            amountPaise: 2000000,
            direction: TransactionDirection.credit,
            suffix: '8910',
            balancePaise: 2523000,
            timestamp: t2,
          ),
        ],
        now: DateTime(2026, 12, 16, 12, 0),
      );
      expect(gapsWhenSmsBIsCredit, isEmpty);
    });

    test('counts self-transfer, ATM, seed, manual, SMS, and notification rows in right direction', () {
      final t1 = DateTime(2026, 12, 15, 10, 0);
      final t2 = DateTime(2026, 12, 15, 16, 0);
      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          makeSms(
            id: 1,
            amountPaise: 10000,
            suffix: '1234',
            balancePaise: 1000000, // Rs 10,000
            timestamp: t1,
          ),
          // Self-transfer debit Rs 500
          Transaction(
            id: 2,
            amount: 50000,
            direction: TransactionDirection.debit,
            merchant: 'Self Transfer',
            accountHint: 'XX1234',
            timestamp: DateTime(2026, 12, 15, 11, 0),
            rawText: 'Rs 500 debited self transfer',
            sourceType: TransactionSourceType.sms,
            kind: TransactionKind.transfer,
          ),
          // ATM withdrawal Rs 1,000
          Transaction(
            id: 3,
            amount: 100000,
            direction: TransactionDirection.debit,
            merchant: 'ATM withdrawal',
            accountHint: 'XX1234',
            timestamp: DateTime(2026, 12, 15, 12, 0),
            rawText: 'ATM cash withdrawal Rs 1000',
            sourceType: TransactionSourceType.sms,
            category: 'Cash',
          ),
          // Seed-tagged row Rs 200
          Transaction(
            id: 4,
            amount: 20000,
            direction: TransactionDirection.debit,
            merchant: 'Swiggy',
            accountHint: 'XX1234',
            timestamp: DateTime(2026, 12, 15, 13, 0),
            rawText: 'Rs 200 debited',
            sourceType: TransactionSourceType.sms,
            category: 'seed',
          ),
          // Manual credit Rs 300
          Transaction(
            id: 5,
            amount: 30000,
            direction: TransactionDirection.credit,
            merchant: 'Refund',
            accountHint: 'XX1234',
            timestamp: DateTime(2026, 12, 15, 14, 0),
            rawText: 'Manual credit',
            sourceType: TransactionSourceType.sms,
            isManual: true,
          ),
          makeSms(
            id: 6,
            amountPaise: 10000, // Rs 100 debit
            suffix: '1234',
            balancePaise: 850000, // 10000 - 500 - 1000 - 200 + 300 - 100 = 8500
            timestamp: t2,
          ),
        ],
        now: DateTime(2026, 12, 15, 17, 0),
      );

      expect(gaps, isEmpty);
    });

    test('out-of-order insertion yields no event', () {
      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          // Later SMS inserted first (id = 1)
          makeSms(
            id: 1,
            amountPaise: 70000,
            suffix: '1234',
            balancePaise: 430000,
            timestamp: DateTime(2026, 12, 15, 14, 0),
          ),
          // Earlier SMS inserted second (id = 2)
          makeSms(
            id: 2,
            amountPaise: 60000,
            suffix: '1234',
            balancePaise: 500000,
            timestamp: DateTime(2026, 12, 15, 10, 0),
          ),
        ],
        now: now,
      );

      expect(gaps, isEmpty);
    });

    test('balance parsed from wrong number (Min Bal / Limit / Ref) yields no event', () {
      final nonAvlBalTx = SmsParser.parse(
        sender: 'VM-HDFCBK',
        body:
            'A/c XX1234 debited Rs.700.00. Min Bal Rs. 10000.00. Card Limit Rs. 50000.00',
        timestamp: DateTime(2026, 12, 15, 14, 0),
      )!;
      expect(nonAvlBalTx.balancePaise, isNull);

      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          makeSms(
            id: 1,
            amountPaise: 60000,
            suffix: '1234',
            balancePaise: 500000,
            timestamp: DateTime(2026, 12, 15, 10, 0),
          ),
          nonAvlBalTx,
        ],
        now: now,
      );

      expect(gaps, isEmpty);
    });

    test('BalanceGapDetector reads balancePaise only and ignores rawText', () {
      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          Transaction(
            id: 1,
            amount: 60000,
            direction: TransactionDirection.debit,
            merchant: 'Cafe',
            accountHint: 'XX1234',
            timestamp: DateTime(2026, 12, 15, 10, 0),
            rawText: '', // masked/empty rawText
            sourceType: TransactionSourceType.sms,
            balancePaise: 500000,
          ),
          Transaction(
            id: 2,
            amount: 70000,
            direction: TransactionDirection.debit,
            merchant: 'Mart',
            accountHint: 'XX1234',
            timestamp: DateTime(2026, 12, 15, 14, 0),
            // Even if rawText contains some balance-like phrase, detector reads balancePaise only
            rawText: 'A/c XX1234 debited Rs.700.00 Avl Bal INR 99999.00',
            sourceType: TransactionSourceType.sms,
            balancePaise: 418000, // 5000 - 700 - 120 gap
          ),
        ],
        now: now,
      );

      expect(gaps.length, 1);
      expect(gaps.single.gapAmountPaise, 12000);
      expect(gaps.single.direction, BalanceGapDirection.dropped);
    });

    test('skips backfill same-run pairs and windows crossing backfill or migration', () {
      final t1 = DateTime(2026, 12, 15, 10, 0);
      final tMid = DateTime(2026, 12, 15, 12, 0);
      final t2 = DateTime(2026, 12, 15, 14, 0);

      final txs = [
        makeSms(
          id: 1,
          amountPaise: 60000,
          suffix: '1234',
          balancePaise: 500000,
          timestamp: t1,
        ),
        makeSms(
          id: 2,
          amountPaise: 70000,
          suffix: '1234',
          balancePaise: 418000,
          timestamp: t2,
        ),
      ];

      // Same-run backfill ID skips gap
      expect(
        BalanceGapDetector.detectGaps(
          transactions: txs,
          now: now,
          sameRunBackfillIds: const <int>{2},
        ),
        isEmpty,
      );

      // Crossing a backfill or migration timestamp skips gap
      expect(
        BalanceGapDetector.detectGaps(
          transactions: txs,
          now: now,
          skipWindowCrossingTimestamps: <DateTime>[tMid],
        ),
        isEmpty,
      );
    });

    test('gap covered by existing notification row within Rs 1 creates no event', () {
      final t1 = DateTime(2026, 12, 15, 10, 0);
      final tMid = DateTime(2026, 12, 15, 12, 15);
      final t2 = DateTime(2026, 12, 15, 14, 0);

      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          makeSms(
            id: 1,
            amountPaise: 60000,
            suffix: '1234',
            balancePaise: 500000,
            timestamp: t1,
          ),
          Transaction(
            id: 2,
            amount: 12000, // Rs 120 notification covers the gap
            direction: TransactionDirection.debit,
            merchant: 'Snack Corner',
            timestamp: tMid,
            rawText: 'Paid ₹120 to Snack Corner',
            sourceType: TransactionSourceType.notification,
            sourceApp: 'com.google.android.apps.nbu.paisa.user',
            notificationKey: 'gpay|snack120',
          ),
          makeSms(
            id: 3,
            amountPaise: 70000,
            suffix: '1234',
            balancePaise: 418000,
            timestamp: t2,
          ),
        ],
        now: now,
      );

      expect(gaps, isEmpty);
    });

    test('SMS without balance or different account suffix creates no gap', () {
      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          makeSms(
            id: 1,
            amountPaise: 60000,
            suffix: '1234',
            balancePaise: 500000,
            timestamp: DateTime(2026, 12, 15, 10, 0),
          ),
          makeSms(
            id: 2,
            amountPaise: 70000,
            suffix: '1234',
            balancePaise: null, // no Avl Bal
            timestamp: DateTime(2026, 12, 15, 12, 0),
          ),
          makeSms(
            id: 3,
            amountPaise: 80000,
            suffix: '9999', // different account
            balancePaise: 100000,
            timestamp: DateTime(2026, 12, 15, 14, 0),
          ),
        ],
        now: now,
      );

      expect(gaps, isEmpty);
    });

    test('gaps auto-expire after 30 days based on windowEnd and dismissed flag persists in store', () async {
      final store = InMemoryBalanceGapStore();
      final tOld1 = now.subtract(const Duration(days: 35));
      final tOld2 = now.subtract(const Duration(days: 31));
      final t1 = now.subtract(const Duration(hours: 4));
      final t2 = now.subtract(const Duration(hours: 1));

      final active1 = await store.syncAndListActiveGaps([
        // Old gap (windowEnd = 31d ago > 30d): must never be created or shown.
        makeSms(id: 10, amountPaise: 60000, suffix: '1234', balancePaise: 500000, timestamp: tOld1),
        makeSms(id: 11, amountPaise: 60000, suffix: '1234', balancePaise: 400000, timestamp: tOld2),
        // Transition from id=11 (400000) - 60000 debit = 340000 (consistent, no rose gap).
        makeSms(id: 1, amountPaise: 60000, suffix: '1234', balancePaise: 340000, timestamp: t1),
        // Missing Rs 120 debit: 340000 - 70000 - 12000 = 258000.
        makeSms(id: 2, amountPaise: 70000, suffix: '1234', balancePaise: 258000, timestamp: t2),
      ], now: now);

      expect(active1.length, 1);
      expect(active1.single.gapAmountPaise, 12000);
      expect(active1.single.direction, BalanceGapDirection.dropped);

      await store.dismissGap(active1.single);

      final activeAfterDismiss = await store.syncAndListActiveGaps([
        makeSms(id: 10, amountPaise: 60000, suffix: '1234', balancePaise: 500000, timestamp: tOld1),
        makeSms(id: 11, amountPaise: 60000, suffix: '1234', balancePaise: 400000, timestamp: tOld2),
        makeSms(id: 1, amountPaise: 60000, suffix: '1234', balancePaise: 340000, timestamp: t1),
        makeSms(id: 2, amountPaise: 70000, suffix: '1234', balancePaise: 258000, timestamp: t2),
      ], now: now);

      expect(activeAfterDismiss, isEmpty);
    });

    test('expiry uses windowEnd rather than createdAt or insertion time', () async {
      final store = InMemoryBalanceGapStore();
      final tStart = now.subtract(const Duration(days: 29));
      final tEnd = now.subtract(const Duration(days: 28));
      final txs = [
        makeSms(id: 1, amountPaise: 60000, suffix: '1234', balancePaise: 500000, timestamp: tStart),
        makeSms(id: 2, amountPaise: 70000, suffix: '1234', balancePaise: 418000, timestamp: tEnd),
      ];

      // Inserted at `now`: createdAt is 0 days old, windowEnd is 28 days old -> active.
      final activeAtInsert = await store.syncAndListActiveGaps(txs, now: now);
      expect(activeAtInsert.length, 1);
      expect(activeAtInsert.single.createdAt, now);

      // Only 3 days later: createdAt is 3 days old, but windowEnd is 31 days old -> expired.
      final activeAfter3Days = await store.syncAndListActiveGaps(
        txs,
        now: now.add(const Duration(days: 3)),
      );
      expect(activeAfter3Days, isEmpty);
    });
  });

  group('DB v6 -> v7 migration tests', () {
    test('adds balance_gaps table and new transaction columns while retaining existing rows and budget', () async {
      expect(AppDatabase.databaseVersion, greaterThanOrEqualTo(7));
      final fakeDb = _FakeV6Database();

      await AppDatabase.instance.upgradeForTesting(fakeDb, 6, 7);

      expect(fakeDb.createdTables.contains(AppDatabase.tableBalanceGaps), isTrue);
      expect(fakeDb.transactionColumns.contains('balance_paise'), isTrue);
      expect(fakeDb.transactionColumns.contains('source_app'), isTrue);
      expect(fakeDb.transactionColumns.contains('notification_key'), isTrue);
      expect(fakeDb.transactionColumns.contains('cross_source_matched'), isTrue);
      expect(fakeDb.existingTransactions.length, 1);
      expect(fakeDb.existingTransactions.first['amount'], 80000);
      expect(fakeDb.existingBudget['monthly_budget_paise'], 1000000);
    });
  });
}
