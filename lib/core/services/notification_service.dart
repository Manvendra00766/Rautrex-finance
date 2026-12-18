import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:rautrex_test/core/diagnostics/diagnostics_store.dart';
import 'package:rautrex_test/core/diagnostics/notification_diagnostics.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

class NotificationService {
  static const MethodChannel _channel =
      MethodChannel('com.rautrex.app/notification_channel');
  static const String metadataCaptureEnabledKey = 'notification_capture_enabled';

  final NotificationDiagnostics diagnostics;
  void Function(Transaction)? _onLiveTransaction;
  Future<void> Function(DateTime receivedAt)? onAllowlistedNotificationSeen;
  bool? _cachedCaptureEnabled;

  NotificationService({
    bool bindChannel = true,
    DiagnosticsStore? diagnosticsStore,
  }) : diagnostics = NotificationDiagnostics(store: diagnosticsStore) {
    if (bindChannel) {
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onNotificationReceived') {
      final data = call.arguments as Map<dynamic, dynamic>;
      final packageName = (data['package'] as String? ?? '').trim();
      if (!NotificationParser.allowedPackages.contains(packageName)) {
        return;
      }

      if (!await getCaptureEnabled()) {
        return;
      }

      final title = data['title'] as String? ?? '';
      final text = data['text'] as String? ?? '';
      final bigText = data['bigText'] as String? ?? '';
      final ts = data['timestamp'] as int?;
      final timestamp =
          ts != null ? DateTime.fromMillisecondsSinceEpoch(ts) : DateTime.now();

      final combinedBody = (bigText.isNotEmpty && bigText != text)
          ? (text.isEmpty ? bigText : '$text\n$bigText')
          : text;

      final tx = NotificationParser.parse(
        package: packageName,
        title: title,
        text: text,
        bigText: bigText,
        timestamp: timestamp,
        notificationKey: data['notificationKey'] as String?,
      );

      if (kDebugMode) {
        await diagnostics.ensureLoaded();
        diagnostics.record(
          packageName: packageName,
          title: title,
          text: combinedBody,
          timestamp: timestamp,
          parsed: tx != null,
          source: 'live',
          reason: tx == null
              ? NotificationParser.diagnoseUnparsedReason(
                  package: packageName,
                  title: title,
                  text: text,
                  bigText: bigText,
                )
              : null,
          parsedSummary: tx != null
              ? '${tx.direction.value.toUpperCase()} ${tx.formattedAmount} • ${tx.merchant}'
              : null,
        );
      }

      if (tx != null) {
        await onAllowlistedNotificationSeen?.call(DateTime.now());
        if (_onLiveTransaction != null) {
          _onLiveTransaction!(tx);
        }
      }
    }
  }

  Future<bool> isNotificationListenerEnabled() async {
    try {
      final enabled =
          await _channel.invokeMethod<bool>('isNotificationListenerEnabled');
      return enabled ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<DateTime?> getLastPaymentNotificationSeenAt() async {
    try {
      final raw = await _channel
          .invokeMethod<num>('getLastPaymentNotificationSeenAt');
      if (raw == null || raw <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    } catch (_) {
      return null;
    }
  }

  Future<bool> openNotificationListenerSettings() async {
    try {
      final opened = await _channel
          .invokeMethod<bool>('openNotificationListenerSettings');
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Returns whether payment-app capture toggle is active (defaults to true).
  Future<bool> getCaptureEnabled() async {
    if (_cachedCaptureEnabled != null) {
      return _cachedCaptureEnabled!;
    }
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        where: 'key = ?',
        whereArgs: [metadataCaptureEnabledKey],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final enabled = (rows.first['value'] as String?) != '0';
        _cachedCaptureEnabled = enabled;
        return enabled;
      }
    } catch (_) {
      // Fallback to native prefs or default
    }

    try {
      final nativeEnabled =
          await _channel.invokeMethod<bool>('getNotificationCaptureEnabled');
      if (nativeEnabled != null) {
        _cachedCaptureEnabled = nativeEnabled;
        return nativeEnabled;
      }
    } catch (_) {
      // Ignore in test environments
    }
    return true;
  }

  /// Updates the "Capture from payment apps" setting in both app_metadata
  /// and native SharedPreferences so the NotificationListenerService pauses
  /// immediately without revoking system permission.
  Future<void> setCaptureEnabled(bool enabled) async {
    _cachedCaptureEnabled = enabled;
    try {
      final db = await AppDatabase.instance.database;
      await db.insert(
        AppDatabase.tableMetadata,
        {
          'key': metadataCaptureEnabledKey,
          'value': enabled ? '1' : '0',
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore if running in-memory / test environment without SQLite
    }

    try {
      await _channel.invokeMethod<bool>(
        'setNotificationCaptureEnabled',
        <String, dynamic>{'enabled': enabled},
      );
    } catch (_) {
      // Ignore in test environments
    }
  }

  /// Syncs cached setting to native SharedPreferences on startup.
  Future<void> syncCaptureSettingToNative() async {
    final enabled = await getCaptureEnabled();
    try {
      await _channel.invokeMethod<bool>(
        'setNotificationCaptureEnabled',
        <String, dynamic>{'enabled': enabled},
      );
    } catch (_) {
      // Ignore in test environments
    }
  }

  void startLiveListener(void Function(Transaction) onTransactionReceived) {
    _onLiveTransaction = onTransactionReceived;
  }

  void stopLiveListener() {
    _onLiveTransaction = null;
  }

  void clearCacheForWipe() {
    _cachedCaptureEnabled = null;
    diagnostics.reset();
    stopLiveListener();
  }
}
