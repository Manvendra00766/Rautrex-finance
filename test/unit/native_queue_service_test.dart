import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/services/native_queue_service.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NativeQueueService.syncNativeQueue', () {
    const channel = MethodChannel('test/native_queue');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('imports pending SMS rows, avoids floating-point paise errors, and marks synced', () async {
      final markedIds = <int>[];
      final markedNotifIds = <int>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getPendingSms':
            return <Map<String, dynamic>>[
              {
                'id': 1,
                'upi_ref': '634023586564',
                'amount': 89.00,
                'direction': 'DEBIT',
                'merchant': 'Anamika general',
                'balance': 13423.50,
                'txn_time_millis': DateTime(2026, 12, 6, 11, 32, 54).millisecondsSinceEpoch,
                'raw_body':
                    'A/c XXXXX4222 debited with INR 89.00, 06-12-26 11:32:54 thru UPI:634023586564 to Anamika general thru UPI. Bal INR 13423.50',
                'sender': 'PNBSMS',
                'received_at': DateTime(2026, 12, 6, 11, 32, 55).millisecondsSinceEpoch,
              },
              {
                'id': 2,
                'upi_ref': '634026247104',
                'amount': 149.50,
                'direction': 'DEBIT',
                'merchant': 'Swiggy',
                'balance': 13274.00,
                'txn_time_millis': DateTime(2026, 12, 6, 14, 21, 44).millisecondsSinceEpoch,
                'raw_body':
                    'A/c XXXXX4222 debited with INR 149.50, 06-12-26 14:21:44 thru UPI:634026247104 to Swiggy thru UPI. Bal INR 13274.00',
                'sender': 'PNBSMS',
                'received_at': DateTime(2026, 12, 6, 14, 21, 45).millisecondsSinceEpoch,
              },
            ];
          case 'markSynced':
            final args = call.arguments as Map<dynamic, dynamic>;
            markedIds.addAll((args['ids'] as List<dynamic>).cast<int>());
            return markedIds.length;
          case 'getPendingNotifications':
            return <Map<String, dynamic>>[];
          case 'markNotificationsSynced':
            final args = call.arguments as Map<dynamic, dynamic>;
            markedNotifIds.addAll((args['ids'] as List<dynamic>).cast<int>());
            return markedNotifIds.length;
        }
        return null;
      });

      final repo = InMemoryTransactionRepository();
      final service = NativeQueueService(channel: channel);

      var changeNotifications = 0;
      final sub = repo.changes.listen((_) => changeNotifications++);

      final result = await service.syncNativeQueue(repository: repo);

      expect(result.smsFetched, 2);
      expect(result.smsInserted, 2);
      expect(result.skippedDuplicates, 0);
      expect(markedIds, [1, 2]);
      expect(changeNotifications, 2);

      final all = await repo.getAll();
      expect(all.length, 2);
      expect(all.any((tx) => tx.upiRef == '634023586564' && tx.amount == 8900), isTrue);
      expect(all.any((tx) => tx.upiRef == '634026247104' && tx.amount == 14950 && tx.category == 'Food'), isTrue);

      // Re-syncing the same pending rows is idempotent (upi_ref dedupe)
      markedIds.clear();
      final secondResult = await service.syncNativeQueue(repository: repo);
      expect(secondResult.smsInserted, 0);
      expect(secondResult.skippedDuplicates, 2);
      expect(markedIds, [1, 2]);
      expect(await repo.count(), 2);

      await sub.cancel();
    });

    test('imports pending notification rows safely and merges or inserts', () async {
      final markedNotifIds = <int>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getPendingSms':
            return <Map<String, dynamic>>[];
          case 'getPendingNotifications':
            return <Map<String, dynamic>>[
              {
                'id': 10,
                'package': 'com.google.android.apps.nbu.paisa.user',
                'title': 'Paid ₹75 to Metro',
                'text': 'UPI transaction successful',
                'bigText': '',
                'timestamp': DateTime(2026, 12, 6, 15, 0, 0).millisecondsSinceEpoch,
                'received_at': DateTime(2026, 12, 6, 15, 0, 1).millisecondsSinceEpoch,
              },
            ];
          case 'markNotificationsSynced':
            final args = call.arguments as Map<dynamic, dynamic>;
            markedNotifIds.addAll((args['ids'] as List<dynamic>).cast<int>());
            return markedNotifIds.length;
        }
        return null;
      });

      final repo = InMemoryTransactionRepository();
      final service = NativeQueueService(channel: channel);
      final result = await service.syncNativeQueue(repository: repo);

      expect(result.notificationsFetched, 1);
      expect(result.notificationsInserted, 1);
      expect(markedNotifIds, [10]);

      final stored = await repo.getAll();
      expect(stored.length, 1);
      expect(stored.first.sourceType, TransactionSourceType.notification);
      expect(stored.first.amount, 7500);
    });

    test('keeps queue row when Dart insert fails, deletes only after insert succeeds or dedupes', () async {
      final markedSmsIds = <int>[];
      final markedNotifIds = <int>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getPendingSms':
            return <Map<String, dynamic>>[
              {
                'id': 21,
                'upi_ref': '634099887766',
                'amount': 250.00,
                'direction': 'DEBIT',
                'merchant': 'Tea Stall',
                'balance': 4750.00,
                'account_suffix': '8910',
                'txn_time_millis': DateTime(2026, 12, 16, 10, 0).millisecondsSinceEpoch,
                'raw_body': 'A/c •8910 debited Rs 250.00 to Tea Stall UPI:•. Avl Bal INR 4,750.00',
                'sender': 'VM-HDFCBK',
                'received_at': DateTime(2026, 12, 16, 10, 0).millisecondsSinceEpoch,
              },
            ];
          case 'markSynced':
            final args = call.arguments as Map<dynamic, dynamic>;
            markedSmsIds.addAll((args['ids'] as List<dynamic>).cast<int>());
            return markedSmsIds.length;
          case 'getPendingNotifications':
            return <Map<String, dynamic>>[
              {
                'id': 31,
                'package': 'com.google.android.apps.nbu.paisa.user',
                'title': 'Paid ₹49.00',
                'text': 'Paid ₹49.00 to Chai Stall',
                'bigText': '',
                'amount': 49.00,
                'direction': 'DEBIT',
                'merchant': 'Chai Stall',
                'parsed': 1,
                'dedupe_key': 'hash_31',
                'timestamp': DateTime(2026, 12, 16, 10, 5).millisecondsSinceEpoch,
                'received_at': DateTime(2026, 12, 16, 10, 5).millisecondsSinceEpoch,
              },
            ];
          case 'markNotificationsSynced':
            final args = call.arguments as Map<dynamic, dynamic>;
            markedNotifIds.addAll((args['ids'] as List<dynamic>).cast<int>());
            return markedNotifIds.length;
        }
        return null;
      });

      final failingRepo = _FailingInsertRepository();
      final service = NativeQueueService(channel: channel);

      // 1. Fail mode: inserts throw -> queue rows MUST NOT be deleted
      failingRepo.shouldFailInsert = true;
      final res1 = await service.syncNativeQueue(repository: failingRepo);
      expect(res1.smsInserted, 0);
      expect(res1.notificationsInserted, 0);
      expect(markedSmsIds, isEmpty);
      expect(markedNotifIds, isEmpty);
      expect(await failingRepo.count(), 0);

      // 2. Retry succeeds -> queue rows are confirmed & deleted
      failingRepo.shouldFailInsert = false;
      final res2 = await service.syncNativeQueue(repository: failingRepo);
      expect(res2.smsInserted, 1);
      expect(res2.notificationsInserted, 1);
      expect(markedSmsIds, [21]);
      expect(markedNotifIds, [31]);
      expect(await failingRepo.count(), 2);
    });
  });
}

class _FailingInsertRepository extends InMemoryTransactionRepository {
  bool shouldFailInsert = false;

  @override
  Future<int?> insert(Transaction transaction) {
    if (shouldFailInsert) {
      return Future<int?>.error(StateError('Simulated DB write failure'));
    }
    return super.insert(transaction);
  }
}
