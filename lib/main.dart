import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/app.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

/// Top-level background isolate entrypoint executed when an incoming SMS arrives
/// while the application is backgrounded or terminated.
@pragma('vm:entry-point')
void backgroundSmsEntrypoint() {
  WidgetsFlutterBinding.ensureInitialized();
  const backgroundChannel =
      MethodChannel('com.rautrex.app/background_sms_channel');

  backgroundChannel.setMethodCallHandler((call) async {
    if (call.method == 'handleBackgroundSms') {
      try {
        final data = call.arguments as Map<dynamic, dynamic>;
        final sender = data['sender'] as String? ?? '';
        final body = data['body'] as String? ?? '';
        final ts = data['timestamp'] as int?;
        final timestamp = ts != null
            ? DateTime.fromMillisecondsSinceEpoch(ts)
            : DateTime.now();

        final tx =
            SmsParser.parse(body: body, sender: sender, timestamp: timestamp);
        if (tx != null) {
          final repository = SqliteTransactionRepository();
          await SmsService.safeInsertWithRetry(repository, tx);
        }
      } catch (_) {
        // Never log raw SMS content to logcat (Privacy rule)
      }
    }
  });
}

/// Top-level background isolate entrypoint executed when an allowlisted
/// payment-app notification arrives while the application UI is closed.
@pragma('vm:entry-point')
void backgroundNotificationEntrypoint() {
  WidgetsFlutterBinding.ensureInitialized();
  const backgroundChannel =
      MethodChannel('com.rautrex.app/background_notification_channel');

  backgroundChannel.setMethodCallHandler((call) async {
    if (call.method == 'handleBackgroundNotification') {
      try {
        final data = call.arguments as Map<dynamic, dynamic>;
        final packageName = (data['package'] as String? ?? '').trim();
        if (!NotificationParser.allowedPackages.contains(packageName)) {
          return;
        }

        final title = data['title'] as String? ?? '';
        final text = data['text'] as String? ?? '';
        final bigText = data['bigText'] as String? ?? '';
        final ts = data['timestamp'] as int?;
        final timestamp = ts != null
            ? DateTime.fromMillisecondsSinceEpoch(ts)
            : DateTime.now();

        final tx = NotificationParser.parse(
          package: packageName,
          title: title,
          text: text,
          bigText: bigText,
          timestamp: timestamp,
        );
        if (tx != null) {
          final repository = SqliteTransactionRepository();
          await SmsService.safeInsertWithRetry(repository, tx);
        }
      } catch (_) {
        // Never log notification content to logcat (Privacy rule)
      }
    }
  });
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RautrexApp());
}
