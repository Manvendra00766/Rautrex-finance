import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_screen.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/presentation/screens/profile_screen.dart';

import '../helpers/mock_sms_channel.dart';

class _FakeSmsService extends SmsService {
  @override
  Future<SmsPermissionStatus> checkPermissions() async {
    return const SmsPermissionStatus(
      granted: true,
      readGranted: true,
      receiveGranted: true,
      permanentlyDenied: false,
    );
  }
}

class _FakeNotificationService extends NotificationService {
  bool captureEnabled = true;

  _FakeNotificationService() : super(bindChannel: false);

  @override
  Future<bool> isNotificationListenerEnabled() async => true;

  @override
  Future<bool> getCaptureEnabled() async => captureEnabled;

  @override
  Future<void> setCaptureEnabled(bool enabled) async {
    captureEnabled = enabled;
  }

  @override
  Future<void> syncCaptureSettingToNative() async {}
}

void main() {
  setUp(() => setupMockPlatformChannels(
        smsGranted: true,
        notificationListenerEnabled: true,
      ));
  tearDown(tearDownMockPlatformChannels);

  testWidgets(
      'Home AppBar removes bug icon while keeping profile avatar at 360dp',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final txRepo = InMemoryTransactionRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          repository: txRepo,
          smsService: _FakeSmsService(),
          notificationService: _FakeNotificationService(),
          profileRepository: InMemoryProfileRepository(),
          appLockService: InMemoryAppLockService(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.bug_report_outlined), findsNothing);
    expect(find.byTooltip('Profile'), findsOneWidget);
  });

  testWidgets(
      'ProfileScreen exposes Developer section with Parser and Notification Diagnostics in debug mode',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final txRepo = InMemoryTransactionRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileScreen(
          profileRepository: InMemoryProfileRepository(),
          transactionRepository: txRepo,
          smsService: _FakeSmsService(),
          notificationService: _FakeNotificationService(),
          appLockService: InMemoryAppLockService(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.dragUntilVisible(
      find.text('Notification Diagnostics'),
      find.byType(Scrollable).first,
      const Offset(0, -150),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.text('Developer'), findsOneWidget);
    expect(find.text('Parser Diagnostics'), findsOneWidget);
    expect(find.text('Notification Diagnostics'), findsOneWidget);
  });
}
