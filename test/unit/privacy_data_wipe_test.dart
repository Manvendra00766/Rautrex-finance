import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' as sql show ConflictAlgorithm, Database, Transaction;
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_notification_channel.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/permissions/data/balance_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/capture_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/privacy_data_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';

class _FakeWipeDatabase implements sql.Database, sql.Transaction {
  final Map<String, List<Map<String, Object?>>> tables = {
    for (final t in AppDatabase.allTables) t: <Map<String, Object?>>[],
  };
  final List<String> deletedTables = <String>[];
  bool usedTransaction = false;

  void seedSampleRows() {
    tables[AppDatabase.tableTransactions]!.add({'id': 1, 'amount': 5000});
    tables[AppDatabase.tableUserProfile]!.add({'id': 1, 'display_name': 'Ravi'});
    tables[AppDatabase.tableUserAccounts]!.add({'id': 1, 'last4': '1234'});
    tables[AppDatabase.tableMerchantAliases]!.add({'vpa': 'tea@okicici', 'display_name': 'Chai'});
    tables[AppDatabase.tableBudgetSettings]!.add({'id': 1, 'monthly_budget_paise': 100000});
    tables[AppDatabase.tableBudgetAlertState]!.add({'period_key': '2026-12', 'warned': 1});
    tables[AppDatabase.tableBalanceGaps]!.add({'id': 1, 'account_suffix': 'XX1234'});
    tables[AppDatabase.tableMetadata]!.addAll([
      {'key': ConsentService.keyConsentVersion, 'value': kPrivacyPolicyVersion},
      {'key': ConsentService.keyConsentAt, 'value': DateTime(2026, 12, 16).toIso8601String()},
      {'key': ConsentService.keyAgeConfirmed, 'value': 'true'},
      {'key': 'onboarding_completed', 'value': 'true'},
      {'key': 'onboarding_last_step', 'value': '5'},
    ]);
  }

  @override
  Future<T> transaction<T>(
    Future<T> Function(sql.Transaction txn) action, {
    bool? exclusive,
  }) async {
    usedTransaction = true;
    return await action(this);
  }

  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) async {
    if (where == null) {
      deletedTables.add(table);
      final count = tables[table]?.length ?? 0;
      tables[table]?.clear();
      return count;
    }
    if (table == AppDatabase.tableMetadata && where.contains('key IN')) {
      final keys = (whereArgs ?? const []).map((e) => e.toString()).toSet();
      final list = tables[table]!;
      final before = list.length;
      list.removeWhere((row) => keys.contains(row['key']));
      return before - list.length;
    }
    if (table == AppDatabase.tableMetadata && where == 'key = ?') {
      final key = whereArgs?.first?.toString();
      final list = tables[table]!;
      final before = list.length;
      list.removeWhere((row) => row['key'] == key);
      return before - list.length;
    }
    return 0;
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    final rows = tables[table] ?? const [];
    if (table == AppDatabase.tableMetadata && where != null && whereArgs != null) {
      final keys = whereArgs.map((e) => e.toString()).toSet();
      return rows.where((r) => keys.contains(r['key'])).toList();
    }
    return List<Map<String, Object?>>.from(rows);
  }

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    sql.ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final list = tables[table]!;
    if (table == AppDatabase.tableMetadata) {
      list.removeWhere((r) => r['key'] == values['key']);
    }
    list.add(Map<String, Object?>.from(values));
    return list.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAppDatabase implements AppDatabase {
  final _FakeWipeDatabase fakeDb;
  _FakeAppDatabase(this.fakeDb);

  @override
  Future<sql.Database> get database async => fakeDb;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 7D Consent & Full Wipe', () {
    const nativeQueueChannel = MethodChannel('rautrex/native_queue');
    const budgetChannel = MethodChannel('com.rautrex.app/budget_channel');
    const smsChannel = MethodChannel('com.rautrex.app/sms_channel');
    const securityChannel = MethodChannel('com.rautrex.app/security_channel');

    late List<MethodCall> nativeCalls;
    late List<MethodCall> budgetCalls;
    late List<MethodCall> securityCalls;
    late Map<String, dynamic> nativeConsentPrefs;

    setUp(() {
      nativeCalls = <MethodCall>[];
      budgetCalls = <MethodCall>[];
      securityCalls = <MethodCall>[];
      nativeConsentPrefs = <String, dynamic>{
        'granted': true,
        'version': kPrivacyPolicyVersion,
        'consentAt': DateTime(2026, 12, 16).toIso8601String(),
        'ageConfirmed': true,
      };

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      messenger.setMockMethodCallHandler(nativeQueueChannel, (call) async {
        nativeCalls.add(call);
        if (call.method == 'setConsentState') {
          nativeConsentPrefs = Map<String, dynamic>.from(call.arguments as Map);
          return true;
        }
        if (call.method == 'clearNativeQueue' || call.method == 'clearNativePrefs') {
          if (call.method == 'clearNativePrefs') {
            nativeConsentPrefs.clear();
          }
          return true;
        }
        return null;
      });

      messenger.setMockMethodCallHandler(budgetChannel, (call) async {
        budgetCalls.add(call);
        return true;
      });

      messenger.setMockMethodCallHandler(securityChannel, (call) async {
        securityCalls.add(call);
        return null;
      });

      messenger.setMockMethodCallHandler(smsChannel, (call) async {
        if (call.method == 'getInboxSms') {
          return [
            {
              'sender': 'JM-PNBSMS-S',
              'body':
                  'A/c X1682 debited INR 89.00 Dt 06-12-26 12:12:10 to Tea thru UPI:634023586564.Bal INR 13423.50 -PNB',
              'timestamp': DateTime.now().millisecondsSinceEpoch,
            },
          ];
        }
        return null;
      });
    });

    tearDown(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(nativeQueueChannel, null);
      messenger.setMockMethodCallHandler(budgetChannel, null);
      messenger.setMockMethodCallHandler(securityChannel, null);
      messenger.setMockMethodCallHandler(smsChannel, null);
    });

    test('deleteAllUserData wipes every table in rautrex.db, native queue, prefs, secure storage, notifications, and resets onboarding/consent', () async {
      final fakeDb = _FakeWipeDatabase()..seedSampleRows();
      final dbProvider = _FakeAppDatabase(fakeDb);
      final txRepo = InMemoryTransactionRepository();
      await txRepo.insert(
        Transaction(
          amount: 5000,
          direction: TransactionDirection.debit,
          merchant: 'Tea Stall',
          timestamp: DateTime(2026, 12, 16, 10, 0),
          rawText: 'masked',
          sourceType: TransactionSourceType.sms,
        ),
      );
      final profileRepo = InMemoryProfileRepository();
      await profileRepo.saveProfile(const UserProfile(displayName: 'Ravi', appLockEnabled: true));
      await profileRepo.addAccount(const UserAccount(bankName: 'PNB', suffix: '1682'));
      final budgetRepo = InMemoryBudgetRepository(
        transactionRepository: txRepo,
        profileRepository: profileRepo,
        notificationChannel: const BudgetNotificationChannel(enabled: false),
      );
      await budgetRepo.saveBudget(
        monthlyBudgetPaise: 500000,
        notificationsEnabled: true,
        alertAtPercent: 80,
      );
      final appLock = InMemoryAppLockService();
      await appLock.setPin('1234');
      await appLock.setBiometricEnabled(true);
      final onboarding = InMemoryOnboardingService(completed: true, lastStep: 5);
      final consent = SqliteConsentService(dbProvider: dbProvider);
      final gapStore = InMemoryBalanceGapStore();
      final gapSms1 = Transaction(
        id: 101,
        amount: 50000,
        direction: TransactionDirection.debit,
        merchant: 'Shop 1',
        accountHint: 'XX1682',
        timestamp: DateTime(2026, 12, 16, 8, 0),
        rawText: 'masked',
        sourceType: TransactionSourceType.sms,
        captureSource: TransactionCaptureSource.receiver,
        balancePaise: 200000,
      );
      final gapSms2 = Transaction(
        id: 102,
        amount: 20000,
        direction: TransactionDirection.debit,
        merchant: 'Shop 2',
        accountHint: 'XX1682',
        timestamp: DateTime(2026, 12, 16, 10, 0),
        rawText: 'masked',
        sourceType: TransactionSourceType.sms,
        captureSource: TransactionCaptureSource.receiver,
        balancePaise: 168000,
      );
      final detectedGaps = await gapStore.syncAndListActiveGaps(
        [gapSms1, gapSms2],
        now: DateTime(2026, 12, 16, 11),
      );
      expect(detectedGaps, hasLength(1));
      await gapStore.dismissGap(detectedGaps.first);
      expect(
        await gapStore.syncAndListActiveGaps(
          [gapSms1, gapSms2],
          now: DateTime(2026, 12, 16, 11),
        ),
        isEmpty,
      );
      final promptStore = InMemoryPromptStateStore(listenerDismissedAt: DateTime(2026, 12, 15));

      bool onWipedCalled = false;
      final service = PrivacyDataService(
        transactionRepository: txRepo,
        profileRepository: profileRepo,
        budgetRepository: budgetRepo,
        appLockService: appLock,
        onboardingService: onboarding,
        consentService: consent,
        balanceGapStore: gapStore,
        promptStateStore: promptStore,
        databaseProvider: dbProvider,
        onDataWiped: () => onWipedCalled = true,
      );

      await service.deleteAllUserData();

      expect(fakeDb.usedTransaction, isTrue);
      expect(fakeDb.deletedTables.toSet(), equals(AppDatabase.allTables.toSet()));
      for (final table in AppDatabase.allTables) {
        expect(fakeDb.tables[table], isEmpty, reason: '$table must be empty');
      }
      expect(await txRepo.count(), 0);
      expect((await profileRepo.getProfile()).appLockEnabled, isFalse);
      expect(await profileRepo.listAccounts(), isEmpty);
      expect(await appLock.hasPinConfigured(), isFalse);
      expect(await appLock.isBiometricEnabled(), isFalse);
      expect(await onboarding.isCompleted(), isFalse);
      expect(await onboarding.getLastStep(), 0);
      expect(await consent.hasValidConsent(), isFalse);
      expect(promptStore.listenerDismissedAt, isNull);
      expect(
        await gapStore.syncAndListActiveGaps(
          await txRepo.getAll(),
          now: DateTime(2026, 12, 16, 11),
        ),
        isEmpty,
      );
      // Dismissed gap state was also cleared from the in-memory store.
      expect(
        await gapStore.syncAndListActiveGaps(
          [gapSms1, gapSms2],
          now: DateTime(2026, 12, 16, 11),
        ),
        hasLength(1),
      );
      expect(budgetCalls.any((c) => c.method == 'cancelAllBudgetNotifications'), isTrue);
      expect(nativeCalls.any((c) => c.method == 'clearNativeQueue'), isTrue);
      expect(nativeCalls.any((c) => c.method == 'clearNativePrefs'), isTrue);
      expect(nativeConsentPrefs, isEmpty);
      expect(onWipedCalled, isTrue);

      // Idempotent second call succeeds without throwing
      await service.deleteAllUserData();
    });

    test('withdrawConsent clears consent in both stores, blocks backfill, preserves data, and allows subsequent wipe', () async {
      final fakeDb = _FakeWipeDatabase()..seedSampleRows();
      final dbProvider = _FakeAppDatabase(fakeDb);
      final txRepo = InMemoryTransactionRepository();
      await txRepo.insert(
        Transaction(
          amount: 12000,
          direction: TransactionDirection.debit,
          merchant: 'Existing Row',
          timestamp: DateTime(2026, 12, 15, 12, 0),
          rawText: 'masked',
          sourceType: TransactionSourceType.sms,
        ),
      );
      final profileRepo = InMemoryProfileRepository();
      final budgetRepo = InMemoryBudgetRepository(
        transactionRepository: txRepo,
        profileRepository: profileRepo,
        notificationChannel: const BudgetNotificationChannel(enabled: false),
      );
      final consent = SqliteConsentService(dbProvider: dbProvider);
      final onboarding = InMemoryOnboardingService(completed: true, lastStep: 5);

      final service = PrivacyDataService(
        transactionRepository: txRepo,
        profileRepository: profileRepo,
        budgetRepository: budgetRepo,
        appLockService: InMemoryAppLockService(),
        onboardingService: onboarding,
        consentService: consent,
        databaseProvider: dbProvider,
      );

      expect(await consent.hasValidConsent(), isTrue);

      await service.withdrawConsent();

      // Consent revoked in SQLite & pushed false to native
      expect(await consent.hasValidConsent(), isFalse);
      expect(nativeConsentPrefs['granted'], isFalse);
      expect(budgetCalls.any((c) => c.method == 'cancelAllBudgetNotifications'), isTrue);

      // Existing data is preserved until user deletes it
      expect(await txRepo.count(), 1);
      expect(fakeDb.tables[AppDatabase.tableTransactions], isNotEmpty);

      // Backfill refuses to scan inbox when consent is withdrawn
      final smsService = SmsService();
      final backfill = await smsService.runBackfill(
        repository: txRepo,
        consentService: consent,
      );
      expect(backfill.totalScanned, 0);
      expect(backfill.insertedCount, 0);

      // Wipe after withdraw deletes everything cleanly
      await service.deleteAllUserData();
      expect(await txRepo.count(), 0);
      expect(fakeDb.tables[AppDatabase.tableTransactions], isEmpty);
      expect(await onboarding.isCompleted(), isFalse);
    });
  });
}
