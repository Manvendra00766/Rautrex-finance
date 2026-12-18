import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

/// Evaluates whether background live SMS capture has fallen behind the inbox
/// so Home only surfaces background-reliability tips when capture actually stalls.
class CaptureGapDetector {
  CaptureGapDetector._();

  static const Duration inboxLeadThreshold = Duration(minutes: 30);
  static const Duration cardCooldown = Duration(days: 7);

  /// Computes `captureGapDetected` and the timestamp of the latest missed SMS.
  ///
  /// Rules:
  /// - Fresh install with NO live-captured (`receiver`) transaction yet -> NO gap (`false`).
  /// - If there is a bank-SMS transaction with `source=backfill` whose SMS timestamp
  ///   is newer than the last live-captured transaction -> `captureGapDetected = true`.
  /// - If [newestInboxBankSmsAt] is newer than the last live-captured transaction by
  ///   more than 30 minutes -> `captureGapDetected = true`.
  static ({bool captureGapDetected, DateTime? latestGapSmsAt}) evaluate({
    required DateTime? lastLiveCaptureAt,
    required DateTime? newestBackfillSmsAt,
    DateTime? newestInboxBankSmsAt,
  }) {
    if (lastLiveCaptureAt == null) {
      return (captureGapDetected: false, latestGapSmsAt: null);
    }

    final hasNewerBackfill = newestBackfillSmsAt != null &&
        newestBackfillSmsAt.isAfter(lastLiveCaptureAt);

    final inboxAheadOver30m = newestInboxBankSmsAt != null &&
        newestInboxBankSmsAt.difference(lastLiveCaptureAt) > inboxLeadThreshold;

    if (!hasNewerBackfill && !inboxAheadOver30m) {
      return (captureGapDetected: false, latestGapSmsAt: null);
    }

    DateTime? latest = hasNewerBackfill ? newestBackfillSmsAt : null;
    if (inboxAheadOver30m &&
        (latest == null || newestInboxBankSmsAt.isAfter(latest))) {
      latest = newestInboxBankSmsAt;
    }

    return (captureGapDetected: true, latestGapSmsAt: latest);
  }

  /// Convenience helper deriving `lastLiveCaptureAt` and `newestBackfillSmsAt`
  /// directly from stored [transactions].
  static ({bool captureGapDetected, DateTime? latestGapSmsAt})
      evaluateFromTransactions({
    required Iterable<Transaction> transactions,
    DateTime? newestInboxBankSmsAt,
  }) {
    DateTime? lastLive;
    DateTime? newestBackfill;

    for (final tx in transactions) {
      if (tx.category?.trim().toLowerCase() == 'seed') continue;

      if (tx.captureSource == TransactionCaptureSource.receiver) {
        if (lastLive == null || tx.timestamp.isAfter(lastLive)) {
          lastLive = tx.timestamp;
        }
      } else if (tx.captureSource == TransactionCaptureSource.backfill &&
          tx.sourceType == TransactionSourceType.sms) {
        if (newestBackfill == null || tx.timestamp.isAfter(newestBackfill)) {
          newestBackfill = tx.timestamp;
        }
      }
    }

    return evaluate(
      lastLiveCaptureAt: lastLive,
      newestBackfillSmsAt: newestBackfill,
      newestInboxBankSmsAt: newestInboxBankSmsAt,
    );
  }

  /// Enforces the 7-day cooldown and requires a newer gap timestamp than the
  /// one active when the user last dismissed the card.
  static bool shouldShowCard({
    required bool captureGapDetected,
    required DateTime? latestGapSmsAt,
    required DateTime? lastDismissedAt,
    required DateTime? dismissedGapSmsAt,
    DateTime? now,
  }) {
    if (!captureGapDetected || latestGapSmsAt == null) return false;
    if (lastDismissedAt == null) return true;

    final effectiveNow = now ?? DateTime.now();
    if (effectiveNow.difference(lastDismissedAt) < cardCooldown) {
      return false;
    }

    return dismissedGapSmsAt == null ||
        latestGapSmsAt.isAfter(dismissedGapSmsAt);
  }
}

/// Frequency cap for the optional Notification Listener suggestion card on Home
/// when `kNotificationListenerRequired == false`.
class ListenerPromptPolicy {
  ListenerPromptPolicy._();

  static const Duration repeatCooldown = Duration(days: 14);

  static bool shouldShowCard({
    required bool listenerEnabled,
    required bool listenerRequired,
    required DateTime? lastDismissedAt,
    DateTime? now,
  }) {
    if (listenerRequired || listenerEnabled) return false;
    if (lastDismissedAt == null) return true;

    final effectiveNow = now ?? DateTime.now();
    return effectiveNow.difference(lastDismissedAt) >= repeatCooldown;
  }
}

/// Evaluates whether the payment-app notification listener is healthy:
/// - If listener is disabled and required -> unhealthy (`silentFor7Days: false`).
/// - If listener is enabled AND [lastPaymentNotificationSeenAt] exists and is
///   older than 7 days AND SMS rows exist within the last 7 days -> unhealthy
///   (`silentFor7Days: true`).
/// - If [lastPaymentNotificationSeenAt] is null (fresh install or upgrade) ->
///   healthy (`unhealthy: false`) until seeded and 7+ days pass.
class ListenerHealthPolicy {
  ListenerHealthPolicy._();

  static const Duration silenceThreshold = Duration(days: 7);

  static ({bool unhealthy, bool silentFor7Days}) evaluate({
    required bool listenerEnabled,
    required bool listenerRequired,
    required DateTime? lastPaymentNotificationSeenAt,
    required Iterable<Transaction> transactions,
    DateTime? now,
  }) {
    if (!listenerEnabled) {
      return (unhealthy: listenerRequired, silentFor7Days: false);
    }

    if (lastPaymentNotificationSeenAt == null) {
      return (unhealthy: false, silentFor7Days: false);
    }

    final effectiveNow = now ?? DateTime.now();
    if (effectiveNow.difference(lastPaymentNotificationSeenAt) <=
        silenceThreshold) {
      return (unhealthy: false, silentFor7Days: false);
    }

    final smsWindowStart = effectiveNow.subtract(silenceThreshold);
    bool hasRecentSms = false;
    for (final tx in transactions) {
      if (tx.isManual || tx.category?.trim().toLowerCase() == 'seed') continue;
      if (tx.sourceType == TransactionSourceType.sms &&
          !tx.timestamp.isBefore(smsWindowStart) &&
          !tx.timestamp.isAfter(effectiveNow)) {
        hasRecentSms = true;
        break;
      }
    }

    return (unhealthy: hasRecentSms, silentFor7Days: hasRecentSms);
  }
}

/// Persists Home card dismissal timestamps and listener health timestamps so
/// frequency caps and silence detection survive app restarts.
abstract class PromptStateStore {
  Future<DateTime?> getListenerPromptDismissedAt();
  Future<void> setListenerPromptDismissedAt(DateTime timestamp);

  Future<DateTime?> getLastPaymentNotificationSeenAt();
  Future<void> setLastPaymentNotificationSeenAt(DateTime timestamp);

  Future<({DateTime? dismissedAt, DateTime? dismissedGapSmsAt})>
      getCaptureGapDismissal();
  Future<void> setCaptureGapDismissed({
    required DateTime dismissedAt,
    required DateTime gapSmsAt,
  });
  Future<void> clearAll();
}

class SqlitePromptStateStore implements PromptStateStore {
  static const String _keyListenerDismissedAt = 'listener_prompt_dismissed_at';
  static const String _keyLastNotifSeenAt = 'last_payment_notification_seen_at';
  static const String _keyGapDismissedAt = 'capture_gap_dismissed_at';
  static const String _keyGapSmsAt = 'capture_gap_dismissed_sms_at';

  final AppDatabase _dbProvider;

  SqlitePromptStateStore({AppDatabase? dbProvider})
      : _dbProvider = dbProvider ?? AppDatabase.instance;

  Future<DateTime?> _readMillisKey(String key) async {
    try {
      final db = await _dbProvider.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final ms = int.tryParse(rows.first['value'] as String? ?? '');
      return ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeMillisKey(String key, DateTime value) async {
    try {
      final db = await _dbProvider.database;
      await db.insert(
        AppDatabase.tableMetadata,
        {'key': key, 'value': value.millisecondsSinceEpoch.toString()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Non-fatal metadata error
    }
  }

  @override
  Future<DateTime?> getListenerPromptDismissedAt() =>
      _readMillisKey(_keyListenerDismissedAt);

  @override
  Future<void> setListenerPromptDismissedAt(DateTime timestamp) =>
      _writeMillisKey(_keyListenerDismissedAt, timestamp);

  @override
  Future<DateTime?> getLastPaymentNotificationSeenAt() =>
      _readMillisKey(_keyLastNotifSeenAt);

  @override
  Future<void> setLastPaymentNotificationSeenAt(DateTime timestamp) async {
    final existing = await getLastPaymentNotificationSeenAt();
    if (existing == null || timestamp.isAfter(existing)) {
      await _writeMillisKey(_keyLastNotifSeenAt, timestamp);
    }
  }

  @override
  Future<({DateTime? dismissedAt, DateTime? dismissedGapSmsAt})>
      getCaptureGapDismissal() async {
    final dismissedAt = await _readMillisKey(_keyGapDismissedAt);
    final gapSmsAt = await _readMillisKey(_keyGapSmsAt);
    return (dismissedAt: dismissedAt, dismissedGapSmsAt: gapSmsAt);
  }

  @override
  Future<void> setCaptureGapDismissed({
    required DateTime dismissedAt,
    required DateTime gapSmsAt,
  }) async {
    await _writeMillisKey(_keyGapDismissedAt, dismissedAt);
    await _writeMillisKey(_keyGapSmsAt, gapSmsAt);
  }

  @override
  Future<void> clearAll() async {
    try {
      final db = await _dbProvider.database;
      for (final key in const [
        _keyListenerDismissedAt,
        _keyLastNotifSeenAt,
        _keyGapDismissedAt,
        _keyGapSmsAt,
      ]) {
        await db.delete(
          AppDatabase.tableMetadata,
          where: 'key = ?',
          whereArgs: [key],
        );
      }
    } catch (_) {
      // Non-fatal metadata error
    }
  }
}

class InMemoryPromptStateStore implements PromptStateStore {
  DateTime? listenerDismissedAt;
  DateTime? lastPaymentNotificationSeenAt;
  DateTime? gapDismissedAt;
  DateTime? gapSmsAt;

  InMemoryPromptStateStore({
    this.listenerDismissedAt,
    this.lastPaymentNotificationSeenAt,
    this.gapDismissedAt,
    this.gapSmsAt,
  });

  @override
  Future<DateTime?> getListenerPromptDismissedAt() async =>
      listenerDismissedAt;

  @override
  Future<void> setListenerPromptDismissedAt(DateTime timestamp) async {
    listenerDismissedAt = timestamp;
  }

  @override
  Future<DateTime?> getLastPaymentNotificationSeenAt() async =>
      lastPaymentNotificationSeenAt;

  @override
  Future<void> setLastPaymentNotificationSeenAt(DateTime timestamp) async {
    if (lastPaymentNotificationSeenAt == null ||
        timestamp.isAfter(lastPaymentNotificationSeenAt!)) {
      lastPaymentNotificationSeenAt = timestamp;
    }
  }

  @override
  Future<({DateTime? dismissedAt, DateTime? dismissedGapSmsAt})>
      getCaptureGapDismissal() async {
    return (dismissedAt: gapDismissedAt, dismissedGapSmsAt: gapSmsAt);
  }

  @override
  Future<void> setCaptureGapDismissed({
    required DateTime dismissedAt,
    required DateTime gapSmsAt,
  }) async {
    gapDismissedAt = dismissedAt;
    this.gapSmsAt = gapSmsAt;
  }

  @override
  Future<void> clearAll() async {
    listenerDismissedAt = null;
    lastPaymentNotificationSeenAt = null;
    gapDismissedAt = null;
    gapSmsAt = null;
  }
}
