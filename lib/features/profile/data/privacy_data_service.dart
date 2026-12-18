import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/core/diagnostics/diagnostics_store.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_notification_channel.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/permissions/data/balance_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/capture_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';

/// Coordinates consent withdrawal and atomic, idempotent full data deletion
/// across SQLite tables, native queue DB, SharedPreferences, secure storage,
/// notifications, and in-memory repository streams.
class PrivacyDataService {
  static const MethodChannel _defaultNativeQueueChannel =
      MethodChannel('rautrex/native_queue');

  final TransactionRepository transactionRepository;
  final ProfileRepository profileRepository;
  final BudgetRepository budgetRepository;
  final AppLockService appLockService;
  final OnboardingService onboardingService;
  final ConsentService consentService;
  final BudgetNotificationChannel budgetNotificationChannel;
  final BalanceGapStore? balanceGapStore;
  final PromptStateStore? promptStateStore;
  final SmsService? smsService;
  final NotificationService? notificationService;
  final AppDatabase? databaseProvider;
  final MethodChannel nativeQueueChannel;
  final VoidCallback? onConsentWithdrawn;
  final VoidCallback? onDataWiped;

  Future<void>? _wipeInFlight;

  PrivacyDataService({
    required this.transactionRepository,
    required this.profileRepository,
    required this.budgetRepository,
    required this.appLockService,
    required this.onboardingService,
    required this.consentService,
    BudgetNotificationChannel? budgetNotificationChannel,
    this.balanceGapStore,
    this.promptStateStore,
    this.smsService,
    this.notificationService,
    this.databaseProvider,
    MethodChannel? nativeQueueChannel,
    this.onConsentWithdrawn,
    this.onDataWiped,
  })  : budgetNotificationChannel =
            budgetNotificationChannel ?? const BudgetNotificationChannel(),
        nativeQueueChannel = nativeQueueChannel ?? _defaultNativeQueueChannel;

  /// Withdraws user consent without deleting existing financial records.
  /// Native receivers and Dart backfill immediately stop capturing messages,
  /// and all budget notifications are cancelled.
  Future<void> withdrawConsent() async {
    notificationService?.stopLiveListener();
    await consentService.withdrawConsent();
    await budgetNotificationChannel.cancelAllBudgetNotifications();
    onConsentWithdrawn?.call();
  }

  /// Runs an atomic, idempotent wipe of all user data across the app in strict order:
  /// a) Cancel all notifications (budget progress + alerts).
  /// b) Clear every row in every table of `rautrex.db` (keep schema).
  /// c) Clear native `rautrex_native_queue.db` (`pending_sms` + `pending_notifications`).
  /// d) Clear native/Flutter SharedPreferences + persisted debug diagnostics.
  /// e) Clear secure storage (PIN & biometric flags); keep FLAG_SECURE ON in release.
  /// f) Reset onboarding & consent, reset repository streams/caches, notify caller.
  Future<void> deleteAllUserData() {
    final existing = _wipeInFlight;
    if (existing != null) return existing;

    final future = _executeWipe();
    _wipeInFlight = future;
    return future.whenComplete(() {
      if (identical(_wipeInFlight, future)) {
        _wipeInFlight = null;
      }
    });
  }

  Future<void> _executeWipe() async {
    // a. Cancel all notifications first so nothing stale lingers.
    await budgetNotificationChannel.cancelAllBudgetNotifications();

    // Stop any live notification/SMS handlers before wiping storage.
    notificationService?.clearCacheForWipe();
    smsService?.diagnostics.reset();

    // b. Delete every row in EVERY table of rautrex.db atomically when SQLite is active.
    final dbProv = databaseProvider ??
        (transactionRepository is SqliteTransactionRepository
            ? AppDatabase.instance
            : null);
    if (dbProv != null) {
      final db = await dbProv.database;
      await db.transaction((txn) async {
        for (final table in AppDatabase.allTables) {
          await txn.delete(table);
        }
      });
    }

    // c. Native: clear rautrex_native_queue.db (both tables).
    await _invokeNativeVoid('clearNativeQueue');

    // d. Clear SharedPreferences (native + Flutter prefs + diagnostics keys).
    await _invokeNativeVoid('clearNativePrefs');
    await DiagnosticsStore.clearPersistedDebugDiagnostics(dbProv);
    await balanceGapStore?.clearAll();
    await promptStateStore?.clearAll();

    // e. Clear secure storage (PIN and biometric keys), app lock off,
    // and ensure FLAG_SECURE stays enabled in release builds.
    await appLockService.clearSecurityData();
    await appLockService.setFlagSecure(!kDebugMode);

    // f. Reset onboarding and consent, invalidate/reset repository streams & caches.
    await onboardingService.resetForWipe();
    await consentService.resetForWipe();
    await transactionRepository.resetAfterWipe();
    await profileRepository.resetAfterWipe();
    await budgetRepository.resetAfterWipe();

    onDataWiped?.call();
  }

  Future<void> _invokeNativeVoid(String method) async {
    try {
      await nativeQueueChannel.invokeMethod<dynamic>(method);
    } on MissingPluginException {
      // Safe when running headless Dart tests without Android MethodChannel.
    } catch (_) {
      // Best-effort cleanup guard.
    }
  }
}
