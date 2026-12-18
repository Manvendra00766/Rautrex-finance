import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/rules/duplicate_rule.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

void main() {
  group('Phase 7B notification & cross-source dedupe rules', () {
    final t0 = DateTime(2026, 12, 15, 11, 0, 0);

    test('notification-only payment of Rs 49 creates one row', () async {
      final repo = InMemoryTransactionRepository();
      final tx = NotificationParser.parse(
        package: NotificationParser.gpayPackage,
        title: 'Paid ₹49.00',
        text: 'Paid ₹49.00 to Local Tea Stall',
        timestamp: t0,
        notificationKey: 'gpay|49|1',
      );

      expect(tx, isNotNull);
      expect(tx!.amount, 4900);
      expect(tx.sourceType, TransactionSourceType.notification);
      expect(tx.sourceApp, NotificationParser.gpayPackage);
      expect(tx.upiRef, isNull);

      final id = await repo.insert(tx);
      expect(id, isNotNull);
      expect(await repo.count(), 1);
      final stored = (await repo.getAll()).single;
      expect(stored.amount, 4900);
      expect(stored.merchant, 'Local Tea Stall');
    });

    test('SMS + notification for Rs 800 within 60 seconds merges to one row with SMS UPI ref', () async {
      final repo = InMemoryTransactionRepository();

      final notifTx = NotificationParser.parse(
        package: NotificationParser.gpayPackage,
        title: 'Paid ₹800.00',
        text: 'Paid ₹800.00 to Blue Tokai Coffee',
        timestamp: t0,
        notificationKey: 'gpay|800|1',
      )!;
      final smsTx = SmsParser.parse(
        sender: 'VM-HDFCBK',
        body:
            'UPDATE: INR 800.00 debited from HDFC Bank XX1234 on 15-12-26. Info: UPI-634055443322-merchant@okhdfcbank. Avl bal:INR 4,200.00',
        timestamp: t0.add(const Duration(seconds: 45)),
      )!;

      await repo.insert(notifTx);
      await repo.insert(smsTx);
      await repo.reparseStoredTransactions();

      expect(await repo.count(), 1);
      final merged = (await repo.getAll()).single;
      expect(merged.amount, 80000);
      expect(merged.upiRef, '634055443322');
      expect(merged.hasMergedCrossSource, isTrue);
      expect(merged.balancePaise, 420000);
    });

    test('two identical Rs 1 notifications 20 seconds apart from the same app create two rows', () async {
      final repo = InMemoryTransactionRepository();

      final n1 = NotificationParser.parse(
        package: NotificationParser.phonePePackage,
        title: 'Paid ₹1',
        text: 'Paid ₹1 to Vendor',
        timestamp: t0,
        notificationKey: 'phonepe|1|event1',
      )!;
      final n2 = NotificationParser.parse(
        package: NotificationParser.phonePePackage,
        title: 'Paid ₹1',
        text: 'Paid ₹1 to Vendor',
        timestamp: t0.add(const Duration(seconds: 20)),
        notificationKey: 'phonepe|1|event2',
      )!;

      final id1 = await repo.insert(n1);
      final id2 = await repo.insert(n2);
      expect(id1, isNotNull);
      expect(id2, isNotNull);

      await repo.reparseStoredTransactions();
      expect(await repo.count(), 2);

      final directMerge = DuplicateMergeRule.mergeDuplicates([n1, n2]);
      expect(directMerge.mergedTransactions.length, 2);
      expect(directMerge.droppedIds, isEmpty);
    });

    test('two identical Rs 1 notifications from different apps within window stay two rows', () async {
      final nGpay = NotificationParser.parse(
        package: NotificationParser.gpayPackage,
        title: 'Paid ₹1',
        text: 'Paid ₹1 to Vendor',
        timestamp: t0,
        notificationKey: 'gpay|1',
      )!;
      final nPaytm = NotificationParser.parse(
        package: NotificationParser.paytmPackage,
        title: 'Paid ₹1',
        text: 'Paid ₹1 to Vendor',
        timestamp: t0.add(const Duration(seconds: 5)),
        notificationKey: 'paytm|1',
      )!;

      final repo = InMemoryTransactionRepository();
      await repo.insert(nGpay);
      await repo.insert(nPaytm);
      await repo.reparseStoredTransactions();
      expect(await repo.count(), 2);
    });

    test('SMS already matched to one notification cannot swallow a second Rs 800 notification within 120s', () async {
      final repo = InMemoryTransactionRepository();

      final n1 = NotificationParser.parse(
        package: NotificationParser.gpayPackage,
        title: 'Paid ₹800.00',
        text: 'Paid ₹800.00 to Shop One',
        timestamp: t0,
        notificationKey: 'gpay|800|first',
      )!;
      final sms1 = SmsParser.parse(
        sender: 'VM-HDFCBK',
        body:
            'UPDATE: INR 800.00 debited from HDFC Bank XX1234 on 15-12-26. Info: UPI-634011112222-shop@okicici',
        timestamp: t0.add(const Duration(seconds: 15)),
      )!;
      final n2 = NotificationParser.parse(
        package: NotificationParser.gpayPackage,
        title: 'Paid ₹800.00',
        text: 'Paid ₹800.00 to Shop One',
        timestamp: t0.add(const Duration(seconds: 35)),
        notificationKey: 'gpay|800|second',
      )!;

      await repo.insert(n1);
      await repo.insert(sms1);
      await repo.insert(n2);

      expect(await repo.count(), 2);
    });

    test('parses notification-only payment for each of the five apps and preserves payee in DB', () async {
      final cases = <({
        String pkg,
        String title,
        String text,
        int expectedAmountPaise,
        String expectedPayee,
      })>[
        (
          pkg: NotificationParser.gpayPackage,
          title: 'Paid ₹49.00',
          text: 'Paid ₹49.00 to Local Tea Stall',
          expectedAmountPaise: 4900,
          expectedPayee: 'Local Tea Stall',
        ),
        (
          pkg: NotificationParser.phonePePackage,
          title: 'Paid ₹125',
          text: 'Payment of ₹125.00 to Metro Bakery is successful',
          expectedAmountPaise: 12500,
          expectedPayee: 'Metro Bakery',
        ),
        (
          pkg: NotificationParser.paytmPackage,
          title: 'Paid Rs. 85',
          text: 'Paid Rs. 85.00 to Fresh Mart',
          expectedAmountPaise: 8500,
          expectedPayee: 'Fresh Mart',
        ),
        (
          pkg: NotificationParser.superMoneyPackage,
          title: 'Paid ₹60',
          text: '₹60.00 paid to Chai Point',
          expectedAmountPaise: 6000,
          expectedPayee: 'Chai Point',
        ),
        (
          pkg: NotificationParser.bhimPackage,
          title: 'Paid ₹35',
          text: '₹35.00 paid to Corner Kirana',
          expectedAmountPaise: 3500,
          expectedPayee: 'Corner Kirana',
        ),
      ];

      final repo = InMemoryTransactionRepository();
      for (var i = 0; i < cases.length; i++) {
        final item = cases[i];
        final parsed = NotificationParser.parse(
          package: item.pkg,
          title: item.title,
          text: item.text,
          timestamp: t0.add(Duration(minutes: i + 1)),
          notificationKey: '${item.pkg}|case|$i',
        );
        expect(parsed, isNotNull, reason: 'Failed to parse ${item.pkg}');
        expect(parsed!.merchant, item.expectedPayee);
        expect(parsed.amount, item.expectedAmountPaise);
        final insertedId = await repo.insert(parsed);
        expect(insertedId, isNotNull);
        final stored = await repo.getById(insertedId!);
        expect(stored, isNotNull);
        expect(stored!.merchant, item.expectedPayee);
        expect(stored.sourceApp, item.pkg);
      }

      expect(await repo.count(), 5);
    });
  });
}
