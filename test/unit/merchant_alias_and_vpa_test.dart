import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/services/native_queue_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

class _FakeV4Database implements Database {
  final Set<String> tables = <String>{
    'transactions',
    'app_metadata',
    'user_profile',
    'user_accounts',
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
  final List<String> executedSql = <String>[];

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    if (sql.contains('PRAGMA table_info(transactions)')) {
      return transactionColumns
          .map((c) => <String, Object?>{'name': c})
          .toList();
    }
    return <Map<String, Object?>>[];
  }

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    executedSql.add(sql);
    final upper = sql.toUpperCase();
    if (upper.contains('DROP TABLE')) {
      throw StateError('Migration must never drop existing tables');
    }
    if (upper.contains('CREATE TABLE IF NOT EXISTS MERCHANT_ALIAS') ||
        upper.contains('CREATE TABLE MERCHANT_ALIAS')) {
      tables.add('merchant_alias');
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VPA display formatting & merchant_alias migration', () {
    test('formats VPAs matching ^[\\w.\\-]+@\\w+\$ as UPI · <vpa>', () {
      expect(
        MerchantNormaliser.formatDisplay('anamika.store-1@okicici'),
        'UPI · anamika.store-1@okicici',
      );
      expect(
        MerchantNormaliser.formatDisplay('friend@upi'),
        'UPI · friend@upi',
      );
      expect(
        MerchantNormaliser.formatDisplay('Anamika General'),
        'Anamika General',
      );
    });

    test('DB v4 -> v5 migration creates merchant_alias table without dropping tables', () async {
      expect(AppDatabase.databaseVersion, greaterThanOrEqualTo(5));
      final fakeDb = _FakeV4Database();

      await AppDatabase.instance.upgradeForTesting(fakeDb, 4, 5);

      expect(fakeDb.tables.contains('merchant_alias'), isTrue);
      expect(
        fakeDb.executedSql.any(
          (sql) => sql.contains('vpa TEXT PRIMARY KEY') && sql.contains('display_name TEXT NOT NULL'),
        ),
        isTrue,
      );
    });

    test('saveMerchantAlias applies to existing rows and NativeQueueService applies to future rows', () async {
      const queueChannel = MethodChannel('test/alias_native_queue');
      final repo = InMemoryTransactionRepository();

      final id1 = await repo.insert(
        Transaction(
          amount: 100,
          direction: TransactionDirection.debit,
          merchant: 'anamika@okicici',
          timestamp: DateTime(2026, 12, 6, 10, 0),
          rawText: 'Sent Rs.1.00 From HDFC Bank A/c *1234 To anamika@okicici On 06/12/26 Ref 634011223344',
          sourceType: TransactionSourceType.sms,
          category: 'Other',
          upiRef: '634011223344',
        ),
      );
      final id2 = await repo.insert(
        Transaction(
          amount: 2500,
          direction: TransactionDirection.debit,
          merchant: 'anamika@okicici',
          timestamp: DateTime(2026, 12, 6, 11, 0),
          rawText: 'Sent Rs.25.00 From HDFC Bank A/c *1234 To anamika@okicici On 06/12/26 Ref 634011223345',
          sourceType: TransactionSourceType.sms,
          category: 'Other',
          upiRef: '634011223345',
        ),
      );
      expect(id1, isNotNull);
      expect(id2, isNotNull);

      final updatedCount = await repo.saveMerchantAlias(
        transactionId: id1!,
        vpa: 'anamika@okicici',
        displayName: 'Anamika General',
        category: 'Groceries',
      );
      expect(updatedCount, 2);

      final allAfterSave = await repo.getAll();
      expect(allAfterSave.every((tx) => tx.merchant == 'Anamika General'), isTrue);
      expect(allAfterSave.every((tx) => tx.category == 'Groceries'), isTrue);

      // Future row via NativeQueueService inherits the saved alias automatically
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(queueChannel, (call) async {
        switch (call.method) {
          case 'getPendingSms':
            return <Map<String, dynamic>>[
              {
                'id': 9,
                'upi_ref': '634011223346',
                'amount': 50.00,
                'direction': 'DEBIT',
                'merchant': 'anamika@okicici',
                'txn_time_millis': DateTime(2026, 12, 6, 12, 0).millisecondsSinceEpoch,
                'raw_body':
                    'Sent Rs.50.00 From HDFC Bank A/c *1234 To anamika@okicici On 06/12/26 Ref 634011223346',
                'sender': 'HDFCBK',
                'received_at': DateTime(2026, 12, 6, 12, 0).millisecondsSinceEpoch,
              },
            ];
          case 'markSynced':
            return 1;
          case 'getPendingNotifications':
            return <Map<String, dynamic>>[];
        }
        return null;
      });

      final queueService = NativeQueueService(channel: queueChannel);
      final syncRes = await queueService.syncNativeQueue(repository: repo);
      expect(syncRes.smsInserted, 1);

      final newest = (await repo.getAll()).firstWhere((tx) => tx.upiRef == '634011223346');
      expect(newest.merchant, 'Anamika General');
      expect(newest.category, 'Groceries');

      // Reparse does not revert the saved alias
      await repo.reparseStoredTransactions();
      final afterReparse = (await repo.getAll()).firstWhere((tx) => tx.upiRef == '634011223346');
      expect(afterReparse.merchant, 'Anamika General');
      expect(afterReparse.category, 'Groceries');

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(queueChannel, null);
    });

    test('saveMerchantAlias matches stored vpa when rawText is already masked, and NativeQueueService resolves alias for queued SMS and notification', () async {
      const queueChannel = MethodChannel('test/alias_masked_regression_queue');
      final repo = InMemoryTransactionRepository();

      // Pre-masked rows stored with vpa in dedicated column (no full VPA in rawText)
      final id1 = await repo.insert(
        Transaction(
          amount: 4500,
          direction: TransactionDirection.debit,
          merchant: 'teastall@okicici',
          vpa: 'teastall@okicici',
          timestamp: DateTime(2026, 12, 16, 9, 0),
          rawText: 'Sent Rs.45.00 From HDFC Bank A/c *1234 To •••@okicici On 16/12/26 Ref •',
          sourceType: TransactionSourceType.sms,
          category: 'Other',
          upiRef: '634099001122',
        ),
      );
      final id2 = await repo.insert(
        Transaction(
          amount: 5500,
          direction: TransactionDirection.debit,
          merchant: 'Old Label',
          vpa: 'teastall@okicici',
          timestamp: DateTime(2026, 12, 16, 10, 0),
          rawText: 'Sent Rs.55.00 From HDFC Bank A/c *1234 To •••@okicici On 16/12/26 Ref •',
          sourceType: TransactionSourceType.sms,
          category: 'Other',
          upiRef: '634099001123',
        ),
      );

      final updatedCount = await repo.saveMerchantAlias(
        transactionId: id1!,
        vpa: 'teastall@okicici',
        displayName: 'Local Tea Stall',
        category: 'Food',
      );
      expect(updatedCount, 2);
      final existing2 = await repo.getById(id2!);
      expect(existing2!.merchant, 'Local Tea Stall');
      expect(existing2.category, 'Food');

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(queueChannel, (call) async {
        switch (call.method) {
          case 'getPendingSms':
            return <Map<String, dynamic>>[
              {
                'id': 11,
                'upi_ref': '634099001124',
                'amount': 65.00,
                'direction': 'DEBIT',
                // Native merchant missing VPA while unmasked raw_body in memory contains VPA
                'merchant': '',
                'txn_time_millis': DateTime(2026, 12, 16, 11, 0).millisecondsSinceEpoch,
                'raw_body':
                    'Sent Rs.65.00 From HDFC Bank A/c *1234 To teastall@okicici On 16/12/26 Ref 634099001124',
                'sender': 'HDFCBK',
                'received_at': DateTime(2026, 12, 16, 11, 0).millisecondsSinceEpoch,
              },
            ];
          case 'markSynced':
            return 1;
          case 'getPendingNotifications':
            return <Map<String, dynamic>>[
              {
                'id': 12,
                'package': 'com.google.android.apps.nbu.paisa.user',
                'title': 'Paid ₹75.00',
                'text': 'Paid ₹75.00 to teastall@okicici Ref 634099001125',
                'bigText': '',
                'dedupe_key': 'hash_notif_12',
                'timestamp': DateTime(2026, 12, 16, 11, 15).millisecondsSinceEpoch,
                'received_at': DateTime(2026, 12, 16, 11, 15).millisecondsSinceEpoch,
              },
            ];
          case 'markNotificationsSynced':
            return 1;
        }
        return null;
      });

      final queueService = NativeQueueService(channel: queueChannel);
      final res = await queueService.syncNativeQueue(repository: repo);
      expect(res.smsInserted, 1);
      expect(res.notificationsInserted, 1);

      final queuedSms = (await repo.getAll()).firstWhere((t) => t.upiRef == '634099001124');
      expect(queuedSms.merchant, 'Local Tea Stall');
      expect(queuedSms.category, 'Food');
      expect(queuedSms.vpa, 'teastall@okicici');
      expect(queuedSms.rawText.contains('teastall@okicici'), isFalse);

      final queuedNotif = (await repo.getAll()).firstWhere((t) => t.upiRef == '634099001125');
      expect(queuedNotif.merchant, 'Local Tea Stall');
      expect(queuedNotif.category, 'Food');
      expect(queuedNotif.vpa, 'teastall@okicici');
      expect(queuedNotif.rawText.contains('teastall@okicici'), isFalse);

      // Re-parse preserves both display name and alias category without unmasked raw_text
      await repo.reparseStoredTransactions();
      final reparsedSms = (await repo.getAll()).firstWhere((t) => t.upiRef == '634099001124');
      final reparsedNotif = (await repo.getAll()).firstWhere((t) => t.upiRef == '634099001125');
      expect(reparsedSms.merchant, 'Local Tea Stall');
      expect(reparsedSms.category, 'Food');
      expect(reparsedNotif.merchant, 'Local Tea Stall');
      expect(reparsedNotif.category, 'Food');

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(queueChannel, null);
    });
  });

  group('HDFC SMS UPI ref extraction & backfill/live dedupe parity', () {
    const smsChannel = MethodChannel('com.rautrex.app/sms_channel');
    const queueChannel = MethodChannel('test/hdfc_dedupe_queue');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(smsChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(queueChannel, null);
    });

    test('Dart SmsParser extracts HDFC Ref <12> and UPI Ref No <12> in priority order', () {
      const hdfcSms =
          'Sent Rs.1.00 From HDFC Bank A/c *1234 To anamika@okicici On 06/12/26 Ref 634011223344';
      final parsedHdfc = SmsParser.parse(body: hdfcSms, sender: 'HDFCBK');
      expect(parsedHdfc, isNotNull);
      expect(parsedHdfc!.upiRef, '634011223344');
      expect(parsedHdfc.dedupeHash, 'upi:634011223344:debit');
      expect(parsedHdfc.merchant, 'anamika@okicici');
      expect(parsedHdfc.displayMerchant, 'UPI · anamika@okicici');

      expect(
        SmsParser.extractUpiRef(
          'A/c XX4222 debited Ref 111111111111 UPI Ref No 222222222222 UPI:333333333333',
        ),
        '333333333333',
      );
      expect(
        SmsParser.extractUpiRef('HDFC Bank: Rs 200 debited UPI Ref No: 444455556666'),
        '444455556666',
      );
    });

    test('live native queue sync and inbox backfill produce identical dedupeHash and zero duplicates', () async {
      const hdfcSms =
          'Sent Rs.1.00 From HDFC Bank A/c *1234 To anamika@okicici On 06/12/26 Ref 634011223344';
      const noRefSms =
          'Alert: INR 500.00 spent on HDFC Bank Card ending 6789 at FLIPKART on 06-12-26.';

      final liveTs = DateTime(2026, 12, 6, 18, 0, 0).millisecondsSinceEpoch;
      final inboxTs = liveTs + 2500; // 2.5s Inbox.DATE offset

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(queueChannel, (call) async {
        switch (call.method) {
          case 'getPendingSms':
            return <Map<String, dynamic>>[
              {
                'id': 1,
                'upi_ref': '634011223344',
                'amount': 1.00,
                'direction': 'DEBIT',
                'merchant': 'anamika@okicici',
                'txn_time_millis': liveTs,
                'raw_body': hdfcSms,
                'sender': 'HDFCBK',
                'received_at': liveTs,
              },
              {
                'id': 2,
                'upi_ref': null,
                'amount': 500.00,
                'direction': 'DEBIT',
                'merchant': 'FLIPKART',
                'txn_time_millis': liveTs,
                'raw_body': noRefSms,
                'sender': 'AD-HDFCBK',
                'received_at': liveTs,
              },
            ];
          case 'markSynced':
            return 2;
          case 'getPendingNotifications':
            return <Map<String, dynamic>>[];
        }
        return null;
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(smsChannel, (call) async {
        if (call.method == 'getInboxSms') {
          return <Map<String, dynamic>>[
            {'body': hdfcSms, 'sender': 'HDFCBK', 'timestamp': inboxTs},
            {'body': noRefSms, 'sender': 'AD-HDFCBK', 'timestamp': inboxTs},
          ];
        }
        return null;
      });

      final repo = InMemoryTransactionRepository();
      final nativeQueue = NativeQueueService(channel: queueChannel);
      final smsService = SmsService();

      final queueRes = await nativeQueue.syncNativeQueue(repository: repo);
      expect(queueRes.smsInserted, 2);

      final backfillRes = await smsService.runBackfill(
        sinceTimestamp: liveTs - 60000,
        repository: repo,
      );
      expect(backfillRes.insertedCount, 0);
      expect(backfillRes.duplicateCount, 2);
      expect(await repo.count(), 2);
    });
  });
}
