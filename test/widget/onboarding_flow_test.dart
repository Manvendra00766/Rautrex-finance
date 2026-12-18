import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_theme.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_notification_channel.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/budget/presentation/widgets/budget_editor_sheet.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_screen.dart';
import 'package:rautrex_test/features/permissions/data/balance_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/capture_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/background_reliability_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/onboarding_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/permissions_status_screen.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/presentation/screens/profile_screen.dart';

import '../helpers/mock_sms_channel.dart';

class _ConfigurableSmsService extends SmsService {
  bool smsGranted;
  bool smsPermanentlyDenied;
  bool declineSmsOnRequest;
  bool notifGranted;
  bool notifPermanentlyDenied;
  String manufacturer;

  int requestSmsCalls = 0;
  int requestNotifCalls = 0;
  int openAppSettingsCalls = 0;
  int openBatterySettingsCalls = 0;
  int openOemBackgroundCalls = 0;

  _ConfigurableSmsService({
    this.smsGranted = false,
    this.smsPermanentlyDenied = false,
    this.declineSmsOnRequest = false,
    this.notifGranted = false,
    this.notifPermanentlyDenied = false,
    this.manufacturer = 'Xiaomi',
  });

  @override
  Future<SmsPermissionStatus> checkPermissions() async {
    return SmsPermissionStatus(
      granted: smsGranted,
      readGranted: smsGranted,
      receiveGranted: smsGranted,
      permanentlyDenied: smsPermanentlyDenied,
    );
  }

  @override
  Future<bool> requestPermissions() async {
    requestSmsCalls++;
    if (smsPermanentlyDenied || declineSmsOnRequest) {
      return false;
    }
    smsGranted = true;
    return true;
  }

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCalls++;
    return true;
  }

  @override
  Future<NotificationPermissionStatus> checkNotificationPermission() async {
    return NotificationPermissionStatus(
      granted: notifGranted,
      permanentlyDenied: notifPermanentlyDenied,
    );
  }

  @override
  Future<bool> requestNotificationPermission() async {
    requestNotifCalls++;
    if (notifPermanentlyDenied) {
      return false;
    }
    notifGranted = true;
    return true;
  }

  @override
  Future<bool> openBatteryOptimizationSettings() async {
    openBatterySettingsCalls++;
    return true;
  }

  @override
  Future<bool> openOemBackgroundSettings() async {
    openOemBackgroundCalls++;
    return true;
  }

  @override
  Future<String> getDeviceManufacturer() async => manufacturer;

  @override
  Future<BackfillResult> runBackfill({
    int days = 180,
    int? sinceTimestamp,
    required TransactionRepository repository,
    bool updateDiagnostics = true,
    ConsentService? consentService,
  }) async {
    return const BackfillResult(
      totalScanned: 0,
      bankMessages: 0,
      insertedCount: 0,
      duplicateCount: 0,
      unparsedCount: 0,
    );
  }
}

class _ConfigurableNotificationService extends NotificationService {
  bool listenerEnabled;
  bool grantOnOpen;
  int openListenerSettingsCalls = 0;

  _ConfigurableNotificationService({
    this.listenerEnabled = false,
    this.grantOnOpen = false,
  }) : super(bindChannel: false);

  @override
  Future<bool> isNotificationListenerEnabled() async => listenerEnabled;

  @override
  Future<bool> openNotificationListenerSettings() async {
    openListenerSettingsCalls++;
    if (grantOnOpen) {
      listenerEnabled = true;
    }
    return true;
  }

  @override
  Future<void> syncCaptureSettingToNative() async {}
}

Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  setUp(setupMockPlatformChannels);
  tearDown(tearDownMockPlatformChannels);

  testWidgets(
      '5-step onboarding enforces SMS and required Payment App Access (no skip), soft-gates notifications, and runs backfill on Done',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final smsService = _ConfigurableSmsService(
      notifPermanentlyDenied: true,
      manufacturer: 'Xiaomi',
    );
    final notificationService =
        _ConfigurableNotificationService(grantOnOpen: true);
    final onboardingService = InMemoryOnboardingService();
    final consentService = InMemoryConsentService();
    int backfillCalls = 0;
    bool finished = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        home: OnboardingScreen(
          smsService: smsService,
          notificationService: notificationService,
          onboardingService: onboardingService,
          consentService: consentService,
          onRunInitialBackfill: () async {
            backfillCalls++;
            return const BackfillResult(
              totalScanned: 42,
              bankMessages: 5,
              insertedCount: 4,
              duplicateCount: 1,
              unparsedCount: 0,
            );
          },
          onFinished: () => finished = true,
        ),
      ),
    );
    await _pumpFrames(tester);

    // 1/6 Consent & 18+ gate
    expect(find.text('1/6'), findsOneWidget);
    expect(find.text('Privacy & Consent'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('consent_age_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('consent_age_checkbox')));
    await _pumpFrames(tester);
    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pumpFrames(tester);
    expect(await consentService.hasValidConsent(), isTrue);

    // 2/6 Welcome
    expect(find.text('2/6'), findsOneWidget);
    expect(find.text('Welcome to Rautrex'), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pumpFrames(tester);

    // 3/6 SMS Permission: no Skip button + updated copy
    expect(find.text('3/6'), findsOneWidget);
    expect(find.text('SMS Permission'), findsOneWidget);
    expect(
      find.text('Reads bank messages for payments above Rs 500.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('onboarding_skip_button')), findsNothing);

    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pumpFrames(tester);
    expect(smsService.requestSmsCalls, 1);

    // 4/6 Payment App Access (Step C): Required + updated copy + Restricted Settings + no Skip
    expect(find.text('4/6'), findsOneWidget);
    expect(find.text('Payment App Access'), findsOneWidget);
    expect(find.text('Required'), findsOneWidget);
    expect(
      find.text('Catches small payments your bank no longer sends SMS for.'),
      findsOneWidget,
    );
    expect(find.textContaining('Allow restricted settings'), findsOneWidget);
    expect(find.byKey(const Key('onboarding_skip_button')), findsNothing);
    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pumpFrames(tester);
    expect(notificationService.openListenerSettingsCalls, 1);

    // 5/6 App Notifications (Step D): denied still advances cleanly (soft gate)
    expect(find.text('5/6'), findsOneWidget);
    expect(find.text('App Notifications'), findsOneWidget);
    expect(find.text('Used only for budget alerts.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pumpFrames(tester);
    expect(smsService.requestNotifCalls, 1);

    // 6/6 Setup Summary + 180-day backfill trigger
    expect(find.text('6/6'), findsOneWidget);
    expect(find.text('Setup Summary'), findsOneWidget);
    expect(backfillCalls, 1);
    expect(find.text('180-Day Import Complete'), findsOneWidget);
    expect(
      find.text('Scanned 42 messages · Imported 4 transactions.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pumpFrames(tester);
    expect(finished, isTrue);
    expect(await onboardingService.isCompleted(), isTrue);
  });

  testWidgets(
      'Onboarding Step C shows full-screen blocker when notification access is not granted and unblocks once enabled',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final smsService = _ConfigurableSmsService(smsGranted: true);
    final notificationService =
        _ConfigurableNotificationService(listenerEnabled: false);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: OnboardingScreen(
          smsService: smsService,
          notificationService: notificationService,
          onboardingService: InMemoryOnboardingService(),
          initialStep: 3,
          onFinished: () {},
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('onboarding_skip_button')), findsNothing);
    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pumpFrames(tester);

    expect(
      find.byKey(const Key('listener_required_blocker_screen')),
      findsOneWidget,
    );
    expect(find.text('Rautrex needs payment app access'), findsOneWidget);

    notificationService.grantOnOpen = true;
    await tester.tap(find.byKey(const Key('listener_blocker_allow_button')));
    await _pumpFrames(tester);

    expect(
      find.byKey(const Key('listener_required_blocker_screen')),
      findsNothing,
    );
    expect(find.text('5/6'), findsOneWidget);
  });

  testWidgets(
      'Declining SMS shows full-screen blocker with Allow, and permanently denied shows Open app settings',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final smsService = _ConfigurableSmsService(
      smsGranted: false,
      smsPermanentlyDenied: false,
      declineSmsOnRequest: true,
    );
    final notificationService = _ConfigurableNotificationService();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: OnboardingScreen(
          smsService: smsService,
          notificationService: notificationService,
          onboardingService: InMemoryOnboardingService(),
          initialStep: 2,
          onFinished: () {},
        ),
      ),
    );
    await _pumpFrames(tester);

    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pumpFrames(tester);

    expect(find.byKey(const Key('sms_required_blocker_screen')), findsOneWidget);
    expect(find.text('Rautrex needs SMS to track payments'), findsOneWidget);
    expect(find.text('Allow'), findsOneWidget);

    // Permanently denied switches button to Open app settings
    smsService.smsPermanentlyDenied = true;
    await tester.tap(find.byKey(const Key('sms_blocker_action_button')));
    await _pumpFrames(tester);
    expect(find.text('Open app settings'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sms_blocker_action_button')));
    await _pumpFrames(tester);
    expect(smsService.openAppSettingsCalls, 1);

    // Granting via Allow advances cleanly to Step 3 (Payment App Access)
    smsService.smsPermanentlyDenied = false;
    smsService.declineSmsOnRequest = false;
    smsService.smsGranted = true;
    await tester.tap(find.byKey(const Key('sms_blocker_action_button')));
    await _pumpFrames(tester);

    expect(find.byKey(const Key('sms_required_blocker_screen')), findsNothing);
    expect(find.text('4/6'), findsOneWidget);
  });

  testWidgets(
      'Onboarding Step C disables Skip when listenerRequiredOverride is true',
      (WidgetTester tester) async {
    final smsService = _ConfigurableSmsService(smsGranted: true);
    final notificationService = _ConfigurableNotificationService();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: OnboardingScreen(
          smsService: smsService,
          notificationService: notificationService,
          onboardingService: InMemoryOnboardingService(),
          initialStep: 3,
          listenerRequiredOverride: true,
          onFinished: () {},
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.text('Required'), findsOneWidget);
    expect(find.byKey(const Key('onboarding_skip_button')), findsNothing);
    expect(find.byKey(const Key('onboarding_continue_button')), findsNothing);
  });

  testWidgets(
      'HomeScreen shows Onboarding on first launch and skips it once onboarding_completed is true',
      (WidgetTester tester) async {
    final smsService = _ConfigurableSmsService(
      smsGranted: true,
      notifGranted: true,
    );
    final notificationService =
        _ConfigurableNotificationService(listenerEnabled: true);

    final incompleteOnboarding = InMemoryOnboardingService(completed: false);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          key: const ValueKey('home_incomplete'),
          repository: InMemoryTransactionRepository(),
          smsService: smsService,
          notificationService: notificationService,
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: incompleteOnboarding,
        ),
      ),
    );
    await _pumpFrames(tester);
    expect(find.text('Privacy & Consent'), findsOneWidget);

    final completedOnboarding = InMemoryOnboardingService(completed: true);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          key: const ValueKey('home_completed'),
          repository: InMemoryTransactionRepository(),
          smsService: smsService,
          notificationService: notificationService,
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: completedOnboarding,
          consentService: InMemoryConsentService(accepted: true),
        ),
      ),
    );
    await _pumpFrames(tester);
    expect(find.text('Privacy & Consent'), findsNothing);
    expect(find.text('Welcome to Rautrex'), findsNothing);
    expect(find.byKey(const Key('home_permission_banner')), findsNothing);
    expect(find.byKey(const Key('home_listener_suggestion_card')), findsNothing);
  });

  testWidgets(
      'With flag=false, skipped listener shows dismissible Home card at most once every 14 days and no banner',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var now = DateTime(2026, 12, 1, 10, 0);
    final smsService = _ConfigurableSmsService(smsGranted: true, notifGranted: false);
    final notificationService =
        _ConfigurableNotificationService(listenerEnabled: false);
    final promptStateStore = InMemoryPromptStateStore();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: InMemoryTransactionRepository(),
          smsService: smsService,
          notificationService: notificationService,
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true),
          promptStateStore: promptStateStore,
          listenerRequiredOverride: false,
          nowProvider: () => now,
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('home_permission_banner')), findsNothing);
    expect(
      find.byKey(const Key('home_listener_suggestion_card')),
      findsOneWidget,
    );

    // Dismiss card -> hidden and suppressed for 14 days
    await tester.tap(find.byKey(const Key('home_listener_card_dismiss')));
    await _pumpFrames(tester);
    expect(
      find.byKey(const Key('home_listener_suggestion_card')),
      findsNothing,
    );

    now = now.add(const Duration(days: 13));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpFrames(tester);
    expect(
      find.byKey(const Key('home_listener_suggestion_card')),
      findsNothing,
    );

    // Day 14 -> re-shown once
    now = now.add(const Duration(days: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpFrames(tester);
    expect(
      find.byKey(const Key('home_listener_suggestion_card')),
      findsOneWidget,
    );
  });

  testWidgets(
      'With listener required (default), revoking listener shows persistent Home card with Settings button',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final smsService = _ConfigurableSmsService(smsGranted: true, notifGranted: true);
    final notificationService =
        _ConfigurableNotificationService(listenerEnabled: true);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: InMemoryTransactionRepository(),
          smsService: smsService,
          notificationService: notificationService,
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true),
        ),
      ),
    );
    await _pumpFrames(tester);
    expect(find.byKey(const Key('home_listener_disabled_card')), findsNothing);

    notificationService.listenerEnabled = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpFrames(tester);

    expect(
      find.byKey(const Key('home_listener_disabled_card')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('home_listener_open_settings_button')),
      findsOneWidget,
    );

    notificationService.grantOnOpen = true;
    await tester.tap(find.byKey(const Key('home_listener_open_settings_button')));
    await _pumpFrames(tester);
    expect(notificationService.openListenerSettingsCalls, 1);
    expect(find.byKey(const Key('home_listener_disabled_card')), findsNothing);
  });

  testWidgets(
      'HomeScreen enforces SMS required full-screen blocker when enforceSmsGate is true and SMS is denied',
      (WidgetTester tester) async {
    final smsService = _ConfigurableSmsService(smsGranted: false);
    final notificationService =
        _ConfigurableNotificationService(listenerEnabled: true);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: InMemoryTransactionRepository(),
          smsService: smsService,
          notificationService: notificationService,
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true),
          enforceSmsGate: true,
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('sms_required_blocker_screen')), findsOneWidget);
    expect(find.text('Rautrex needs SMS to track payments'), findsOneWidget);
  });

  testWidgets(
      'Capture gap card shows on resume when backfill is newer than live capture, links to Help guide, and honors 7-day cap',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var now = DateTime(2026, 12, 10, 10, 0);
    final repo = InMemoryTransactionRepository();
    await repo.insert(
      Transaction(
        amount: 5000,
        direction: TransactionDirection.debit,
        merchant: 'Live Cafe',
        timestamp: DateTime(2026, 12, 10, 8, 0),
        rawText: 'Rs.50 debited via UPI Ref No 111122223333',
        sourceType: TransactionSourceType.sms,
        captureSource: TransactionCaptureSource.receiver,
      ),
    );
    await repo.insert(
      Transaction(
        amount: 7500,
        direction: TransactionDirection.debit,
        merchant: 'Late Shop',
        timestamp: DateTime(2026, 12, 10, 9, 0),
        rawText: 'Rs.75 debited via UPI Ref No 444455556666',
        sourceType: TransactionSourceType.sms,
        captureSource: TransactionCaptureSource.backfill,
      ),
    );

    final smsService = _ConfigurableSmsService(
      smsGranted: true,
      notifGranted: true,
      manufacturer: 'Xiaomi',
    );
    final notificationService =
        _ConfigurableNotificationService(listenerEnabled: true);
    final promptStateStore = InMemoryPromptStateStore();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: repo,
          smsService: smsService,
          notificationService: notificationService,
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true),
          promptStateStore: promptStateStore,
          nowProvider: () => now,
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('home_capture_gap_card')), findsOneWidget);
    expect(
      find.text('Some payments were captured late. Improve background reliability'),
      findsOneWidget,
    );

    // Open instructions-only guide
    await tester.tap(find.byKey(const Key('home_capture_gap_card_action')));
    await _pumpFrames(tester);
    expect(find.byType(BackgroundReliabilityScreen), findsOneWidget);
    expect(find.text('Xiaomi / Redmi / Poco'), findsOneWidget);
    await tester.pageBack();
    await _pumpFrames(tester);

    // Dismiss card -> hidden even after 7 days unless a new gap occurs
    await tester.tap(find.byKey(const Key('home_capture_gap_card_dismiss')));
    await _pumpFrames(tester);
    expect(find.byKey(const Key('home_capture_gap_card')), findsNothing);

    now = now.add(const Duration(days: 8));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpFrames(tester);
    expect(find.byKey(const Key('home_capture_gap_card')), findsNothing);

    // New gap detected after 7 days -> re-shows
    await repo.insert(
      Transaction(
        amount: 9900,
        direction: TransactionDirection.debit,
        merchant: 'Newer Late Shop',
        timestamp: DateTime(2026, 12, 18, 9, 0),
        rawText: 'Rs.99 debited via UPI Ref No 777788889999',
        sourceType: TransactionSourceType.sms,
        captureSource: TransactionCaptureSource.backfill,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpFrames(tester);
    expect(find.byKey(const Key('home_capture_gap_card')), findsOneWidget);
  });

  testWidgets(
      'Profile > Permissions & data sources can re-run 5-step setup wizard and Help > Improve background reliability opens guide',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final smsService = _ConfigurableSmsService(
      smsGranted: true,
      notifGranted: true,
    );
    final notificationService =
        _ConfigurableNotificationService(listenerEnabled: true);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: InMemoryTransactionRepository(),
          smsService: smsService,
          notificationService: notificationService,
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true),
        ),
      ),
    );
    await _pumpFrames(tester);

    await tester.tap(find.byTooltip('Profile'));
    await _pumpFrames(tester);

    final profileScrollable = find.descendant(
      of: find.byType(ProfileScreen),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('profile_help_reliability_tile')),
      200,
      scrollable: profileScrollable,
    );
    await _pumpFrames(tester);
    await tester.tap(find.byKey(const Key('profile_help_reliability_tile')));
    await _pumpFrames(tester);
    expect(find.byType(BackgroundReliabilityScreen), findsOneWidget);
    await tester.pageBack();
    await _pumpFrames(tester);

    await tester.scrollUntilVisible(
      find.text('Permissions & data sources'),
      -200,
      scrollable: profileScrollable,
    );
    await _pumpFrames(tester);
    await tester.tap(find.text('Permissions & data sources'));
    await _pumpFrames(tester);
    expect(find.byType(SilverShimmer), findsNothing);

    await tester.scrollUntilVisible(
      find.byKey(const Key('permissions_rerun_setup_button')),
      200,
      scrollable: find.descendant(
        of: find.byType(PermissionsStatusScreen),
        matching: find.byType(Scrollable),
      ),
    );
    await _pumpFrames(tester);
    await tester.tap(find.byKey(const Key('permissions_rerun_setup_button')));
    await _pumpFrames(tester);
    expect(find.text('Welcome to Rautrex'), findsOneWidget);
    expect(find.text('2/6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Budget settings shows off note and Open app settings link when POST_NOTIFICATIONS is denied',
      (WidgetTester tester) async {
    final smsService = _ConfigurableSmsService(notifGranted: false);
    final repo = InMemoryBudgetRepository(
      transactionRepository: InMemoryTransactionRepository(),
      profileRepository: InMemoryProfileRepository(),
      notificationChannel: const BudgetNotificationChannel(enabled: false),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: BudgetEditorSheet(
            budgetRepository: repo,
            smsService: smsService,
          ),
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(
      find.text('Budget alerts are off because app notifications are disabled.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('budget_open_app_settings_button')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('budget_open_app_settings_button')));
    await _pumpFrames(tester);
    expect(smsService.openAppSettingsCalls, 1);
  });

  testWidgets(
      'OnboardingScreen, BackgroundReliabilityScreen, and Home cards render cleanly at 320dp in light and dark themes',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final brightness in [Brightness.light, Brightness.dark]) {
      final theme = brightness == Brightness.light
          ? AppTheme.lightTheme
          : AppTheme.darkTheme;
      final smsService = _ConfigurableSmsService(
        smsGranted: true,
        manufacturer: 'Samsung',
      );
      final notificationService = _ConfigurableNotificationService();

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: OnboardingScreen(
            smsService: smsService,
            notificationService: notificationService,
            onboardingService: InMemoryOnboardingService(),
            initialStep: 3, // Payment App Access (Step C)
            onFinished: () {},
          ),
        ),
      );
      await _pumpFrames(tester);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: BackgroundReliabilityScreen(smsService: smsService),
        ),
      );
      await _pumpFrames(tester);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: HomeScreen(
            repository: InMemoryTransactionRepository(),
            smsService: smsService,
            notificationService: notificationService,
            profileRepository: InMemoryProfileRepository(),
            appLockService: InMemoryAppLockService(),
            onboardingService: InMemoryOnboardingService(completed: true),
          ),
        ),
      );
      await _pumpFrames(tester);
      expect(
        find.byKey(const Key('home_listener_disabled_card')),
        findsOneWidget,
      );
    }
  });

  testWidgets(
      'Missed-payment card renders on Home, Add payment opens prefilled form and saves, and Dismiss hides card',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime(2026, 12, 15, 16, 0);
    final repo = InMemoryTransactionRepository();
    await repo.insert(
      Transaction(
        id: 1,
        amount: 60000,
        direction: TransactionDirection.debit,
        merchant: 'Grocery',
        accountHint: 'XX1234',
        timestamp: DateTime(2026, 12, 15, 10, 0),
        rawText: 'A/c XX1234 debited Rs.600.00. Avl Bal INR 5000.00',
        sourceType: TransactionSourceType.sms,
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
        timestamp: DateTime(2026, 12, 15, 14, 0),
        rawText: 'A/c XX1234 debited Rs.700.00. Avl Bal INR 4180.00',
        sourceType: TransactionSourceType.sms,
        balancePaise: 418000,
      ),
    );

    final smsService = _ConfigurableSmsService(smsGranted: true, notifGranted: true);
    final notificationService =
        _ConfigurableNotificationService(listenerEnabled: true);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: repo,
          smsService: smsService,
          notificationService: notificationService,
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: InMemoryOnboardingService(completed: true),
          balanceGapStore: InMemoryBalanceGapStore(),
          nowProvider: () => now,
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byKey(const Key('home_balance_gap_card')), findsOneWidget);
    expect(
      find.text(
        'Rs 120 untracked spend between 15 Dec 10:00 AM and 15 Dec 2:00 PM (XX1234)',
      ),
      findsOneWidget,
    );

    // Tapping the card explains the likely reason and offers Dismiss
    await tester.tap(find.byKey(const Key('home_balance_gap_card_tap')));
    await _pumpFrames(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('home_balance_gap_explanation_dialog')),
      findsOneWidget,
    );
    expect(find.textContaining('bank skipped the SMS'), findsOneWidget);
    expect(find.textContaining('Balance dropped'), findsOneWidget);
    expect(
      find.textContaining('Could also be a bank charge or auto-debit'),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('home_balance_gap_explanation_dialog')),
        matching: find.text('Add payment'),
      ),
    );
    await _pumpFrames(tester);
    await _pumpFrames(tester);

    expect(find.byKey(const Key('manual_tx_amount_field')), findsOneWidget);
    final amountField = tester.widget<TextField>(
      find.byKey(const Key('manual_tx_amount_field')),
    );
    expect(amountField.controller?.text, '120');

    await tester.enterText(
      find.byKey(const Key('manual_tx_merchant_field')),
      'Chai Stall',
    );
    await tester.tap(find.byKey(const Key('manual_tx_save_button')));
    await _pumpFrames(tester);

    expect(await repo.count(), 3);
    expect(find.byKey(const Key('home_balance_gap_card')), findsNothing);
  });

  testWidgets(
      'BackgroundReliabilityScreen shows Xiaomi/OnePlus/generic guidance and opens battery settings without exemption permission',
      (WidgetTester tester) async {
    for (final entry in [
      ('Xiaomi', 'Xiaomi / Redmi / Poco'),
      ('OnePlus', 'Oppo / Realme / OnePlus'),
      ('Google', 'Android'),
    ]) {
      final smsService = _ConfigurableSmsService(manufacturer: entry.$1);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: BackgroundReliabilityScreen(
            key: ValueKey(entry.$1),
            smsService: smsService,
          ),
        ),
      );
      await _pumpFrames(tester);

      expect(find.text(entry.$2), findsOneWidget);
      final batteryBtn =
          find.byKey(const Key('reliability_open_battery_settings_button'));
      await tester.scrollUntilVisible(batteryBtn, 150);
      await tester.ensureVisible(batteryBtn);
      await tester.pumpAndSettle();
      await tester.tap(batteryBtn);
      await _pumpFrames(tester);
      expect(smsService.openBatterySettingsCalls, 1);
    }
  });
}
