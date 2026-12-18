import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_theme.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_screen.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/privacy_consent_screen.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/presentation/screens/privacy_policy_screen.dart';

import '../helpers/mock_sms_channel.dart';

class _TestSmsService extends SmsService {
  int openAppSettingsCalls = 0;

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

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCalls++;
    return true;
  }
}

class _TestNotificationService extends NotificationService {
  _TestNotificationService() : super(bindChannel: false);

  @override
  Future<bool> isNotificationListenerEnabled() async => true;
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    setupMockPlatformChannels(
      smsGranted: true,
      notificationGranted: true,
      notificationListenerEnabled: true,
    );
  });

  tearDown(tearDownMockPlatformChannels);

  testWidgets(
      'Consent screen keeps Agree disabled until 18+ checkbox is checked, handles Decline, and opens bundled policy',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final consentService = InMemoryConsentService(accepted: false);
    bool agreed = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: PrivacyConsentScreen(
          consentService: consentService,
          onAgreed: () => agreed = true,
        ),
      ),
    );
    await _pump(tester);

    // Button disabled until 18+ box is ticked
    final primaryBtn = tester.widget<FilledButton>(
      find.byKey(const Key('onboarding_primary_button')),
    );
    expect(primaryBtn.onPressed, isNull);
    expect(agreed, isFalse);

    // Open bundled Privacy Policy screen
    await tester.ensureVisible(
      find.byKey(const Key('consent_read_policy_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('consent_read_policy_button')));
    await _pump(tester);
    expect(find.byType(PrivacyPolicyScreen), findsOneWidget);
    expect(find.textContaining(kSupportEmail), findsWidgets);
    await tester.scrollUntilVisible(
      find.textContaining(kGrievanceOfficer),
      200,
      scrollable: find
          .descendant(
            of: find.byType(PrivacyPolicyScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining(kGrievanceOfficer), findsOneWidget);
    await tester.pageBack();
    await _pump(tester);

    // Decline leads to declined explanation view & Review returns
    await tester.ensureVisible(find.byKey(const Key('consent_decline_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('consent_decline_button')));
    await _pump(tester);
    expect(find.byKey(const Key('consent_declined_view')), findsOneWidget);
    expect(find.text('Consent required'), findsOneWidget);

    await tester.tap(find.byKey(const Key('consent_review_button')));
    await _pump(tester);
    expect(find.byKey(const Key('consent_step_view')), findsOneWidget);

    // Tick 18+ box -> Agree becomes enabled & saves consent
    await tester.ensureVisible(find.byKey(const Key('consent_age_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('consent_age_checkbox')));
    await _pump(tester);
    final enabledBtn = tester.widget<FilledButton>(
      find.byKey(const Key('onboarding_primary_button')),
    );
    expect(enabledBtn.onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pump(tester);
    expect(agreed, isTrue);
    expect(await consentService.hasValidConsent(), isTrue);
  });

  testWidgets(
      'Existing install without consent prompts consent before Home while preserving existing data',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = InMemoryTransactionRepository();
    await repo.insert(
      Transaction(
        amount: 45000,
        direction: TransactionDirection.debit,
        merchant: 'Existing Merchant',
        timestamp: DateTime(2026, 12, 16, 9, 0),
        rawText: 'masked existing sms',
        sourceType: TransactionSourceType.sms,
      ),
    );

    final consentService = InMemoryConsentService(accepted: false);
    final onboardingService = InMemoryOnboardingService(completed: true, lastStep: 5);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: repo,
          smsService: _TestSmsService(),
          notificationService: _TestNotificationService(),
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: onboardingService,
          consentService: consentService,
        ),
      ),
    );
    await _pump(tester);

    // Shows consent gate first, not Home
    expect(find.byType(PrivacyConsentScreen), findsOneWidget);
    expect(find.byTooltip('Profile'), findsNothing);
    // Data still preserved
    expect(await repo.count(), 1);

    // Tick 18+ and agree -> transitions straight to Home with existing row intact
    await tester.ensureVisible(find.byKey(const Key('consent_age_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('consent_age_checkbox')));
    await _pump(tester);
    await tester.tap(find.byKey(const Key('onboarding_primary_button')));
    await _pump(tester);

    expect(find.byType(PrivacyConsentScreen), findsNothing);
    expect(find.byTooltip('Profile'), findsOneWidget);
    expect(await repo.count(), 1);
  });

  testWidgets(
      'Profile > Privacy & Data withdraw shows capture-stopped notice + Settings link, and Delete all my data wipes & returns to consent onboarding',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = InMemoryTransactionRepository();
    await repo.insert(
      Transaction(
        amount: 25000,
        direction: TransactionDirection.debit,
        merchant: 'Coffee House',
        timestamp: DateTime(2026, 12, 16, 11, 0),
        rawText: 'masked',
        sourceType: TransactionSourceType.sms,
      ),
    );
    final smsService = _TestSmsService();
    final consentService = InMemoryConsentService(accepted: true);
    final onboardingService = InMemoryOnboardingService(completed: true, lastStep: 5);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: repo,
          smsService: smsService,
          notificationService: _TestNotificationService(),
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
          onboardingService: onboardingService,
          consentService: consentService,
        ),
      ),
    );
    await _pump(tester);

    // Open Profile -> Privacy & Data
    await tester.tap(find.byTooltip('Profile'));
    await _pump(tester);

    final profileScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.byKey(const Key('profile_privacy_data_tile')),
      200,
      scrollable: profileScroll,
    );
    await _pump(tester);
    await tester.tap(find.byKey(const Key('profile_privacy_data_tile')));
    await _pump(tester);

    expect(find.text('Consent active'), findsOneWidget);

    // Withdraw consent
    await tester.ensureVisible(
      find.byKey(const Key('privacy_data_withdraw_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('privacy_data_withdraw_button')));
    await _pump(tester);
    await tester.tap(find.byKey(const Key('privacy_data_confirm_withdraw_button')));
    await _pump(tester);

    expect(await consentService.hasValidConsent(), isFalse);
    expect(await repo.count(), 1); // Existing data preserved after withdraw
    expect(
      find.text(
        'Capture has stopped. Your existing data stays on your phone until you delete it. You can also remove SMS and notification access in Android Settings',
      ),
      findsOneWidget,
    );

    // Settings deep-link button works
    await tester.ensureVisible(
      find.byKey(const Key('privacy_data_open_settings_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('privacy_data_open_settings_button')));
    await _pump(tester);
    expect(smsService.openAppSettingsCalls, 1);

    // Delete all my data -> wipes everything & resets to Consent onboarding (1/6)
    await tester.ensureVisible(
      find.byKey(const Key('privacy_data_delete_all_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('privacy_data_delete_all_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('privacy_data_confirm_delete_button')));
    await _pump(tester);

    expect(await repo.count(), 0);
    expect(await onboardingService.isCompleted(), isFalse);
    expect(await consentService.hasValidConsent(), isFalse);
    expect(find.text('1/6'), findsOneWidget);
    expect(find.text('Privacy & Consent'), findsOneWidget);
  });
}
