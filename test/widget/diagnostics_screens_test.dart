import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/diagnostics/diagnostics_store.dart';
import 'package:rautrex_test/core/diagnostics/parser_diagnostics.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/core/services/native_queue_service.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_theme.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/diagnostics/presentation/screens/notification_diagnostics_screen.dart';
import 'package:rautrex_test/features/diagnostics/presentation/screens/parser_diagnostics_screen.dart';

import '../helpers/mock_sms_channel.dart';

void main() {
  setUp(setupMockPlatformChannels);
  tearDown(tearDownMockPlatformChannels);

  test(
      'NativeQueueService records queued notifications into NotificationDiagnostics before marking synced and persists masked entries',
      () async {
    final store = InMemoryDiagnosticsStore();
    final eventsOrder = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(kNativeQueueTestChannel, (call) async {
      eventsOrder.add(call.method);
      switch (call.method) {
        case 'getPendingSms':
          return const <Map<String, dynamic>>[];
        case 'getPendingNotifications':
          return <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 10,
              'package': NotificationParser.gpayPackage,
              'title': 'Paid ₹49.00',
              'text': 'Paid ₹49.00 to Chai Stall Ref 998877665544',
              'bigText': '',
              'timestamp': DateTime(2026, 12, 15, 10, 0).millisecondsSinceEpoch,
              'dedupe_key': 'gpay|10',
            },
            <String, dynamic>{
              'id': 11,
              'package': NotificationParser.paytmPackage,
              'title': 'Paytm Offer',
              'text': 'Earn ₹50 cashback voucher on order 123456',
              'bigText': '',
              'timestamp': DateTime(2026, 12, 15, 10, 5).millisecondsSinceEpoch,
              'dedupe_key': 'paytm|11',
            },
          ];
        case 'markNotificationsSynced':
          return 2;
        default:
          return null;
      }
    });

    final notifService = NotificationService(
      bindChannel: false,
      diagnosticsStore: store,
    );
    final repo = InMemoryTransactionRepository();

    final result = await NativeQueueService().syncNativeQueue(
      repository: repo,
      notificationService: notifService,
    );

    expect(result.notificationsFetched, 2);
    expect(result.notificationsInserted, 1);
    expect(eventsOrder, contains('markNotificationsSynced'));

    expect(notifService.diagnostics.totalCount, 2);
    expect(notifService.diagnostics.parsedCount, 1);
    expect(notifService.diagnostics.unparsedCount, 1);

    final records = notifService.diagnostics.records;
    expect(records.every((r) => r.source == 'queue'), isTrue);
    // Digits other than amounts must be masked in persisted records
    final savedRaw = await store.loadNotificationRecords();
    expect(savedRaw.length, 2);
    expect(
      savedRaw.any((m) => (m['maskedText'] as String).contains('998877665544')),
      isFalse,
    );

    // Fresh NotificationService simulating app restart / screen reopen loads persisted entries
    final reloadedService = NotificationService(
      bindChannel: false,
      diagnosticsStore: store,
    );
    await reloadedService.diagnostics.ensureLoaded();
    expect(reloadedService.diagnostics.totalCount, 2);
    expect(reloadedService.diagnostics.parsedCount, 1);
    expect(reloadedService.diagnostics.unparsedCount, 1);

    // Delete-my-data store wipe clears persisted diagnostics
    await store.clearAll();
    final afterWipeService = NotificationService(
      bindChannel: false,
      diagnosticsStore: store,
    );
    await afterWipeService.diagnostics.ensureLoaded();
    expect(afterWipeService.diagnostics.totalCount, 0);
  });

  testWidgets(
      'NotificationDiagnosticsScreen persists records across rebuild and renders at 320dp without overflow',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = InMemoryDiagnosticsStore();
    final svc1 = NotificationService(bindChannel: false, diagnosticsStore: store);
    svc1.diagnostics.record(
      packageName: NotificationParser.gpayPackage,
      title: 'Paid ₹49.00',
      text: 'Paid ₹49.00 to Chai Stall',
      timestamp: DateTime(2026, 12, 15, 11, 0),
      parsed: true,
      parsedSummary: 'DEBIT ₹49.00 • Chai Stall',
      source: 'queue',
    );
    svc1.diagnostics.record(
      packageName: NotificationParser.phonePePackage,
      title: 'PhonePe Notice',
      text: 'Cashback unlocked on 123456',
      timestamp: DateTime(2026, 12, 15, 11, 5),
      parsed: false,
      source: 'queue',
      reason: 'ignored_keyword',
    );

    // Rebuild screen with a new NotificationService backed by the same persisted store
    final svc2 = NotificationService(bindChannel: false, diagnosticsStore: store);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: NotificationDiagnosticsScreen(notificationService: svc2),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('QUEUE'), findsNWidgets(2));
    expect(find.text('ignored_keyword'), findsOneWidget);
    expect(find.textContaining('Recent Allowlisted Notifications (2)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ParserDiagnosticsScreen persists scan across rebuild, auto-scans on first open when empty, renders at 320dp without overflow, and filters Has amount',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = InMemoryDiagnosticsStore();
    int inboxQueries = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(kSmsTestChannel, (call) async {
      if (call.method == 'getInboxSms') {
        inboxQueries++;
        return <Map<String, dynamic>>[
          <String, dynamic>{
            'sender': 'VM-HDFCBK',
            'body': 'HDFC: Rs 500.00 debited mandate ref 998877665544 scheduled',
            'timestamp': DateTime(2026, 12, 15, 9, 0).millisecondsSinceEpoch,
          },
          <String, dynamic>{
            'sender': 'VM-HDFCBK',
            'body': 'HDFC OTP 445566 for card XX1234. Do not share.',
            'timestamp': DateTime(2026, 12, 15, 9, 5).millisecondsSinceEpoch,
          },
          <String, dynamic>{
            'sender': 'JD-SBIINB',
            'body': 'SBI: INR 100 bonus reward points available for A/c XX5678.',
            'timestamp': DateTime(2026, 12, 15, 9, 10).millisecondsSinceEpoch,
          },
        ];
      }
      return null;
    });

    final repo = InMemoryTransactionRepository();
    final sms1 = SmsService(diagnosticsStore: store);

    // 1. First open with no stored result -> auto-runs scan once
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: ParserDiagnosticsScreen(smsService: sms1, repository: repo),
      ),
    );
    await tester.pumpAndSettle();

    expect(inboxQueries, 1);
    expect(find.byKey(const Key('parser_diag_last_scanned')), findsOneWidget);
    expect(find.textContaining('Last scanned:'), findsOneWidget);
    expect(find.text('Last scanned: Never'), findsNothing);
    expect(sms1.diagnostics.lastScannedAt, isNotNull);
    expect(find.text('Unparsed Bank Messages (3)'), findsOneWidget);
    expect(find.text('Digits masked for privacy'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. Tap "Has amount" chip -> keeps only currency amount + debit/credit keyword msg
    await tester.tap(find.byKey(const Key('parser_diag_has_amount_chip')));
    await tester.pumpAndSettle();
    expect(find.text('Unparsed Bank Messages (1)'), findsOneWidget);
    expect(find.textContaining('debited mandate'), findsOneWidget);

    // Clear filter -> 3 again
    await tester.tap(find.byKey(const Key('parser_diag_has_amount_chip')));
    await tester.pumpAndSettle();
    expect(find.text('Unparsed Bank Messages (3)'), findsOneWidget);

    // 3. Reopen screen with a brand-new SmsService sharing store -> does NOT clear or re-scan
    final sms2 = SmsService(diagnosticsStore: store);
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('reopened_parser_diag'),
        theme: AppTheme.darkTheme,
        home: ParserDiagnosticsScreen(smsService: sms2, repository: repo),
      ),
    );
    await tester.pumpAndSettle();

    expect(inboxQueries, 1); // loaded persisted scan without re-scanning
    expect(find.text('Unparsed Bank Messages (3)'), findsOneWidget);
    expect(find.byKey(const Key('parser_diag_last_scanned')), findsOneWidget);
    expect(find.textContaining('Last scanned:'), findsOneWidget);
    expect(find.text('Last scanned: Never'), findsNothing);
    expect(
      sms2.diagnostics.lastScannedAt?.millisecondsSinceEpoch,
      sms1.diagnostics.lastScannedAt?.millisecondsSinceEpoch,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ParserDiagnosticsScreen renders 83 unparsed messages header next to Digits masked for privacy at 320dp without overflow',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = InMemoryDiagnosticsStore();
    final sms = SmsService(diagnosticsStore: store);
    sms.diagnostics.lastScannedAt = DateTime(2026, 12, 15, 12, 0);
    sms.diagnostics.totalScanned = 200;
    sms.diagnostics.bankSenderCount = 150;
    sms.diagnostics.parsedSuccessCount = 67;
    sms.diagnostics.unparsedBankCount = 83;
    for (int i = 0; i < 83; i++) {
      sms.diagnostics.unparsedBankMessages.add(
        UnparsedMessage(
          sender: 'VM-HDFCBK',
          maskedBody: 'Alert #$i Rs. 100.00 debited',
          timestamp: DateTime(2026, 12, 15, 12, 0),
          skipReason: 'rejected_keyword',
        ),
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: ParserDiagnosticsScreen(
          smsService: sms,
          repository: InMemoryTransactionRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unparsed Bank Messages (83)'), findsOneWidget);
    expect(find.text('Digits masked for privacy'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
