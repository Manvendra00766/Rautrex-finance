import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:rautrex_test/core/utils/period_utils.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_notification_channel.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/budget/domain/budget_models.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';

class _RecordingBudgetChannel extends BudgetNotificationChannel {
  final List<MethodCall> calls = <MethodCall>[];
  ({String periodKey, bool warned, bool exceeded})? mirroredFlags;

  _RecordingBudgetChannel({this.mirroredFlags}) : super(enabled: true);

  @override
  Future<void> syncBudgetState({
    required BudgetStatus status,
    required BudgetAlertState alertState,
    required int monthStartDay,
  }) async {
    calls.add(MethodCall('syncBudgetState', <String, dynamic>{
      'budgetPaise': status.budget ?? -1,
      'spentPaise': status.spent,
      'periodKey': status.periodKey,
      'warnedFired': alertState.warned,
      'exceededFired': alertState.exceeded,
      'notificationsEnabled': status.notificationsEnabled,
      'monthStartDay': monthStartDay,
    }));
  }

  @override
  Future<void> fireBudgetAlert({
    required BudgetAlertTrigger trigger,
    required int spentPaise,
    required int budgetPaise,
    required int alertPercent,
  }) async {
    calls.add(MethodCall('fireBudgetAlert', <String, dynamic>{
      'type': trigger.name,
      'spentPaise': spentPaise,
      'budgetPaise': budgetPaise,
      'alertPercent': alertPercent,
    }));
  }

  @override
  Future<void> cancelAllBudgetNotifications() async {
    calls.add(const MethodCall('cancelAllBudgetNotifications'));
  }

  @override
  Future<({String periodKey, bool warned, bool exceeded})?>
      readMirroredAlertFlags() async {
    return mirroredFlags;
  }
}

class _FakeV5Database implements Database {
  final List<String> executedSql = <String>[];
  final Set<String> createdTables = <String>{
    'transactions',
    'app_metadata',
    'user_profile',
    'user_accounts',
    'merchant_alias',
  };
  final List<Map<String, dynamic>> existingTransactions = <Map<String, dynamic>>[
    {
      'id': 1,
      'amount': 320000,
      'direction': 'debit',
      'merchant': 'BigBasket',
      'timestamp': 1765000000000,
      'raw_text': 'HDFC: Rs 3200 debited',
      'source_type': 'sms',
      'source': 'sms',
      'dedupe_hash': 'upi:999888777666:debit',
      'kind': 'spend',
      'is_manual': 0,
    },
  ];

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    executedSql.add(sql);
    final upper = sql.toUpperCase();
    if (upper.contains('DROP TABLE')) {
      throw StateError('Migration must preserve existing tables and data');
    }
    if (upper.contains('BUDGET_SETTINGS')) {
      createdTables.add(AppDatabase.tableBudgetSettings);
    }
    if (upper.contains('BUDGET_ALERT_STATE')) {
      createdTables.add(AppDatabase.tableBudgetAlertState);
    }
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    return <Map<String, Object?>>[];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('PeriodUtils.budgetPeriodWindowFor', () {
    test('handles start day 1 and custom day 25 across month/year boundaries', () {
      final w1 = PeriodUtils.budgetPeriodWindowFor(DateTime(2026, 12, 15), 1);
      expect(w1.start, DateTime(2026, 12, 1));
      expect(w1.end, DateTime(2027, 1, 1));
      expect(w1.periodKey, '2026-12');

      final jan10 = PeriodUtils.budgetPeriodWindowFor(DateTime(2027, 1, 10), 25);
      expect(jan10.start, DateTime(2026, 12, 25));
      expect(jan10.end, DateTime(2027, 1, 25));
      expect(jan10.periodKey, '2026-12');

      final jan25 = PeriodUtils.budgetPeriodWindowFor(DateTime(2027, 1, 25), 25);
      expect(jan25.start, DateTime(2027, 1, 25));
      expect(jan25.end, DateTime(2027, 2, 25));
      expect(jan25.periodKey, '2027-01');
    });

    test('clamps month start days 29-31 to February and 30-day months', () {
      // Non-leap Feb 2026 with start day 31
      final feb15 = PeriodUtils.budgetPeriodWindowFor(DateTime(2026, 2, 15), 31);
      expect(feb15.start, DateTime(2026, 1, 31));
      expect(feb15.end, DateTime(2026, 2, 28));
      expect(feb15.periodKey, '2026-01');

      final feb28 = PeriodUtils.budgetPeriodWindowFor(DateTime(2026, 2, 28), 31);
      expect(feb28.start, DateTime(2026, 2, 28));
      expect(feb28.end, DateTime(2026, 3, 31));
      expect(feb28.periodKey, '2026-02');

      // Leap Feb 2024 with start day 29
      final leapFeb29 = PeriodUtils.budgetPeriodWindowFor(DateTime(2024, 2, 29), 29);
      expect(leapFeb29.start, DateTime(2024, 2, 29));
      expect(leapFeb29.end, DateTime(2024, 3, 29));

      // April (30 days) with start day 31
      final apr30 = PeriodUtils.budgetPeriodWindowFor(DateTime(2026, 4, 30), 31);
      expect(apr30.start, DateTime(2026, 4, 30));
      expect(apr30.end, DateTime(2026, 5, 31));
      expect(apr30.periodKey, '2026-04');
    });
  });

  group('BudgetCalculator spend exclusion & thresholds', () {
    test('excludes credits, transfers, own-account moves, seed rows, and non-spending rows', () {
      final now = DateTime(2026, 12, 12, 10, 0);
      final accounts = [
        const UserAccount(
          id: 1,
          bankName: 'HDFC Bank',
          suffix: '4321',
          nickname: 'Savings',
          type: UserAccountType.savings,
        ),
      ];
      final txns = [
        // 1. Valid debit spend: ₹3,200 -> counts
        Transaction(
          amount: 320000,
          direction: TransactionDirection.debit,
          merchant: 'Swiggy',
          timestamp: DateTime(2026, 12, 5, 13, 0),
          rawText: 'Rs 3200 debited to Swiggy',
          sourceType: TransactionSourceType.sms,
          upiRef: '111111111111',
        ),
        // 2. Credit / refund -> does NOT reduce spent
        Transaction(
          amount: 100000,
          direction: TransactionDirection.credit,
          merchant: 'Swiggy Refund',
          timestamp: DateTime(2026, 12, 6, 10, 0),
          rawText: 'Refunded Rs 1000 to A/c',
          sourceType: TransactionSourceType.sms,
          upiRef: '222222222222',
        ),
        // 3. Explicit transfer -> excluded
        Transaction(
          amount: 500000,
          direction: TransactionDirection.debit,
          merchant: 'CRED',
          timestamp: DateTime(2026, 12, 7, 10, 0),
          rawText: 'Paid credit card bill via CRED',
          sourceType: TransactionSourceType.sms,
          kind: TransactionKind.transfer,
          upiRef: '333333333333',
        ),
        // 4. Own-account transfer matching profile display name -> excluded
        Transaction(
          amount: 200000,
          direction: TransactionDirection.debit,
          merchant: 'Rahul Sharma',
          timestamp: DateTime(2026, 12, 8, 10, 0),
          rawText: 'Sent Rs 2000 to Rahul Sharma',
          sourceType: TransactionSourceType.sms,
          upiRef: '444444444444',
        ),
        // 5. Seed row -> excluded
        Transaction(
          amount: 90000,
          direction: TransactionDirection.debit,
          merchant: 'Seed Food',
          timestamp: DateTime(2026, 12, 9, 10, 0),
          rawText: 'seed',
          sourceType: TransactionSourceType.sms,
          category: 'seed',
          upiRef: '555555555555',
        ),
        // 6. Flagged not-spending (kind != spend) -> excluded
        Transaction(
          amount: 150000,
          direction: TransactionDirection.debit,
          merchant: 'Adjusted Entry',
          timestamp: DateTime(2026, 12, 10, 10, 0),
          rawText: 'non spend',
          sourceType: TransactionSourceType.sms,
          kind: TransactionKind.income,
          isManual: true,
          upiRef: '666666666666',
        ),
        // 7. Out of period (previous month) -> excluded
        Transaction(
          amount: 700000,
          direction: TransactionDirection.debit,
          merchant: 'Rent',
          timestamp: DateTime(2026, 11, 25, 10, 0),
          rawText: 'Paid Rent',
          sourceType: TransactionSourceType.sms,
          upiRef: '777777777777',
        ),
      ];

      final status = BudgetCalculator.computeStatus(
        settings: const BudgetSettings(
          monthlyBudgetPaise: 1000000,
          alertAtPercent: 80,
          notificationsEnabled: true,
        ),
        transactions: txns,
        monthStartDay: 1,
        now: now,
        userDisplayName: 'Rahul Sharma',
        userAccounts: accounts,
      );

      expect(status.spent, 320000);
      expect(status.remaining, 680000);
      expect(status.percent, 32.0);
      expect(status.state, BudgetHealthState.ok);
      expect(status.periodKey, '2026-12');
      expect(status.daysLeft, 20);
    });

    test('computes state thresholds ok / warning / exceeded with custom alertAtPercent', () {
      final now = DateTime(2026, 12, 10);
      List<Transaction> spend(int paise) => [
            Transaction(
              amount: paise,
              direction: TransactionDirection.debit,
              merchant: 'Store',
              timestamp: now,
              rawText: 'Paid',
              sourceType: TransactionSourceType.sms,
              upiRef: '888888888888',
            ),
          ];

      // 69.9% under 70% threshold -> ok
      expect(
        BudgetCalculator.computeStatus(
          settings: const BudgetSettings(monthlyBudgetPaise: 1000000, alertAtPercent: 70),
          transactions: spend(699900),
          monthStartDay: 1,
          now: now,
        ).state,
        BudgetHealthState.ok,
      );

      // Exactly 70% -> warning
      expect(
        BudgetCalculator.computeStatus(
          settings: const BudgetSettings(monthlyBudgetPaise: 1000000, alertAtPercent: 70),
          transactions: spend(700000),
          monthStartDay: 1,
          now: now,
        ).state,
        BudgetHealthState.warning,
      );

      // 100% -> exceeded
      final exceeded = BudgetCalculator.computeStatus(
        settings: const BudgetSettings(monthlyBudgetPaise: 1000000, alertAtPercent: 90),
        transactions: spend(1045000),
        monthStartDay: 1,
        now: now,
      );
      expect(exceeded.state, BudgetHealthState.exceeded);
      expect(exceeded.remaining, 0);
      expect(exceeded.overBudgetPaise, 45000);
    });
  });

  group('BudgetRepository alert lifecycle, edits, and dedupe', () {
    test('recomputes on edits/dedupe, fires once per period, allows re-fire when budget increases, and resets on rollover', () async {
      DateTime fakeNow = DateTime(2026, 12, 10, 12, 0);
      final txRepo = InMemoryTransactionRepository();
      final profileRepo = InMemoryProfileRepository(
        initialProfile: const UserProfile(monthStartDay: 1),
      );
      final channel = _RecordingBudgetChannel();
      final budgetRepo = InMemoryBudgetRepository(
        transactionRepository: txRepo,
        profileRepository: profileRepo,
        notificationChannel: channel,
        nowProvider: () => fakeNow,
      );
      addTearDown(budgetRepo.dispose);

      await budgetRepo.saveBudget(
        monthlyBudgetPaise: 1000000, // ₹10,000
        notificationsEnabled: true,
        alertAtPercent: 80,
      );

      // Insert ₹8,200 debit -> crosses 80% -> fires WARNING once
      await txRepo.insert(Transaction(
        amount: 820000,
        direction: TransactionDirection.debit,
        merchant: 'Grocery',
        timestamp: fakeNow,
        rawText: 'Rs 8200 debited',
        sourceType: TransactionSourceType.sms,
        upiRef: '100000000001',
      ));
      await budgetRepo.refreshAndNotify();

      final alertsAfterWarn =
          channel.calls.where((c) => c.method == 'fireBudgetAlert').toList();
      expect(alertsAfterWarn.length, 1);
      expect((alertsAfterWarn.first.arguments as Map)['type'], 'warning');

      // Duplicate UPI ref is ignored and not double-counted
      await txRepo.insert(Transaction(
        amount: 820000,
        direction: TransactionDirection.debit,
        merchant: 'Grocery',
        timestamp: fakeNow,
        rawText: 'Rs 8200 debited duplicate',
        sourceType: TransactionSourceType.notification,
        upiRef: '100000000001',
      ));
      final statusAfterDup = await budgetRepo.refreshAndNotify();
      expect(statusAfterDup.spent, 820000);

      // Another ₹2,250 debit -> ₹10,450 -> crosses 100% -> fires EXCEEDED once
      await txRepo.insert(Transaction(
        amount: 225000,
        direction: TransactionDirection.debit,
        merchant: 'Electronics',
        timestamp: fakeNow,
        rawText: 'Rs 2250 debited',
        sourceType: TransactionSourceType.sms,
        upiRef: '100000000002',
      ));
      await budgetRepo.refreshAndNotify();

      final alertsAfterExceed =
          channel.calls.where((c) => c.method == 'fireBudgetAlert').toList();
      expect(alertsAfterExceed.length, 2);
      expect((alertsAfterExceed.last.arguments as Map)['type'], 'exceeded');

      // Increase budget to ₹15,000 (above ₹10,450 -> 69.7% < 80%) -> resets fired flags so alerts can re-fire
      await budgetRepo.saveBudget(
        monthlyBudgetPaise: 1500000,
        notificationsEnabled: true,
        alertAtPercent: 80,
      );
      final alertStateAfterIncrease = await budgetRepo.getAlertState('2026-12');
      expect(alertStateAfterIncrease.warned, isFalse);
      expect(alertStateAfterIncrease.exceeded, isFalse);

      // Spend another ₹2,000 -> ₹12,450 (83% of ₹15,000) -> WARNING fires again!
      await txRepo.insert(Transaction(
        amount: 200000,
        direction: TransactionDirection.debit,
        merchant: 'Dinner',
        timestamp: fakeNow,
        rawText: 'Rs 2000 debited',
        sourceType: TransactionSourceType.sms,
        upiRef: '100000000003',
      ));
      await budgetRepo.refreshAndNotify();
      expect(
        channel.calls.where((c) => c.method == 'fireBudgetAlert').length,
        3,
      );

      // Rollover to Jan 2 -> spent resets to 0 and new period key allows fresh alerts
      fakeNow = DateTime(2027, 1, 2, 10, 0);
      final janStatus = await budgetRepo.refreshAndNotify();
      expect(janStatus.periodKey, '2027-01');
      expect(janStatus.spent, 0);
      expect(janStatus.state, BudgetHealthState.ok);

      // Remove budget cancels all notifications
      await budgetRepo.removeBudget();
      final removedStatus = await budgetRepo.getBudgetStatus();
      expect(removedStatus.state, BudgetHealthState.none);
      expect(
        channel.calls.any((c) => c.method == 'cancelAllBudgetNotifications'),
        isTrue,
      );
    });

    test('syncs closed-app mirrored alert flags from SharedPreferences without double-firing', () async {
      final fakeNow = DateTime(2026, 12, 15, 14, 0);
      final txRepo = InMemoryTransactionRepository();
      final profileRepo = InMemoryProfileRepository(
        initialProfile: const UserProfile(monthStartDay: 1),
      );
      final channel = _RecordingBudgetChannel(
        mirroredFlags: (
          periodKey: '2026-12',
          warned: true,
          exceeded: false,
        ),
      );
      final budgetRepo = InMemoryBudgetRepository(
        initialSettings: const BudgetSettings(
          monthlyBudgetPaise: 1000000,
          notificationsEnabled: true,
          alertAtPercent: 80,
        ),
        transactionRepository: txRepo,
        profileRepository: profileRepo,
        notificationChannel: channel,
        nowProvider: () => fakeNow,
      );
      addTearDown(budgetRepo.dispose);

      // Insert 82% debit captured while closed (native already fired warning alert)
      await txRepo.insert(Transaction(
        amount: 820000,
        direction: TransactionDirection.debit,
        merchant: 'Grocery',
        timestamp: fakeNow,
        rawText: 'Rs 8200 debited',
        sourceType: TransactionSourceType.sms,
        upiRef: '200000000001',
      ));

      final status = await budgetRepo.refreshAndNotify();
      expect(status.state, BudgetHealthState.warning);

      // Mirrored warned flag was synced into budget_alert_state, so Dart does NOT fire again
      final syncedAlertState = await budgetRepo.getAlertState('2026-12');
      expect(syncedAlertState.warned, isTrue);
      expect(syncedAlertState.exceeded, isFalse);
      expect(
        channel.calls.where((c) => c.method == 'fireBudgetAlert'),
        isEmpty,
      );

      // Pushing spend over 100% still fires EXCEEDED once
      channel.mirroredFlags = (
        periodKey: '2026-12',
        warned: true,
        exceeded: false,
      );
      await txRepo.insert(Transaction(
        amount: 225000,
        direction: TransactionDirection.debit,
        merchant: 'Electronics',
        timestamp: fakeNow,
        rawText: 'Rs 2250 debited',
        sourceType: TransactionSourceType.sms,
        upiRef: '200000000002',
      ));
      await budgetRepo.refreshAndNotify();
      final fired =
          channel.calls.where((c) => c.method == 'fireBudgetAlert').toList();
      expect(fired.length, 1);
      expect((fired.first.arguments as Map)['type'], 'exceeded');
    });
  });

  group('DB v5 -> v6 migration tests', () {
    test('adds budget_settings and budget_alert_state while retaining all v5 rows', () async {
      expect(AppDatabase.databaseVersion, greaterThanOrEqualTo(6));
      final fakeDb = _FakeV5Database();

      await AppDatabase.instance.upgradeForTesting(fakeDb, 5, 6);

      expect(fakeDb.createdTables.contains(AppDatabase.tableBudgetSettings), isTrue);
      expect(fakeDb.createdTables.contains(AppDatabase.tableBudgetAlertState), isTrue);
      expect(fakeDb.existingTransactions.length, 1);
      expect(fakeDb.existingTransactions.first['amount'], 320000);
    });
  });
}
