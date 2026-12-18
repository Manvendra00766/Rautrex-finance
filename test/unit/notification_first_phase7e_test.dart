import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/services/native_queue_service.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/permissions/data/balance_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/capture_gap_detector.dart';
import 'package:rautrex_test/features/profile/data/capture_coverage.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';

void main() {
  Transaction makeSmsWithBal({
    required int id,
    required int amountPaise,
    TransactionDirection direction = TransactionDirection.debit,
    required String suffix,
    required int balancePaise,
    required DateTime timestamp,
    String sender = 'VM-HDFCBK',
    String? upiRef,
  }) {
    return Transaction(
      id: id,
      amount: amountPaise,
      direction: direction,
      merchant: 'SMS Merchant $id',
      accountHint: 'XX$suffix',
      timestamp: timestamp,
      rawText: 'masked sms',
      sourceType: TransactionSourceType.sms,
      captureSource: TransactionCaptureSource.receiver,
      sender: sender,
      balancePaise: balancePaise,
      upiRef: upiRef,
    );
  }

  group('Phase 7E notification-first capture', () {
    final t0 = DateTime(2027, 1, 10, 12, 0);

    test('notification-only Rs 200 UPI debit creates one row and raises no gap or capture-gap card', () async {
      final repo = InMemoryTransactionRepository();
      final tx = NotificationParser.parse(
        package: NotificationParser.gpayPackage,
        title: 'Paid ₹200.00',
        text: 'Paid ₹200 to Kirana Mart',
        timestamp: t0,
        notificationKey: 'gpay|200|1',
      )!
          .copyWith(captureSource: TransactionCaptureSource.receiver);

      final id = await repo.insert(tx);
      expect(id, isNotNull);
      expect(await repo.count(), 1);

      final all = await repo.getAll();
      final captureGap = CaptureGapDetector.evaluateFromTransactions(
        transactions: all,
      );
      expect(captureGap.captureGapDetected, isFalse);

      final balanceGaps = BalanceGapDetector.detectGaps(
        transactions: all,
        now: t0.add(const Duration(minutes: 5)),
      );
      expect(balanceGaps, isEmpty);
    });

    test('notification then SMS AND SMS then notification merge cleanly keeping SMS ref/suffix/balance and richer payee', () async {
      // Order 1: Notification arrives first, bank SMS arrives later
      final repo1 = InMemoryTransactionRepository();
      final notif1 = NotificationParser.parse(
        package: NotificationParser.phonePePackage,
        title: 'Paid ₹650',
        text: 'Paid ₹650 to Roastery Coffee',
        timestamp: t0,
        notificationKey: 'phonepe|650|1',
      )!;
      final sms1 = SmsParser.parse(
        sender: 'VM-HDFCBK',
        body:
            'Sent Rs.650.00 From HDFC Bank A/c XX1234 To roastery@okhdfcbank On 10-01-27 Ref 701122334455 Avl Bal INR 9350.00',
        timestamp: t0.add(const Duration(seconds: 40)),
      )!;

      await repo1.insert(notif1);
      await repo1.insert(sms1);
      expect(await repo1.count(), 1);
      final merged1 = (await repo1.getAll()).single;
      expect(merged1.upiRef, '701122334455');
      expect(merged1.accountSuffix, '1234');
      expect(merged1.balancePaise, 935000);
      expect(merged1.merchant, 'Roastery Coffee');
      expect(merged1.hasMergedCrossSource, isTrue);

      // Order 2: SMS arrives first, notification arrives later
      final repo2 = InMemoryTransactionRepository();
      await repo2.insert(sms1);
      await repo2.insert(notif1);
      expect(await repo2.count(), 1);
      final merged2 = (await repo2.getAll()).single;
      expect(merged2.upiRef, '701122334455');
      expect(merged2.accountSuffix, '1234');
      expect(merged2.balancePaise, 935000);
      expect(merged2.merchant, 'Roastery Coffee');
      expect(merged2.hasMergedCrossSource, isTrue);
    });

    test('cross-source merge never overrides a user-edited payee or a merchant_alias', () async {
      final repo = InMemoryTransactionRepository();
      final smsTx = SmsParser.parse(
        sender: 'VM-HDFCBK',
        body:
            'Sent Rs.320.00 From HDFC Bank A/c XX1234 To favorite@okicici On 10-01-27 Ref 709988776655 Avl Bal INR 5000.00',
        timestamp: t0,
      )!;
      final id = (await repo.insert(smsTx))!;
      await repo.saveMerchantAlias(
        transactionId: id,
        vpa: 'favorite@okicici',
        displayName: 'My Favorite Bakery',
        category: 'Food',
      );

      // Late notification arrives with a longer generic name -> must NOT override user alias
      final lateNotif = NotificationParser.parse(
        package: NotificationParser.gpayPackage,
        title: 'Paid ₹320.00',
        text: 'Paid ₹320 to Favorite Bakery And Cafe Pvt Ltd',
        timestamp: t0.add(const Duration(seconds: 30)),
        notificationKey: 'gpay|320|alias',
      )!;
      await repo.insert(lateNotif);

      expect(await repo.count(), 1);
      final stored = (await repo.getAll()).single;
      expect(stored.merchant, 'My Favorite Bakery');
      expect(stored.category, 'Food');
    });

    test('two identical Rs 1 payments within a minute remain two rows', () async {
      final repo = InMemoryTransactionRepository();
      final n1 = NotificationParser.parse(
        package: NotificationParser.paytmPackage,
        title: 'Paid ₹1.00',
        text: 'Paid ₹1.00 to Chai Point',
        timestamp: t0,
        notificationKey: 'paytm|1|a',
      )!;
      final n2 = NotificationParser.parse(
        package: NotificationParser.paytmPackage,
        title: 'Paid ₹1.00',
        text: 'Paid ₹1.00 to Chai Point',
        timestamp: t0.add(const Duration(seconds: 45)),
        notificationKey: 'paytm|1|b',
      )!;

      await repo.insert(n1);
      await repo.insert(n2);
      await repo.reparseStoredTransactions();
      expect(await repo.count(), 2);
    });
  });

  group('Phase 7E BalanceGapDetector aggregation & attribution', () {
    final now = DateTime(2027, 1, 10, 18, 0);

    test('balance drop of Rs 450 creates one aggregated event worded as Rs 450 untracked spend', () {
      final t1 = DateTime(2027, 1, 10, 10, 0);
      final t2 = DateTime(2027, 1, 10, 14, 0);
      final gaps = BalanceGapDetector.detectGaps(
        transactions: [
          makeSmsWithBal(
            id: 1,
            amountPaise: 60000,
            suffix: '1234',
            balancePaise: 500000,
            timestamp: t1,
          ),
          makeSmsWithBal(
            id: 2,
            amountPaise: 70000,
            suffix: '1234',
            // 5000 - 700 - 450 = 3850
            balancePaise: 385000,
            timestamp: t2,
          ),
        ],
        now: now,
      );

      expect(gaps, hasLength(1));
      expect(gaps.single.gapAmountPaise, 45000);
      expect(gaps.single.homeCardTitle, contains('Rs 450 untracked spend'));
      expect(gaps.single.homeCardTitle, contains('(XX1234)'));
    });

    test('two missed payments in one window give one aggregated gap with the summed amount and dismiss clears it', () async {
      final store = InMemoryBalanceGapStore();
      final t1 = DateTime(2027, 1, 10, 9, 0);
      final t2 = DateTime(2027, 1, 10, 16, 0);

      // Two missed debits (Rs 150 + Rs 300 = Rs 450 total) between t1 and t2
      final txs = [
        makeSmsWithBal(
          id: 1,
          amountPaise: 100000,
          suffix: '1234',
          balancePaise: 500000,
          timestamp: t1,
        ),
        makeSmsWithBal(
          id: 2,
          amountPaise: 55000,
          suffix: '1234',
          // 5000 - 550 - (150 + 300) = 4000
          balancePaise: 400000,
          timestamp: t2,
        ),
      ];

      final active = await store.syncAndListActiveGaps(txs, now: now);
      expect(active, hasLength(1));
      expect(active.single.gapAmountPaise, 45000);

      await store.dismissGap(active.single);
      final afterDismiss = await store.syncAndListActiveGaps(txs, now: now);
      expect(afterDismiss, isEmpty);
    });

    test('multi-account user with ambiguous notification-only rows does not get a false gap card', () {
      final t1 = DateTime(2027, 1, 10, 10, 0);
      final t2 = DateTime(2027, 1, 10, 10, 15);
      final tNotif = DateTime(2027, 1, 10, 11, 0);
      final t3 = DateTime(2027, 1, 10, 11, 45);
      final t4 = DateTime(2027, 1, 10, 12, 0);

      final txs = [
        // Account XX1234 window [10:00, 12:00] drops by Rs 200 (the notif debit)
        makeSmsWithBal(
          id: 1,
          amountPaise: 60000,
          suffix: '1234',
          balancePaise: 500000,
          timestamp: t1,
        ),
        makeSmsWithBal(
          id: 2,
          amountPaise: 60000,
          suffix: '1234',
          balancePaise: 420000, // 5000 - 600 - 200 = 4200
          timestamp: t4,
        ),
        // Account XX5678 overlapping window [10:15, 11:45] drops by Rs 300 SMS
        makeSmsWithBal(
          id: 3,
          amountPaise: 10000,
          suffix: '5678',
          balancePaise: 300000,
          timestamp: t2,
          sender: 'VM-ICICIB',
        ),
        makeSmsWithBal(
          id: 4,
          amountPaise: 30000,
          suffix: '5678',
          balancePaise: 270000,
          timestamp: t3,
          sender: 'VM-ICICIB',
        ),
        // Notification-only debit with NO account suffix inside overlapping window
        Transaction(
          id: 5,
          amount: 20000,
          direction: TransactionDirection.debit,
          merchant: 'Snack Shop',
          timestamp: tNotif,
          rawText: 'Paid Rs 200',
          sourceType: TransactionSourceType.notification,
          sourceApp: NotificationParser.gpayPackage,
        ),
      ];

      // Without multi-account guard, XX5678 would misattribute the Rs 200 notif row and raise a false gap.
      // With the guard, ambiguous windows skip raising a false alarm.
      final gaps = BalanceGapDetector.detectGaps(
        transactions: txs,
        now: now,
        knownAccountCount: 2,
      );
      expect(gaps, isEmpty);
    });

    test('single-account user or single active balance-changing window counts unknown notification debits cleanly', () {
      final t1 = DateTime(2027, 1, 10, 10, 0);
      final tNotif = DateTime(2027, 1, 10, 11, 0);
      final t2 = DateTime(2027, 1, 10, 12, 0);

      final txs = [
        makeSmsWithBal(
          id: 1,
          amountPaise: 60000,
          suffix: '1234',
          balancePaise: 500000,
          timestamp: t1,
        ),
        Transaction(
          id: 2,
          amount: 20000,
          direction: TransactionDirection.debit,
          merchant: 'Tea Stall',
          timestamp: tNotif,
          rawText: 'Paid Rs 200',
          sourceType: TransactionSourceType.notification,
          sourceApp: NotificationParser.gpayPackage,
        ),
        makeSmsWithBal(
          id: 3,
          amountPaise: 60000,
          suffix: '1234',
          balancePaise: 420000, // 5000 - 200(notif) - 600(sms) = 4200 exact
          timestamp: t2,
        ),
      ];

      // Works both for 1-account user and 2-account user where only XX1234 changed balance
      expect(
        BalanceGapDetector.detectGaps(transactions: txs, now: now, knownAccountCount: 1),
        isEmpty,
      );
      expect(
        BalanceGapDetector.detectGaps(transactions: txs, now: now, knownAccountCount: 2),
        isEmpty,
      );
    });
  });

  group('Phase 7E CaptureCoverageCalculator & ListenerHealthPolicy', () {
    final now = DateTime(2027, 1, 20, 12, 0);

    test('computes last 30 days SMS-only, notif-only, both (merged), and total share per bank', () {
      final accounts = [
        const UserAccount(id: 1, bankName: 'HDFC Bank', suffix: '1234'),
        const UserAccount(id: 2, bankName: 'ICICI', suffix: '5678'),
      ];

      final txs = [
        // HDFC: 2 SMS only, 1 merged (both), plus 1 expired SMS 40 days ago (ignored)
        makeSmsWithBal(
          id: 1,
          amountPaise: 80000,
          suffix: '1234',
          balancePaise: 500000,
          timestamp: now.subtract(const Duration(days: 2)),
          sender: 'VM-HDFCBK',
        ),
        makeSmsWithBal(
          id: 2,
          amountPaise: 90000,
          suffix: '1234',
          balancePaise: 410000,
          timestamp: now.subtract(const Duration(days: 1)),
          sender: 'VM-HDFCBK',
        ),
        Transaction(
          id: 3,
          amount: 120000,
          direction: TransactionDirection.debit,
          merchant: 'Grocery',
          accountHint: 'XX1234',
          timestamp: now.subtract(const Duration(days: 3)),
          rawText: 'masked',
          sourceType: TransactionSourceType.sms,
          sender: 'VM-HDFCBK',
          sourceApp: NotificationParser.gpayPackage,
          hasMergedCrossSource: true,
        ),
        makeSmsWithBal(
          id: 4,
          amountPaise: 50000,
          suffix: '1234',
          balancePaise: 400000,
          timestamp: now.subtract(const Duration(days: 40)),
          sender: 'VM-HDFCBK',
        ),
        // ICICI: 1 SMS only
        makeSmsWithBal(
          id: 5,
          amountPaise: 60000,
          suffix: '5678',
          balancePaise: 300000,
          timestamp: now.subtract(const Duration(days: 4)),
          sender: 'JK-ICICIB-S',
        ),
        // Notification-only small UPI payments (no SMS bank)
        Transaction(
          id: 6,
          amount: 15000,
          direction: TransactionDirection.debit,
          merchant: 'Tea',
          timestamp: now.subtract(const Duration(days: 1)),
          rawText: 'Paid Rs 150',
          sourceType: TransactionSourceType.notification,
          sourceApp: NotificationParser.gpayPackage,
        ),
        Transaction(
          id: 7,
          amount: 25000,
          direction: TransactionDirection.debit,
          merchant: 'Auto',
          timestamp: now.subtract(const Duration(days: 2)),
          rawText: 'Paid Rs 250',
          sourceType: TransactionSourceType.notification,
          sourceApp: NotificationParser.phonePePackage,
        ),
        // Manual / seed excluded
        Transaction(
          id: 8,
          amount: 10000,
          direction: TransactionDirection.debit,
          merchant: 'Cash',
          timestamp: now.subtract(const Duration(days: 1)),
          rawText: 'manual',
          sourceType: TransactionSourceType.sms,
          isManual: true,
        ),
        Transaction(
          id: 9,
          amount: 10000,
          direction: TransactionDirection.debit,
          merchant: 'Sample',
          timestamp: now.subtract(const Duration(days: 1)),
          rawText: 'seed',
          sourceType: TransactionSourceType.sms,
          category: 'seed',
        ),
      ];

      final report = CaptureCoverageCalculator.compute(
        transactions: txs,
        userAccounts: accounts,
        now: now,
      );

      expect(report.total.smsOnlyCount, 3);
      expect(report.total.notificationOnlyCount, 2);
      expect(report.total.bothCount, 1);
      expect(report.total.totalCount, 6);
      expect(report.total.notificationOnlyPercent, 33); // 2/6 = 33.3%

      final hdfc = report.rows.firstWhere((r) => r.label.contains('HDFC Bank'));
      expect(hdfc.smsOnlyCount, 2);
      expect(hdfc.bothCount, 1);
      expect(hdfc.notificationOnlyCount, 0);

      final icici = report.rows.firstWhere((r) => r.label.contains('ICICI'));
      expect(icici.smsOnlyCount, 1);

      final notifApps = report.rows.firstWhere((r) => r.label.contains('Payment apps'));
      expect(notifApps.notificationOnlyCount, 2);
      expect(notifApps.notificationOnlyPercent, 100);
    });

    test('ListenerHealthPolicy checks lastPaymentNotificationSeenAt, recent 7d SMS, and disabled state accurately', () async {
      final recentSms = [
        makeSmsWithBal(
          id: 1,
          amountPaise: 70000,
          suffix: '1234',
          balancePaise: 400000,
          timestamp: now.subtract(const Duration(days: 1)),
        ),
      ];

      // 1. Null timestamp (fresh install / upgrade) -> healthy, no card
      expect(
        ListenerHealthPolicy.evaluate(
          listenerEnabled: true,
          listenerRequired: true,
          lastPaymentNotificationSeenAt: null,
          transactions: recentSms,
          now: now,
        ).unhealthy,
        isFalse,
      );

      // 2. 8-day-old timestamp + recent SMS -> unhealthy & silentFor7Days
      final staleRes = ListenerHealthPolicy.evaluate(
        listenerEnabled: true,
        listenerRequired: true,
        lastPaymentNotificationSeenAt: now.subtract(const Duration(days: 8)),
        transactions: recentSms,
        now: now,
      );
      expect(staleRes.unhealthy, isTrue);
      expect(staleRes.silentFor7Days, isTrue);

      // 3. 8-day-old timestamp + NO SMS in last 7 days -> healthy
      final oldSmsOnly = [
        makeSmsWithBal(
          id: 1,
          amountPaise: 70000,
          suffix: '1234',
          balancePaise: 400000,
          timestamp: now.subtract(const Duration(days: 9)),
        ),
      ];
      expect(
        ListenerHealthPolicy.evaluate(
          listenerEnabled: true,
          listenerRequired: true,
          lastPaymentNotificationSeenAt: now.subtract(const Duration(days: 8)),
          transactions: oldSmsOnly,
          now: now,
        ).unhealthy,
        isFalse,
      );

      // 4. Listener disabled -> unhealthy with silentFor7Days=false (other card)
      final disabledRes = ListenerHealthPolicy.evaluate(
        listenerEnabled: false,
        listenerRequired: true,
        lastPaymentNotificationSeenAt: now.subtract(const Duration(days: 8)),
        transactions: recentSms,
        now: now,
      );
      expect(disabledRes.unhealthy, isTrue);
      expect(disabledRes.silentFor7Days, isFalse);

      // 5. NativeQueueService updates lastPaymentNotificationSeenAt even if queued notification merges/dedupes
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('test/phase7e_listener_seen_queue');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getPendingSms') return <dynamic>[];
        if (call.method == 'getPendingNotifications') {
          return [
            {
              'id': 1,
              'package': NotificationParser.gpayPackage,
              'title': 'Paid ₹700.00',
              'text': 'Paid ₹700 to Local Mart',
              'bigText': '',
              'timestamp': recentSms.single.timestamp
                  .add(const Duration(seconds: 20))
                  .millisecondsSinceEpoch,
              'received_at': now.millisecondsSinceEpoch,
              'parsed': 1,
              'amount': 700.0,
              'direction': 'DEBIT',
              'merchant': 'Local Mart',
              'notificationKey': 'gpay|700|1',
            },
          ];
        }
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final repo = InMemoryTransactionRepository();
      await repo.insert(recentSms.single);
      final promptStore = InMemoryPromptStateStore(
        lastPaymentNotificationSeenAt: now.subtract(const Duration(days: 8)),
      );
      final syncService = NativeQueueService(channel: channel);
      await syncService.syncNativeQueue(
        repository: repo,
        promptStateStore: promptStore,
        nowProvider: () => now,
      );

      expect(promptStore.lastPaymentNotificationSeenAt, now);
      expect(
        ListenerHealthPolicy.evaluate(
          listenerEnabled: true,
          listenerRequired: true,
          lastPaymentNotificationSeenAt: promptStore.lastPaymentNotificationSeenAt,
          transactions: await repo.getAll(),
          now: now,
        ).unhealthy,
        isFalse,
      );
    });
  });
}
