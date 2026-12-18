import 'package:flutter/services.dart';
import 'package:rautrex_test/features/budget/domain/budget_models.dart';

/// Platform bridge mirroring authoritative Dart budget state to Android
/// SharedPreferences and posting/cancelling native notification channels.
class BudgetNotificationChannel {
  static const MethodChannel _defaultChannel =
      MethodChannel('com.rautrex.app/budget_channel');

  final MethodChannel _channel;
  final bool _enabled;

  const BudgetNotificationChannel({
    MethodChannel? channel,
    this._enabled = true,
  }) : _channel = channel ?? _defaultChannel;

  /// Mirrors authoritative budget state into Android SharedPreferences and
  /// updates or cancels the persistent progress notification.
  Future<void> syncBudgetState({
    required BudgetStatus status,
    required BudgetAlertState alertState,
    required int monthStartDay,
  }) async {
    if (!_enabled) return;
    try {
      await _channel.invokeMethod<dynamic>('syncBudgetState', <String, dynamic>{
        'budgetPaise': status.budget ?? -1,
        'spentPaise': status.spent,
        'periodStartMillis': status.periodStart.millisecondsSinceEpoch,
        'periodEndMillis': status.periodEnd.millisecondsSinceEpoch,
        'alertPercent': status.alertAtPercent,
        'warnedFired': alertState.warned,
        'exceededFired': alertState.exceeded,
        'notificationsEnabled': status.notificationsEnabled,
        'periodKey': status.periodKey,
        'monthStartDay': monthStartDay,
      });
    } on MissingPluginException {
      // Safe on test/non-Android environments
    } catch (_) {
      // Non-fatal platform error
    }
  }

  /// Fires a high-importance budget threshold or exceeded notification.
  Future<void> fireBudgetAlert({
    required BudgetAlertTrigger trigger,
    required int spentPaise,
    required int budgetPaise,
    required int alertPercent,
  }) async {
    if (!_enabled) return;
    try {
      await _channel.invokeMethod<dynamic>('fireBudgetAlert', <String, dynamic>{
        'type': trigger.name,
        'spentPaise': spentPaise,
        'budgetPaise': budgetPaise,
        'alertPercent': alertPercent,
      });
    } on MissingPluginException {
      // Safe on test/non-Android environments
    } catch (_) {
      // Non-fatal platform error
    }
  }

  /// Cancels both persistent progress and alert notifications on Android.
  Future<void> cancelAllBudgetNotifications() async {
    if (!_enabled) return;
    try {
      await _channel.invokeMethod<dynamic>('cancelAllBudgetNotifications');
    } on MissingPluginException {
      // Safe on test/non-Android environments
    } catch (_) {
      // Non-fatal platform error
    }
  }

  /// Reads whether background native receivers already fired threshold/exceeded
  /// alerts during the current period while the app was closed.
  Future<({String periodKey, bool warned, bool exceeded})?>
      readMirroredAlertFlags() async {
    if (!_enabled) return null;
    try {
      final result = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('readMirroredAlertFlags');
      if (result == null) return null;
      return (
        periodKey: result['periodKey'] as String? ?? '',
        warned: result['warnedFired'] as bool? ?? false,
        exceeded: result['exceededFired'] as bool? ?? false,
      );
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
