import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_theme.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_screen.dart';
import 'package:rautrex_test/features/permissions/data/balance_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/capture_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/presentation/screens/capture_coverage_screen.dart';
import 'package:rautrex_test/features/profile/presentation/screens/profile_screen.dart';

import '../helpers/mock_sms_channel.dart';

class _Phase7ESmsService extends SmsService {
  @override
  Future<SmsPermissionStatus> checkPermissions() async =>
      const SmsPermissionStatus(
        granted: true,
        readGranted: true,
        receiveGranted: true,
        permanentlyDenied: false,
      );

  @override
  Future<NotificationPermissionStatus> checkNotificationPermission() async =>
      const NotificationPermissionStatus(
        granted: true,
        permanentlyDenied: false,
      );
}

class _Phase7ENotificationService extends NotificationService {
  bool enabled;
  void Function(Transaction)? _liveCallback;

  _Phase7ENotificationService({this.enabled = true}) : super(bindChannel: false);

  @override
  Future<bool> isNotificationListenerEnabled() async => enabled;

  @override
  void startLiveListener(void Function(Transaction) onTransactionReceived) {
    _liveCallback = onTransactionReceived;
  }

  @override
  void stopLiveListener() {
    _liveCallback = null;
  }

  void simulateLivePayment(Transaction tx) {
    _liveCallback?.call(tx);
  }
}

Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(() {
    setupMockPlatformChannels(
      smsGranted: true,
      notificationGranted: true,
      notificationListenerEnabled: true,
    );
  });

  tearDown(tearDownMockPlatformChannels);

  testWidgets(
      'Home renders one aggregated Rs 450 untracked spend card, tapping explains reason, and Dismiss clears it',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime(2027, 1, 10, 18, 0);
    final repo = InMemoryTransactionRepository();
    await repo.insert(
      Transaction(
        id: 1,
        amount: 60000,
        direction: TransactionDirection.debit,
        merchant: 'Grocery',
        accountHint: 'XX1234',
        timestamp: DateTime(2027, 1, 10, 10, 0),
        rawText: 'masked',
        sourceType: TransactionSourceType.sms,
        captureSource: TransactionCaptureSource.receiver,
        balancePaise: 500000,
      ),
    );
    await repo.insert(
      Transaction(
        id: 2,
        amount: 70000,
        direction: TransactionDirection.debit,
        merchant: 'Fuel',
        accountHint: 'XX1234',
        timestamp: DateTime(2027, 1, 10, 14, 0),
        rawText: 'masked',
        sourceType: TransactionSourceType.sms,
        captureSource: TransactionCaptureSource.receiver,
        balancePaise: 385000, // Rs 450 missed
      ),
    );
    // Keep a notification row inside 7 days so listener health card stays quiet
    await repo.insert(
      Transaction(
        id: 3,
        amount: 1000,
        direction: TransactionDirection.debit,
        merchant: 'Mint',
        timestamp: DateTime(2027, 1, 9, 9, 0),
        rawText: 'Paid Rs 10',
        sourceType: TransactionSourceType.notification,
        captureSource: TransactionCaptureSource.receiver,
        sourceApp: NotificationParser.gpayPackage,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: repo,
          smsService: _Phase7ESmsService(),
          notificationService: _Phase7ENotificationService(),
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true, lastStep: 5),
          consentService: InMemoryConsentService(accepted: true),
          balanceGapStore: InMemoryBalanceGapStore(),
          nowProvider: () => now,
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('home_balance_gap_card')), findsOneWidget);
    expect(find.textContaining('Rs 450 untracked spend'), findsOneWidget);
    expect(find.textContaining('(XX1234)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('home_balance_gap_card_tap')));
    await _pumpFrames(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('home_balance_gap_explanation_dialog')),
      findsOneWidget,
    );
    expect(find.textContaining('bank skipped the SMS'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('home_balance_gap_dialog_dismiss_button')),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('home_balance_gap_card')), findsNothing);
  });

  testWidgets(
      'Listener health: no timestamp gives no card, 8-day-old timestamp shows 7-day card, fresh deduped notification clears it, disabled shows other card',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime(2027, 1, 20, 10, 0);
    final repo = InMemoryTransactionRepository();
    await repo.insert(
      Transaction(
        id: 1,
        amount: 60000,
        direction: TransactionDirection.debit,
        merchant: 'Grocery',
        accountHint: 'XX1234',
        timestamp: now.subtract(const Duration(days: 1)),
        rawText: 'masked',
        sourceType: TransactionSourceType.sms,
        captureSource: TransactionCaptureSource.receiver,
      ),
    );

    // 1. Fresh install / upgrade with NO timestamp -> no card, seeds timestamp
    final freshPromptStore = InMemoryPromptStateStore();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          key: const ValueKey('home_no_ts'),
          repository: repo,
          smsService: _Phase7ESmsService(),
          notificationService: _Phase7ENotificationService(enabled: true),
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true, lastStep: 5),
          consentService: InMemoryConsentService(accepted: true),
          promptStateStore: freshPromptStore,
          nowProvider: () => now,
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('home_listener_disabled_card')), findsNothing);
    expect(freshPromptStore.lastPaymentNotificationSeenAt, now);

    // 2. Timestamp 8 days old + recent SMS -> shows 7-day silence card (wraps cleanly)
    final stalePromptStore = InMemoryPromptStateStore(
      lastPaymentNotificationSeenAt: now.subtract(const Duration(days: 8)),
    );
    final notifSvc = _Phase7ENotificationService(enabled: true);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          key: const ValueKey('home_stale_ts'),
          repository: repo,
          smsService: _Phase7ESmsService(),
          notificationService: notifSvc,
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true, lastStep: 5),
          consentService: InMemoryConsentService(accepted: true),
          promptStateStore: stalePromptStore,
          nowProvider: () => now,
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('home_listener_disabled_card')), findsOneWidget);
    expect(
      find.text('No payment app notifications seen in 7 days — check access.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // 3. Fresh notification (even when amount/time merges & dedupes with SMS) clears card
    notifSvc.simulateLivePayment(
      Transaction(
        amount: 60000,
        direction: TransactionDirection.debit,
        merchant: 'Grocery',
        timestamp: now.subtract(const Duration(days: 1)).add(const Duration(seconds: 20)),
        rawText: 'Paid Rs 600',
        sourceType: TransactionSourceType.notification,
        captureSource: TransactionCaptureSource.receiver,
        sourceApp: NotificationParser.gpayPackage,
        notificationKey: 'gpay|600|deduped',
      ),
    );
    await _pumpFrames(tester);

    expect(stalePromptStore.lastPaymentNotificationSeenAt, now);
    expect(find.byKey(const Key('home_listener_disabled_card')), findsNothing);

    // 4. Listener disabled -> shows the existing listener-disabled card (not 7-day text)
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          key: const ValueKey('home_listener_off'),
          repository: repo,
          smsService: _Phase7ESmsService(),
          notificationService: _Phase7ENotificationService(enabled: false),
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true, lastStep: 5),
          consentService: InMemoryConsentService(accepted: true),
          promptStateStore: InMemoryPromptStateStore(
            lastPaymentNotificationSeenAt: now.subtract(const Duration(days: 8)),
          ),
          nowProvider: () => now,
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('home_listener_disabled_card')), findsOneWidget);
    expect(
      find.text('Payment app access is off — small payments under ₹500 may be missed.'),
      findsOneWidget,
    );
  });

  testWidgets(
      'Profile > Help > Capture coverage opens and displays Total and per-bank rows at 320dp',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = InMemoryTransactionRepository();
    final now = DateTime.now();
    await repo.insert(
      Transaction(
        id: 1,
        amount: 90000,
        direction: TransactionDirection.debit,
        merchant: 'Big Bazaar',
        accountHint: 'XX1234',
        sender: 'VM-HDFCBK',
        timestamp: now.subtract(const Duration(days: 1)),
        rawText: 'masked',
        sourceType: TransactionSourceType.sms,
      ),
    );
    await repo.insert(
      Transaction(
        id: 2,
        amount: 12000,
        direction: TransactionDirection.debit,
        merchant: 'Tea',
        timestamp: now.subtract(const Duration(days: 2)),
        rawText: 'Paid Rs 120',
        sourceType: TransactionSourceType.notification,
        sourceApp: NotificationParser.gpayPackage,
      ),
    );
    final profileRepo = InMemoryProfileRepository(
      initialAccounts: const [
        UserAccount(id: 1, bankName: 'HDFC Bank', suffix: '1234'),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: ProfileScreen(
          profileRepository: profileRepo,
          transactionRepository: repo,
          smsService: _Phase7ESmsService(),
          notificationService: _Phase7ENotificationService(),
          appLockService: InMemoryAppLockService(),
          consentService: InMemoryConsentService(accepted: true),
        ),
      ),
    );
    await _pumpFrames(tester);

    final coverageTile = find.byKey(const Key('profile_help_coverage_tile'));
    await tester.scrollUntilVisible(
      coverageTile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(coverageTile);
    await _pumpFrames(tester);

    expect(find.byType(CaptureCoverageScreen), findsOneWidget);
    expect(find.byKey(const Key('capture_coverage_total_card')), findsOneWidget);
    expect(find.text('HDFC Bank (XX1234)'), findsOneWidget);
    expect(find.text('50% notif-only'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
