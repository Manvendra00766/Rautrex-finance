import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/diagnostics/diagnostics_store.dart';
import 'package:rautrex_test/core/diagnostics/parser_diagnostics.dart';
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';

class SmsPermissionStatus {
  final bool granted;
  final bool readGranted;
  final bool receiveGranted;
  final bool permanentlyDenied;

  const SmsPermissionStatus({
    required this.granted,
    required this.readGranted,
    required this.receiveGranted,
    required this.permanentlyDenied,
  });

  factory SmsPermissionStatus.fromMap(Map<dynamic, dynamic> map) {
    return SmsPermissionStatus(
      granted: map['granted'] as bool? ?? false,
      readGranted: map['read'] as bool? ?? false,
      receiveGranted: map['receive'] as bool? ?? false,
      permanentlyDenied: map['permanentlyDenied'] as bool? ?? false,
    );
  }
}

class NotificationPermissionStatus {
  final bool granted;
  final bool permanentlyDenied;

  const NotificationPermissionStatus({
    required this.granted,
    required this.permanentlyDenied,
  });

  factory NotificationPermissionStatus.fromMap(Map<dynamic, dynamic> map) {
    return NotificationPermissionStatus(
      granted: map['granted'] as bool? ?? false,
      permanentlyDenied: map['permanentlyDenied'] as bool? ?? false,
    );
  }
}

class BackfillResult {
  final int totalScanned;
  final int bankMessages;
  final int insertedCount;
  final int duplicateCount;
  final int unparsedCount;
  final DateTime? newestBankSmsTimestamp;
  final List<int> insertedTransactionIds;

  const BackfillResult({
    required this.totalScanned,
    required this.bankMessages,
    required this.insertedCount,
    required this.duplicateCount,
    required this.unparsedCount,
    this.newestBankSmsTimestamp,
    this.insertedTransactionIds = const <int>[],
  });
}

class SmsService {
  static const MethodChannel _channel = MethodChannel('com.rautrex.app/sms_channel');

  final ParserDiagnostics diagnostics;
  void Function(Transaction)? _onLiveTransaction;

  SmsService({DiagnosticsStore? diagnosticsStore})
      : diagnostics = ParserDiagnostics(store: diagnosticsStore) {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onSmsReceived') {
      final data = call.arguments as Map<dynamic, dynamic>;
      final sender = data['sender'] as String? ?? '';
      final body = data['body'] as String? ?? '';
      final ts = data['timestamp'] as int?;
      final timestamp = ts != null ? DateTime.fromMillisecondsSinceEpoch(ts) : DateTime.now();

      final tx = SmsParser.parse(body: body, sender: sender, timestamp: timestamp);
      if (tx != null && _onLiveTransaction != null) {
        _onLiveTransaction!(tx);
      }
    }
  }

  /// Checks current runtime SMS permissions and whether they are permanently denied.
  Future<SmsPermissionStatus> checkPermissions() async {
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>('checkSmsPermissions');
      if (result != null) {
        return SmsPermissionStatus.fromMap(result);
      }
    } catch (_) {
      // Platform channel error (e.g. running on desktop during test)
    }
    return const SmsPermissionStatus(
      granted: false,
      readGranted: false,
      receiveGranted: false,
      permanentlyDenied: false,
    );
  }

  /// Requests runtime READ_SMS and RECEIVE_SMS permissions.
  Future<bool> requestPermissions() async {
    try {
      final granted = await _channel.invokeMethod<bool>('requestSmsPermissions');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens application settings screen when permission is permanently denied.
  Future<bool> openAppSettings() async {
    try {
      final opened = await _channel.invokeMethod<bool>('openAppSettings');
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Checks runtime POST_NOTIFICATIONS permission (Android 13+).
  Future<NotificationPermissionStatus> checkNotificationPermission() async {
    try {
      final result = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('checkNotificationPermission');
      if (result != null) {
        return NotificationPermissionStatus.fromMap(result);
      }
    } catch (_) {
      // Platform channel error (e.g. desktop test)
    }
    return const NotificationPermissionStatus(
      granted: false,
      permanentlyDenied: false,
    );
  }

  /// Requests runtime POST_NOTIFICATIONS permission (Android 13+).
  Future<bool> requestNotificationPermission() async {
    try {
      final granted =
          await _channel.invokeMethod<bool>('requestNotificationPermission');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the system battery/background optimization settings list (no special permission required).
  Future<bool> openBatteryOptimizationSettings() async {
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openBatteryOptimizationSettings',
      );
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Returns the Android device manufacturer string (`Build.MANUFACTURER`).
  Future<String> getDeviceManufacturer() async {
    try {
      final manufacturer =
          await _channel.invokeMethod<String>('getDeviceManufacturer');
      return manufacturer ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Opens OEM-specific autostart/background running settings with fallback to App info.
  Future<bool> openOemBackgroundSettings() async {
    try {
      final opened =
          await _channel.invokeMethod<bool>('openOemBackgroundSettings');
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Registers a callback for real-time incoming SMS messages while app is open.
  void startLiveListener(void Function(Transaction) onTransactionReceived) {
    _onLiveTransaction = onTransactionReceived;
  }

  /// Unregisters the foreground live SMS callback.
  void stopLiveListener() {
    _onLiveTransaction = null;
  }

  /// Scans inbox SMS messages either since [sinceTimestamp] (epoch ms) or from the
  /// last [days] days (default 180), parses bank transaction alerts, and inserts them
  /// with idempotent database deduplication.
  Future<BackfillResult> runBackfill({
    int days = AppConstants.defaultBackfillDays,
    int? sinceTimestamp,
    required TransactionRepository repository,
    bool updateDiagnostics = true,
    ConsentService? consentService,
  }) async {
    if (consentService != null && !await consentService.hasValidConsent()) {
      return const BackfillResult(
        totalScanned: 0,
        bankMessages: 0,
        insertedCount: 0,
        duplicateCount: 0,
        unparsedCount: 0,
      );
    }
    final recordDebugDiag = kDebugMode && updateDiagnostics;
    if (recordDebugDiag) {
      diagnostics.reset();
    }

    List<dynamic> rawMessages = <dynamic>[];
    try {
      final args = <String, dynamic>{'days': days};
      if (sinceTimestamp != null && sinceTimestamp > 0) {
        args['sinceTimestamp'] = sinceTimestamp;
      }
      final result =
          await _channel.invokeMethod<List<dynamic>>('getInboxSms', args);
      rawMessages = result ?? <dynamic>[];
    } catch (_) {
      // Handle error gracefully
    }

    int totalScanned = 0;
    int bankSenderCount = 0;
    int unparsedBankCount = 0;
    int insertedCount = 0;
    int duplicateCount = 0;
    DateTime? newestBankSmsTimestamp;
    final insertedTransactionIds = <int>[];

    for (final raw in rawMessages) {
      if (raw is! Map<dynamic, dynamic>) continue;

      final body = raw['body'] as String? ?? '';
      final sender = raw['sender'] as String? ?? '';
      final ts = raw['timestamp'] as int?;
      final timestamp = ts != null ? DateTime.fromMillisecondsSinceEpoch(ts) : DateTime.now();

      totalScanned++;
      final isBank = SmsParser.isBankSender(sender);
      if (isBank) {
        bankSenderCount++;
        if (newestBankSmsTimestamp == null ||
            timestamp.isAfter(newestBankSmsTimestamp)) {
          newestBankSmsTimestamp = timestamp;
        }
      }

      if (recordDebugDiag) {
        diagnostics.totalScanned++;
        if (isBank) {
          diagnostics.bankSenderCount++;
        }
      }

      final parsed = SmsParser.parseDetailed(
        body: body,
        sender: sender,
        timestamp: timestamp,
      );
      final rawTx = parsed.transaction;
      if (rawTx != null) {
        final tx = rawTx.copyWith(captureSource: TransactionCaptureSource.backfill);
        if (recordDebugDiag) {
          diagnostics.parsedSuccessCount++;
        }
        final existingUpi = tx.upiRef;
        if (existingUpi != null &&
            existingUpi.isNotEmpty &&
            await repository.hasUpiRef(existingUpi, direction: tx.direction)) {
          duplicateCount++;
          continue;
        }
        final id = await safeInsertWithRetry(repository, tx);
        if (id != null) {
          insertedCount++;
          insertedTransactionIds.add(id);
        } else {
          duplicateCount++;
        }
      } else {
        if (isBank) {
          unparsedBankCount++;
        }
        if (recordDebugDiag) {
          final reason = parsed.skipReason ?? SmsSkipReason.noDirection;
          diagnostics.skipReasonCounts[reason] =
              (diagnostics.skipReasonCounts[reason] ?? 0) + 1;
          final maskedLong = ParserDiagnostics.maskDiagnosticLongRuns(body);
          diagnostics.skippedMessages.add(
            UnparsedMessage(
              sender: sender,
              maskedBody: maskedLong,
              timestamp: timestamp,
              skipReason: reason,
            ),
          );
          if (isBank) {
            diagnostics.unparsedBankCount++;
            diagnostics.unparsedBankMessages.add(
              UnparsedMessage(
                sender: sender,
                maskedBody: maskedLong,
                timestamp: timestamp,
                skipReason: reason,
              ),
            );
          }
        }
      }
    }

    if (recordDebugDiag) {
      diagnostics.lastScannedAt = DateTime.now();
      await diagnostics.persist();
    }

    return BackfillResult(
      totalScanned: totalScanned,
      bankMessages: bankSenderCount,
      insertedCount: insertedCount,
      duplicateCount: duplicateCount,
      unparsedCount: unparsedBankCount,
      newestBankSmsTimestamp: newestBankSmsTimestamp,
      insertedTransactionIds: insertedTransactionIds,
    );
  }

  /// Inserts a transaction into storage with retry logic in case of temporary database locks.
  /// Returns `null` when skipped as a confirmed duplicate, or throws if all retries fail.
  /// Never logs raw SMS text to logcat or console (Privacy rule 6).
  static Future<int?> safeInsertOrThrow(
    TransactionRepository repository,
    Transaction transaction, {
    int maxRetries = 3,
  }) async {
    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        return await repository.insert(transaction);
      } catch (_) {
        if (attempt == maxRetries - 1) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 100 * (attempt + 1)));
      }
    }
    return null;
  }

  /// Inserts a transaction into storage with retry logic in case of temporary database locks.
  /// Never logs raw SMS text to logcat or console (Privacy rule 6).
  static Future<int?> safeInsertWithRetry(
    TransactionRepository repository,
    Transaction transaction, {
    int maxRetries = 3,
  }) async {
    try {
      return await safeInsertOrThrow(
        repository,
        transaction,
        maxRetries: maxRetries,
      );
    } catch (_) {
      return null;
    }
  }
}
