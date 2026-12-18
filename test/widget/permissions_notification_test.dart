import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/permissions_status_screen.dart';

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

  @override
  Future<NotificationPermissionStatus> checkNotificationPermission() async {
    return const NotificationPermissionStatus(
      granted: true,
      permanentlyDenied: false,
    );
  }
}

class _FakeNotificationService extends NotificationService {
  bool listenerEnabled;
  int openSettingsCalls = 0;

  _FakeNotificationService({required this.listenerEnabled})
      : super(bindChannel: false);

  @override
  Future<bool> isNotificationListenerEnabled() async => listenerEnabled;

  @override
  Future<bool> openNotificationListenerSettings() async {
    openSettingsCalls++;
    return true;
  }
}

void main() {
  setUp(setupMockPlatformChannels);
  tearDown(tearDownMockPlatformChannels);

  testWidgets(
      'PermissionsStatusScreen Notification access row shows Not granted, prominent disclosure dialog, and triggers settings at 360dp',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final fakeNotif = _FakeNotificationService(listenerEnabled: false);

    await tester.pumpWidget(
      MaterialApp(
        home: PermissionsStatusScreen(
          smsService: _FakeSmsService(),
          notificationService: fakeNotif,
          repository: InMemoryTransactionRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Notification access'), findsOneWidget);
    expect(find.text('Not granted'), findsOneWidget);
    expect(find.text('Fix'), findsOneWidget);

    // Tapping Fix shows prominent disclosure dialog first
    await tester.tap(find.text('Fix'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.text(PermissionsStatusScreen.notificationDisclosureText),
      findsOneWidget,
    );

    // Tapping Cancel dismisses without opening settings
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fakeNotif.openSettingsCalls, 0);

    // Tapping Fix again and Continue opens Notification Listener Settings
    await tester.tap(find.text('Fix'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(fakeNotif.openSettingsCalls, 1);
  });

  testWidgets(
      'PermissionsStatusScreen Notification access row shows Granted with no Fix button at 360dp',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final fakeNotif = _FakeNotificationService(listenerEnabled: true);

    await tester.pumpWidget(
      MaterialApp(
        home: PermissionsStatusScreen(
          smsService: _FakeSmsService(),
          notificationService: fakeNotif,
          repository: InMemoryTransactionRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Notification access'), findsOneWidget);
    expect(find.text('Not granted'), findsNothing);
    expect(find.text('Fix'), findsNothing);
    expect(find.text('Granted'), findsNWidgets(4));
  });
}
