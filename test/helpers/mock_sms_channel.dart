import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const MethodChannel kSmsTestChannel =
    MethodChannel('com.rautrex.app/sms_channel');
const MethodChannel kNotificationTestChannel =
    MethodChannel('com.rautrex.app/notification_channel');
const MethodChannel kSecurityTestChannel =
    MethodChannel('com.rautrex.app/security_channel');
const MethodChannel kNativeQueueTestChannel =
    MethodChannel('rautrex/native_queue');
const MethodChannel kBudgetTestChannel =
    MethodChannel('com.rautrex.app/budget_channel');

/// Installs deterministic platform channel mocks for widget tests that build
/// `HomeScreen`, `ProfileScreen`, `PermissionsStatusScreen`, or `OnboardingScreen`.
void setupMockPlatformChannels({
  bool smsGranted = false,
  bool smsPermanentlyDenied = false,
  bool notificationGranted = false,
  bool notificationPermanentlyDenied = false,
  bool notificationListenerEnabled = false,
  String deviceManufacturer = '',
  List<Map<String, dynamic>> inboxSms = const <Map<String, dynamic>>[],
}) {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  messenger.setMockMethodCallHandler(kSmsTestChannel, (call) async {
    switch (call.method) {
      case 'checkSmsPermissions':
        return <String, dynamic>{
          'granted': smsGranted,
          'readGranted': smsGranted,
          'receiveGranted': smsGranted,
          'permanentlyDenied': smsPermanentlyDenied,
        };
      case 'requestSmsPermissions':
        return smsGranted;
      case 'openAppSettings':
        return true;
      case 'checkNotificationPermission':
        return <String, dynamic>{
          'granted': notificationGranted,
          'permanentlyDenied': notificationPermanentlyDenied,
        };
      case 'requestNotificationPermission':
        return notificationGranted;
      case 'getDeviceManufacturer':
        return deviceManufacturer;
      case 'openOemBackgroundSettings':
      case 'openBatteryOptimizationSettings':
        return true;
      case 'getInboxSms':
        return inboxSms;
      default:
        return null;
    }
  });

  messenger.setMockMethodCallHandler(kNotificationTestChannel, (call) async {
    switch (call.method) {
      case 'isNotificationListenerEnabled':
        return notificationListenerEnabled;
      case 'openNotificationListenerSettings':
        return true;
      case 'getLastPaymentNotificationSeenAt':
        return null;
      case 'setCaptureEnabled':
      case 'syncCaptureSettingToNative':
        return null;
      default:
        return null;
    }
  });

  messenger.setMockMethodCallHandler(kSecurityTestChannel, (call) async {
    return null;
  });

  messenger.setMockMethodCallHandler(kNativeQueueTestChannel, (call) async {
    switch (call.method) {
      case 'getPendingSms':
      case 'getPendingNotifications':
        return <dynamic>[];
      case 'markSynced':
      case 'markNotificationsSynced':
        return 0;
      case 'setConsentState':
      case 'clearNativeQueue':
      case 'clearNativePrefs':
        return true;
      case 'getConsentState':
        return <String, dynamic>{
          'granted': false,
          'version': '',
          'consentAt': '',
          'ageConfirmed': false,
        };
      default:
        return null;
    }
  });

  messenger.setMockMethodCallHandler(kBudgetTestChannel, (call) async {
    switch (call.method) {
      case 'readMirroredAlertFlags':
        return <String, dynamic>{
          'periodKey': '',
          'warnedFired': false,
          'exceededFired': false,
        };
      case 'syncBudgetState':
      case 'fireBudgetAlert':
      case 'cancelAllBudgetNotifications':
        return true;
      default:
        return null;
    }
  });
}

/// Clears all platform channel mocks registered by [setupMockPlatformChannels].
void tearDownMockPlatformChannels() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(kSmsTestChannel, null);
  messenger.setMockMethodCallHandler(kNotificationTestChannel, null);
  messenger.setMockMethodCallHandler(kSecurityTestChannel, null);
  messenger.setMockMethodCallHandler(kNativeQueueTestChannel, null);
  messenger.setMockMethodCallHandler(kBudgetTestChannel, null);
}
