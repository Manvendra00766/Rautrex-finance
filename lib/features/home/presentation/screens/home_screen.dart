import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/services/native_queue_service.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_notification_channel.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/budget/presentation/widgets/budget_editor_sheet.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_view.dart';
import 'package:rautrex_test/features/insights/presentation/screens/insights_view.dart';
import 'package:rautrex_test/features/permissions/data/balance_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/capture_gap_detector.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/background_reliability_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/onboarding_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/permissions_status_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/privacy_consent_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/sms_permission_rationale_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/sms_required_screen.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/privacy_data_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';
import 'package:rautrex_test/features/profile/domain/lock_policy.dart';
import 'package:rautrex_test/features/profile/presentation/screens/lock_screen.dart';
import 'package:rautrex_test/features/profile/presentation/screens/profile_screen.dart';
import 'package:rautrex_test/features/transactions/presentation/screens/transactions_view.dart';
import 'package:rautrex_test/features/transactions/presentation/widgets/manual_transaction_sheet.dart';

class HomeScreen extends StatefulWidget {
  final TransactionRepository? repository;
  final AnalyticsRepository? analyticsRepository;
  final SmsService? smsService;
  final NotificationService? notificationService;
  final ProfileRepository? profileRepository;
  final AppLockService? appLockService;
  final NativeQueueService? nativeQueueService;
  final OnboardingService? onboardingService;
  final ConsentService? consentService;
  final BudgetRepository? budgetRepository;
  final PromptStateStore? promptStateStore;
  final BalanceGapStore? balanceGapStore;
  final bool? enforceSmsGate;
  final bool? listenerRequiredOverride;
  final DateTime Function()? nowProvider;

  const HomeScreen({
    super.key,
    this.repository,
    this.analyticsRepository,
    this.smsService,
    this.notificationService,
    this.profileRepository,
    this.appLockService,
    this.nativeQueueService,
    this.onboardingService,
    this.consentService,
    this.budgetRepository,
    this.promptStateStore,
    this.balanceGapStore,
    this.enforceSmsGate,
    this.listenerRequiredOverride,
    this.nowProvider,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late final TransactionRepository _repository;
  late final AnalyticsRepository _analyticsRepository;
  late final SmsService _smsService;
  late final NotificationService _notificationService;
  late final ProfileRepository _profileRepository;
  late final AppLockService _appLockService;
  late final NativeQueueService _nativeQueueService;
  late final OnboardingService _onboardingService;
  late final ConsentService _consentService;
  late final PrivacyDataService _privacyDataService;
  late final BudgetRepository _budgetRepository;
  late final PromptStateStore _promptStateStore;
  late final BalanceGapStore _balanceGapStore;
  late final bool _ownsBudgetRepository;

  int _selectedTabIndex = 0;
  DateTime? _filterDayForTransactions;
  bool _hasSmsPermission = false;
  bool _smsPermanentlyDenied = false;
  bool _hasCheckedInitialPermissions = false;
  bool _isBackfilling = false;
  int _refreshKey = 0;
  bool _hasConsent = false;
  bool _showOnboarding = false;
  int _onboardingStep = 0;
  String? _bannerMissingText;
  bool _bannerDismissed = false;
  String? _lastMissingSignature;
  bool _showListenerDisabledCard = false;
  bool _listenerSilent7Days = false;
  bool _showListenerSuggestionCard = false;
  bool _showCaptureGapCard = false;
  DateTime? _latestGapSmsAt;
  DateTime? _newestInboxBankSmsAt;
  final Set<int> _sameRunBackfillIds = <int>{};
  List<BalanceGapEvent> _activeBalanceGaps = const <BalanceGapEvent>[];

  bool get _effectiveListenerRequired =>
      widget.listenerRequiredOverride ?? kNotificationListenerRequired;

  bool get _effectiveEnforceSmsGate =>
      widget.enforceSmsGate ?? (_repository is SqliteTransactionRepository);

  DateTime _now() => widget.nowProvider?.call() ?? DateTime.now();

  UserProfile _profile = UserProfile.empty;
  List<UserAccount> _accounts = <UserAccount>[];
  bool _isCheckingInitialLock = true;
  bool _isLocked = false;
  bool _isBiometricPromptActive = false;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _profileRepository = widget.profileRepository ??
        (widget.repository is InMemoryTransactionRepository
            ? InMemoryProfileRepository()
            : SqliteProfileRepository());
    _repository = widget.repository ??
        SqliteTransactionRepository(profileRepository: _profileRepository);
    _analyticsRepository = widget.analyticsRepository ??
        (widget.repository is InMemoryTransactionRepository
            ? InMemoryAnalyticsRepository(transactionRepository: _repository)
            : SqliteAnalyticsRepository());
    _smsService = widget.smsService ?? SmsService();
    _notificationService = widget.notificationService ??
        NotificationService(
          bindChannel: widget.repository is! InMemoryTransactionRepository,
        );
    _appLockService = widget.appLockService ??
        (widget.repository is InMemoryTransactionRepository
            ? InMemoryAppLockService()
            : DeviceAppLockService());
    _nativeQueueService = widget.nativeQueueService ?? NativeQueueService();
    _onboardingService = widget.onboardingService ??
        (widget.repository is InMemoryTransactionRepository
            ? InMemoryOnboardingService(completed: true)
            : SqliteOnboardingService());
    _consentService = widget.consentService ??
        (widget.repository is InMemoryTransactionRepository
            ? InMemoryConsentService(accepted: true)
            : SqliteConsentService());
    _promptStateStore = widget.promptStateStore ??
        (widget.repository is InMemoryTransactionRepository
            ? InMemoryPromptStateStore()
            : SqlitePromptStateStore());
    _balanceGapStore = widget.balanceGapStore ??
        (widget.repository is InMemoryTransactionRepository
            ? InMemoryBalanceGapStore()
            : SqliteBalanceGapStore());
    _ownsBudgetRepository = widget.budgetRepository == null;
    _budgetRepository = widget.budgetRepository ??
        (widget.repository is InMemoryTransactionRepository
            ? InMemoryBudgetRepository(
                transactionRepository: _repository,
                profileRepository: _profileRepository,
                notificationChannel:
                    const BudgetNotificationChannel(enabled: false),
              )
            : SqliteBudgetRepository(
                transactionRepository: _repository,
                profileRepository: _profileRepository,
              ));
    _privacyDataService = PrivacyDataService(
      transactionRepository: _repository,
      profileRepository: _profileRepository,
      budgetRepository: _budgetRepository,
      appLockService: _appLockService,
      onboardingService: _onboardingService,
      consentService: _consentService,
      balanceGapStore: _balanceGapStore,
      promptStateStore: _promptStateStore,
      smsService: _smsService,
      notificationService: _notificationService,
      onConsentWithdrawn: _handleConsentWithdrawn,
      onDataWiped: _handleAllDataWiped,
    );
    _initialize();
  }

  Future<void> _initialize() async {
    final profile = await _profileRepository.getProfile();
    final accounts = await _profileRepository.listAccounts();
    final hasPin = profile.appLockEnabled
        ? await _appLockService.hasPinConfigured()
        : false;
    final shouldLockOnStart = profile.appLockEnabled && hasPin;
    final onboardingCompleted = await _onboardingService.isCompleted();
    final onboardingStep = await _onboardingService.getLastStep();
    final hasConsent = await _consentService.hasValidConsent();
    await _consentService.syncConsentToNative();

    // Always enforce FLAG_SECURE in release builds regardless of App Lock.
    await _appLockService.setFlagSecure(!kDebugMode || profile.appLockEnabled);

    if (mounted) {
      setState(() {
        _profile = profile;
        _accounts = accounts;
        _isLocked = shouldLockOnStart;
        _hasConsent = hasConsent;
        _showOnboarding = !onboardingCompleted;
        _onboardingStep = onboardingStep;
        _isCheckingInitialLock = false;
      });
    }

    if (!hasConsent) {
      return;
    }

    await _runPostConsentStartupTasks(
      profile: profile,
      accounts: accounts,
      skipInitialBackfill: !onboardingCompleted,
    );
  }

  Future<void> _runPostConsentStartupTasks({
    required UserProfile profile,
    required List<UserAccount> accounts,
    required bool skipInitialBackfill,
  }) async {
    // Drain any SMS or payment notifications persisted natively while the app was killed
    await _syncNativeQueue();

    // Automatically migrate existing stored transactions in place to extract missing UPI refs, direction, ATM Cash, and clean names
    await _repository.reparseStoredTransactions(
      userDisplayName: profile.displayName,
      userAccounts: accounts,
    );
    await _budgetRepository.refreshAndNotify();
    await _setupLiveNotificationListener();
    await _recheckAllPermissions(skipInitialBackfill: skipInitialBackfill);
    await _evaluateCaptureGap();
    await _evaluateBalanceGaps();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _smsService.stopLiveListener();
    _notificationService.stopLiveListener();
    _notificationService.onAllowlistedNotificationSeen = null;
    if (_ownsBudgetRepository) {
      _budgetRepository.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      if (!_isBiometricPromptActive && _profile.appLockEnabled) {
        _backgroundedAt = DateTime.now();
      }
    } else if (state == AppLifecycleState.resumed) {
      _handleAppResumed();
    }
  }

  Future<void> _handleAppResumed() async {
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    if (_isLocked || _isBiometricPromptActive) return;

    final shouldLock = LockPolicy.shouldLockAfterBackground(
      backgroundedAt,
      DateTime.now(),
      appLockEnabled: _profile.appLockEnabled,
    );
    if (shouldLock) {
      final hasPin = await _appLockService.hasPinConfigured();
      if (hasPin && mounted) {
        setState(() => _isLocked = true);
      }
    }

    final hasConsent = await _consentService.hasValidConsent();
    await _consentService.syncConsentToNative();
    if (!hasConsent) {
      if (mounted) {
        setState(() => _hasConsent = false);
      }
      return;
    }

    if (mounted && !_hasConsent) {
      setState(() => _hasConsent = true);
    }

    // Drain native SMS/notification queue on every resume so closed-app payments appear immediately.
    await _syncNativeQueue();
    await _recheckAllPermissions();
    if (_hasSmsPermission) {
      await _runIncrementalInboxSafetyNet();
    }
    await _evaluateCaptureGap();
    await _evaluateBalanceGaps();
    await _budgetRepository.refreshAndNotify();
  }

  Future<void> _syncNativeQueue() async {
    if (!_hasConsent) return;
    if (widget.repository is InMemoryTransactionRepository &&
        widget.nativeQueueService == null) {
      return;
    }
    final result = await _nativeQueueService.syncNativeQueue(
      repository: _repository,
      notificationService: _notificationService,
      promptStateStore: _promptStateStore,
      nowProvider: _now,
    );
    await _budgetRepository.refreshAndNotify();
    if (result.totalInserted > 0) {
      _triggerReload();
    }
  }

  Future<void> _recheckAllPermissions({bool skipInitialBackfill = false}) async {
    final smsStatus = await _smsService.checkPermissions();
    final listenerEnabled =
        await _notificationService.isNotificationListenerEnabled();
    final listenerDismissedAt =
        await _promptStateStore.getListenerPromptDismissedAt();
    final storedSeenAt =
        await _promptStateStore.getLastPaymentNotificationSeenAt();
    final nativeSeenAt =
        await _notificationService.getLastPaymentNotificationSeenAt();
    DateTime? effectiveSeenAt = storedSeenAt;
    if (nativeSeenAt != null &&
        (effectiveSeenAt == null || nativeSeenAt.isAfter(effectiveSeenAt))) {
      effectiveSeenAt = nativeSeenAt;
      await _promptStateStore.setLastPaymentNotificationSeenAt(nativeSeenAt);
    }
    if (effectiveSeenAt == null) {
      // Seed on fresh install/upgrade so 7-day silence never triggers immediately.
      effectiveSeenAt = _now();
      await _promptStateStore.setLastPaymentNotificationSeenAt(effectiveSeenAt);
    }
    final txs = await _repository.getAll(limit: 5000);

    final listenerRequired = _effectiveListenerRequired;
    final missing = <String>[];
    if (!smsStatus.granted) missing.add('SMS');

    final signature = missing.isEmpty ? null : missing.join(',');
    final String? missingMessage = !smsStatus.granted
        ? 'SMS permission is off — bank payments won\'t be recorded automatically.'
        : null;

    final listenerHealth = ListenerHealthPolicy.evaluate(
      listenerEnabled: listenerEnabled,
      listenerRequired: listenerRequired,
      lastPaymentNotificationSeenAt: effectiveSeenAt,
      transactions: txs,
      now: _now(),
    );
    final showListenerDisabledCard = listenerHealth.unhealthy;
    final showListenerCard = smsStatus.granted &&
        ListenerPromptPolicy.shouldShowCard(
          listenerEnabled: listenerEnabled,
          listenerRequired: listenerRequired,
          lastDismissedAt: listenerDismissedAt,
          now: _now(),
        );

    if (mounted) {
      setState(() {
        _hasCheckedInitialPermissions = true;
        _hasSmsPermission = smsStatus.granted;
        _smsPermanentlyDenied = smsStatus.permanentlyDenied;
        _showListenerDisabledCard = showListenerDisabledCard;
        _listenerSilent7Days = listenerHealth.silentFor7Days;
        _showListenerSuggestionCard = showListenerCard;
        if (signature == null) {
          _bannerMissingText = null;
          _lastMissingSignature = null;
          _bannerDismissed = false;
        } else {
          if (signature != _lastMissingSignature) {
            _bannerDismissed = false;
          }
          _lastMissingSignature = signature;
          _bannerMissingText = missingMessage;
        }
      });
      if (smsStatus.granted) {
        _setupLiveListener();
        if (!skipInitialBackfill) {
          await _runInitial180dBackfillIfNeeded();
        }
      }
    }
  }

  Future<void> _evaluateCaptureGap() async {
    try {
      final txs = await _repository.getAll(limit: 5000);
      final detection = CaptureGapDetector.evaluateFromTransactions(
        transactions: txs,
        newestInboxBankSmsAt: _newestInboxBankSmsAt,
      );
      final dismissal = await _promptStateStore.getCaptureGapDismissal();
      final showGap = CaptureGapDetector.shouldShowCard(
        captureGapDetected: detection.captureGapDetected,
        latestGapSmsAt: detection.latestGapSmsAt,
        lastDismissedAt: dismissal.dismissedAt,
        dismissedGapSmsAt: dismissal.dismissedGapSmsAt,
        now: _now(),
      );
      if (mounted) {
        setState(() {
          _latestGapSmsAt = detection.latestGapSmsAt;
          _showCaptureGapCard = showGap;
        });
      }
    } catch (_) {
      // Non-fatal gap detection guard
    }
  }

  Future<void> _evaluateBalanceGaps() async {
    try {
      final txs = await _repository.getAll(limit: 5000);
      final boundaryTimestamps = await _readGapBoundaryTimestamps();
      final active = await _balanceGapStore.syncAndListActiveGaps(
        txs,
        now: _now(),
        sameRunBackfillIds: Set<int>.unmodifiable(_sameRunBackfillIds),
        skipWindowCrossingTimestamps: boundaryTimestamps,
        knownAccountCount: _accounts.length,
      );
      if (mounted) {
        setState(() {
          _activeBalanceGaps = active;
        });
      }
    } catch (_) {
      // Non-fatal balance-gap check
    }
  }

  Future<List<DateTime>> _readGapBoundaryTimestamps() async {
    if (_repository is! SqliteTransactionRepository) {
      return const <DateTime>[];
    }
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        where: 'key IN (?, ?, ?)',
        whereArgs: [
          'backfill_180d_completed',
          'last_backfill_at',
          'last_migration_at',
        ],
      );
      final boundaries = <DateTime>[];
      for (final row in rows) {
        final raw = row['value'] as String?;
        if (raw == null || raw.isEmpty) continue;
        final ms = int.tryParse(raw);
        if (ms != null) {
          boundaries.add(DateTime.fromMillisecondsSinceEpoch(ms));
        } else {
          final parsed = DateTime.tryParse(raw);
          if (parsed != null) boundaries.add(parsed);
        }
      }
      return boundaries;
    } catch (_) {
      return const <DateTime>[];
    }
  }

  Future<BackfillResult?> _runInitial180dBackfillFromOnboarding() async {
    final scanStart = DateTime.now();
    final result = await _smsService.runBackfill(
      days: AppConstants.defaultBackfillDays,
      repository: _repository,
      consentService: _consentService,
    );
    _sameRunBackfillIds.addAll(result.insertedTransactionIds);
    if (_repository is SqliteTransactionRepository) {
      try {
        final db = await AppDatabase.instance.database;
        await db.insert(
          AppDatabase.tableMetadata,
          {
            'key': 'backfill_180d_completed',
            'value': scanStart.toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await db.insert(
          AppDatabase.tableMetadata,
          {
            'key': 'last_backfill_at',
            'value': DateTime.now().millisecondsSinceEpoch.toString(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await db.insert(
          AppDatabase.tableMetadata,
          {
            'key': 'last_synced_timestamp',
            'value': scanStart.millisecondsSinceEpoch.toString(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } catch (_) {
        // Ignore table metadata errors
      }
    }
    _triggerReload();
    return result;
  }

  Future<void> _handleOnboardingFinished() async {
    final hasConsent = await _consentService.hasValidConsent();
    if (!mounted) return;
    setState(() {
      _showOnboarding = false;
      _hasConsent = hasConsent;
    });
    if (hasConsent) {
      await _setupLiveNotificationListener();
      await _recheckAllPermissions();
    }
    _triggerReload();
  }

  void _handleConsentWithdrawn() {
    _smsService.stopLiveListener();
    _notificationService.stopLiveListener();
    _notificationService.onAllowlistedNotificationSeen = null;
    if (mounted) {
      setState(() {
        _hasConsent = false;
      });
    }
  }

  void _handleAllDataWiped() {
    _smsService.stopLiveListener();
    _notificationService.stopLiveListener();
    _notificationService.onAllowlistedNotificationSeen = null;
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _profile = UserProfile.empty;
      _accounts = const <UserAccount>[];
      _isLocked = false;
      _hasConsent = false;
      _showOnboarding = true;
      _onboardingStep = 0;
      _selectedTabIndex = 0;
      _filterDayForTransactions = null;
      _hasSmsPermission = false;
      _smsPermanentlyDenied = false;
      _hasCheckedInitialPermissions = false;
      _bannerMissingText = null;
      _bannerDismissed = false;
      _lastMissingSignature = null;
      _showListenerDisabledCard = false;
      _listenerSilent7Days = false;
      _showListenerSuggestionCard = false;
      _showCaptureGapCard = false;
      _latestGapSmsAt = null;
      _newestInboxBankSmsAt = null;
      _sameRunBackfillIds.clear();
      _activeBalanceGaps = const <BalanceGapEvent>[];
      _refreshKey++;
    });
  }

  Future<void> _openPermissionsScreen() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PermissionsStatusScreen(
          smsService: _smsService,
          notificationService: _notificationService,
          repository: _repository,
          onboardingService: _onboardingService,
          onRunInitialBackfill: _runInitial180dBackfillFromOnboarding,
          onPermissionsUpdated: () {
            _recheckAllPermissions();
          },
        ),
      ),
    );
    await _recheckAllPermissions();
  }

  Future<void> _runInitial180dBackfillIfNeeded() async {
    if (_repository is SqliteTransactionRepository) {
      try {
        final db = await AppDatabase.instance.database;
        final rows = await db.query(
          AppDatabase.tableMetadata,
          where: 'key = ?',
          whereArgs: ['backfill_180d_completed'],
        );
        if (rows.isEmpty) {
          final scanStart = DateTime.now().millisecondsSinceEpoch;
          await _runBackfill(days: AppConstants.defaultBackfillDays);
          await db.insert(AppDatabase.tableMetadata, {
            'key': 'backfill_180d_completed',
            'value': DateTime.now().toIso8601String(),
          });
          await db.insert(
            AppDatabase.tableMetadata,
            {
              'key': 'last_synced_timestamp',
              'value': scanStart.toString(),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        } else {
          await _runIncrementalInboxSafetyNet();
        }
      } catch (_) {
        // Ignore table metadata errors
      }
    }
  }

  Future<void> _runIncrementalInboxSafetyNet() async {
    if (_repository is! SqliteTransactionRepository || _isBackfilling) return;
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        where: 'key = ?',
        whereArgs: ['last_synced_timestamp'],
        limit: 1,
      );
      if (rows.isEmpty) return;

      final lastSyncedMs = int.tryParse(rows.first['value'] as String? ?? '');
      if (lastSyncedMs == null || lastSyncedMs <= 0) return;

      // Safety margin of 60s handles clock/SMS delivery skew; dedupe_hash + upi_ref prevents duplicates.
      final sinceMs = (lastSyncedMs - 60000).clamp(0, lastSyncedMs);
      final scanStartedMs = DateTime.now().millisecondsSinceEpoch;
      final result = await _smsService.runBackfill(
        sinceTimestamp: sinceMs,
        repository: _repository,
        consentService: _consentService,
        updateDiagnostics: false,
      );
      _sameRunBackfillIds.addAll(result.insertedTransactionIds);
      if (result.newestBankSmsTimestamp != null) {
        _newestInboxBankSmsAt = result.newestBankSmsTimestamp;
      }
      await db.insert(
        AppDatabase.tableMetadata,
        {
          'key': 'last_backfill_at',
          'value': DateTime.now().millisecondsSinceEpoch.toString(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await db.insert(
        AppDatabase.tableMetadata,
        {
          'key': 'last_synced_timestamp',
          'value': scanStartedMs.toString(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (result.insertedCount > 0) {
        _triggerReload();
      }
    } catch (_) {
      // Non-fatal safety net
    }
  }

  void _setupLiveListener() {
    _smsService.startLiveListener((tx) async {
      await SmsService.safeInsertWithRetry(
        _repository,
        tx.copyWith(captureSource: TransactionCaptureSource.receiver),
      );
      _triggerReload();
      await _evaluateCaptureGap();
      await _evaluateBalanceGaps();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('New payment detected: ${tx.formattedAmount} (${tx.displayMerchant})'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    });
  }

  Future<void> _setupLiveNotificationListener() async {
    await _notificationService.syncCaptureSettingToNative();
    _notificationService.onAllowlistedNotificationSeen = (receivedAt) async {
      await _promptStateStore.setLastPaymentNotificationSeenAt(_now());
      await _recheckAllPermissions(skipInitialBackfill: true);
    };
    _notificationService.startLiveListener((tx) async {
      await _promptStateStore.setLastPaymentNotificationSeenAt(_now());
      await SmsService.safeInsertWithRetry(
        _repository,
        tx.copyWith(captureSource: TransactionCaptureSource.receiver),
      );
      _triggerReload();
      await _recheckAllPermissions(skipInitialBackfill: true);
      await _evaluateCaptureGap();
      await _evaluateBalanceGaps();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Payment notification: ${tx.formattedAmount} (${tx.displayMerchant})'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    });
  }

  void _triggerReload() {
    if (mounted) {
      setState(() => _refreshKey++);
    }
  }

  Future<void> _runBackfill({int? days}) async {
    if (_isBackfilling) return;
    setState(() => _isBackfilling = true);

    final backfillDays = days ?? AppConstants.defaultBackfillDays;
    final result = await _smsService.runBackfill(
      days: backfillDays,
      repository: _repository,
      consentService: _consentService,
    );
    _sameRunBackfillIds.addAll(result.insertedTransactionIds);
    if (_repository is SqliteTransactionRepository) {
      try {
        final db = await AppDatabase.instance.database;
        await db.insert(
          AppDatabase.tableMetadata,
          {
            'key': 'last_backfill_at',
            'value': DateTime.now().millisecondsSinceEpoch.toString(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } catch (_) {}
    }

    _triggerReload();

    if (mounted) {
      setState(() => _isBackfilling = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.insertedCount > 0
                ? 'Backfill complete: Imported ${result.insertedCount} new transactions (${result.duplicateCount} duplicates skipped).'
                : 'Backfill complete: Scanned ${result.totalScanned} messages (${result.duplicateCount} already imported).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _requestSmsPermissions() {
    SmsPermissionRationaleScreen.show(
      context,
      smsService: _smsService,
      onPermissionGranted: () async {
        setState(() => _hasSmsPermission = true);
        _setupLiveListener();
        await _runBackfill();
      },
    );
  }

  Future<void> _seedSampleTransactions() async {
    final now = DateTime.now();
    final samples = [
      Transaction(
        amount: 45000, // ₹450.00
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        accountHint: 'XX4589',
        timestamp: now.subtract(const Duration(minutes: 45)),
        rawText:
            'HDFC Bank: Rs 450.00 debited from A/c XX4589 to SWIGGY UPI:429811223344 on 25-OCT-26.',
        sourceType: TransactionSourceType.sms,
        category: 'seed',
        upiRef: '429811223344',
      ),
      Transaction(
        amount: 2500000, // ₹25,000.00
        direction: TransactionDirection.credit,
        merchant: 'Acme Corp Salary',
        accountHint: 'XX1234',
        timestamp: now.subtract(const Duration(hours: 4)),
        rawText:
            'SBI: A/c XX1234 credited by Rs 25000.00 on 25-OCT-26 by transfer from ACME CORP UPI Ref 429855667788.',
        sourceType: TransactionSourceType.sms,
        category: 'seed',
        upiRef: '429855667788',
      ),
      Transaction(
        amount: 129900, // ₹1,299.00
        direction: TransactionDirection.debit,
        merchant: 'Amazon India',
        accountHint: 'XX7711',
        timestamp: now.subtract(const Duration(days: 1, hours: 2)),
        rawText:
            'ICICI Bank: Debited INR 1,299.00 from A/c XX7711 at Amazon. UPI Ref 429899001122.',
        sourceType: TransactionSourceType.sms,
        category: 'seed',
        upiRef: '429899001122',
      ),
      Transaction(
        amount: 50000, // ₹500.00
        direction: TransactionDirection.debit,
        merchant: 'ATM Cash Withdrawal',
        accountHint: 'XX9002',
        timestamp: now.subtract(const Duration(days: 2)),
        rawText:
            'Axis Bank: Rs. 500.00 withdrawn from ATM A/c XX9002 on 23-OCT-26.',
        sourceType: TransactionSourceType.sms,
        category: 'seed',
        upiRef: null,
      ),
    ];

    int insertedCount = 0;
    for (final tx in samples) {
      final id = await _repository.insert(tx);
      if (id != null) insertedCount++;
    }

    _triggerReload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            insertedCount > 0
                ? 'Seeded $insertedCount sample transactions successfully.'
                : 'Sample transactions already exist (deduplicated).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _refreshProfileAndData({bool reclassifyTransactions = false}) async {
    final profile = await _profileRepository.getProfile();
    final accounts = await _profileRepository.listAccounts();
    if (reclassifyTransactions) {
      await _repository.reparseStoredTransactions(
        userDisplayName: profile.displayName,
        userAccounts: accounts,
      );
    }
    if (mounted) {
      setState(() {
        _profile = profile;
        _accounts = accounts;
        _refreshKey++;
      });
    }
  }

  void _openProfileScreen() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProfileScreen(
          profileRepository: _profileRepository,
          transactionRepository: _repository,
          smsService: _smsService,
          notificationService: _notificationService,
          appLockService: _appLockService,
          onboardingService: _onboardingService,
          consentService: _consentService,
          privacyDataService: _privacyDataService,
          budgetRepository: _budgetRepository,
          onRunInitialBackfill: _runInitial180dBackfillFromOnboarding,
          onProfileUpdated: _refreshProfileAndData,
          onConsentChanged: () async {
            final granted = await _consentService.hasValidConsent();
            if (!mounted) return;
            setState(() => _hasConsent = granted);
            if (granted) {
              await _setupLiveNotificationListener();
              await _recheckAllPermissions(skipInitialBackfill: true);
            } else {
              _smsService.stopLiveListener();
              _notificationService.stopLiveListener();
            }
          },
          onAllDataDeleted: _handleAllDataWiped,
        ),
      ),
    ).then((_) {
      if (mounted && _hasConsent) {
        _recheckAllPermissions();
      }
    });
  }

  Widget _buildPermissionWarningBanner(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    return Container(
      key: const Key('home_permission_banner'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: c.warningBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: c.warning.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 18,
            color: c.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _bannerMissingText ?? '',
              style: theme.textTheme.bodySmall?.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 4),
          TextButton(
            onPressed: _openPermissionsScreen,
            style: TextButton.styleFrom(
              foregroundColor: c.warning,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: const Size(0, 32),
            ),
            child: const Text('Fix'),
          ),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: () {
              setState(() => _bannerDismissed = true);
            },
            icon: Icon(
              Icons.close_rounded,
              size: 16,
              color: c.textSecondary,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
        ],
      ),
    );
  }

  Widget _buildListenerSuggestionCard(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    return Container(
      key: const Key('home_listener_suggestion_card'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.borderHairline, width: 1),
      ),
      child: Row(
        children: [
          Icon(
            Icons.notifications_active_outlined,
            size: 18,
            color: c.accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Catch payments with no bank SMS too — enable Payment App Access.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 4),
          TextButton(
            key: const Key('home_listener_card_enable'),
            onPressed: _openPermissionsScreen,
            style: TextButton.styleFrom(
              foregroundColor: c.accent,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: const Size(0, 32),
            ),
            child: const Text('Enable'),
          ),
          IconButton(
            key: const Key('home_listener_card_dismiss'),
            tooltip: 'Dismiss',
            onPressed: () async {
              await _promptStateStore.setListenerPromptDismissedAt(_now());
              if (mounted) {
                setState(() => _showListenerSuggestionCard = false);
              }
            },
            icon: Icon(
              Icons.close_rounded,
              size: 16,
              color: c.textSecondary,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
        ],
      ),
    );
  }

  Widget _buildListenerDisabledCard(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    return Container(
      key: const Key('home_listener_disabled_card'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.warningBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: c.warning.withValues(alpha: 0.4),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.notifications_off_outlined,
            size: 18,
            color: c.warning,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _listenerSilent7Days
                  ? 'No payment app notifications seen in 7 days — check access.'
                  : 'Payment app access is off — small payments under ₹500 may be missed.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w500,
              ),
              softWrap: true,
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            key: const Key('home_listener_open_settings_button'),
            onPressed: () async {
              await _notificationService.openNotificationListenerSettings();
              await _recheckAllPermissions();
            },
            style: TextButton.styleFrom(
              foregroundColor: c.warning,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: const Size(0, 32),
            ),
            child: const Text('Settings'),
          ),
        ],
      ),
    );
  }

  Widget _buildCaptureGapCard(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    return Container(
      key: const Key('home_capture_gap_card'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
      decoration: BoxDecoration(
        color: c.warningBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: c.warning.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.schedule_outlined,
                size: 18,
                color: c.warning,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: _openBackgroundReliabilityScreen,
                  child: Text(
                    'Some payments were captured late. Improve background reliability',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              IconButton(
                key: const Key('home_capture_gap_card_dismiss'),
                tooltip: 'Dismiss',
                onPressed: () async {
                  await _promptStateStore.setCaptureGapDismissed(
                    dismissedAt: _now(),
                    gapSmsAt: _latestGapSmsAt ?? _now(),
                  );
                  if (mounted) {
                    setState(() => _showCaptureGapCard = false);
                  }
                },
                icon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: c.textSecondary,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ],
          ),
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                key: const Key('home_capture_gap_card_action'),
                onPressed: _openBackgroundReliabilityScreen,
                style: TextButton.styleFrom(
                  foregroundColor: c.warning,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('Guide'),
              ),
              TextButton(
                key: const Key('home_capture_gap_battery_button'),
                onPressed: () => _smsService.openBatteryOptimizationSettings(),
                style: TextButton.styleFrom(
                  foregroundColor: c.textPrimary,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('Battery settings'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _dismissBalanceGap(BalanceGapEvent gap) async {
    await _balanceGapStore.dismissGap(gap);
    if (mounted) {
      setState(() {
        _activeBalanceGaps = _activeBalanceGaps
            .where((g) => g.dedupeKey != gap.dedupeKey)
            .toList();
      });
    }
  }

  Future<void> _openManualTransactionFromGap(BalanceGapEvent gap) async {
    final added = await ManualTransactionSheet.show(
      context,
      repository: _repository,
      initialAmountPaise: gap.gapAmountPaise,
      initialDate: gap.windowEnd,
      initialAccountHint: 'XX${gap.accountSuffix}',
      initialDirection: gap.direction == BalanceGapDirection.rose
          ? TransactionDirection.credit
          : TransactionDirection.debit,
    );
    if (added == true) {
      _triggerReload();
      await _evaluateBalanceGaps();
      await _budgetRepository.refreshAndNotify();
    }
  }

  Future<void> _showBalanceGapDetailsDialog(
    BuildContext context,
    BalanceGapEvent gap,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final c = dialogContext.colors;
        return AlertDialog(
          key: const Key('home_balance_gap_explanation_dialog'),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          title: const Text('Untracked spend details'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  gap.homeCardTitle,
                  style: Theme.of(dialogContext).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Likely reason: your bank skipped the SMS alert for small payments, or the payment app notification was off during this window.',
                  style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                        color: c.textSecondary,
                        height: 1.45,
                      ),
                ),
                const SizedBox(height: 10),
                Text(
                  gap.summaryMessage,
                  style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                        color: c.textSecondary,
                        height: 1.4,
                      ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _openManualTransactionFromGap(gap);
              },
              child: const Text('Add payment'),
            ),
            FilledButton(
              key: const Key('home_balance_gap_dialog_dismiss_button'),
              onPressed: () async {
                Navigator.of(dialogContext).pop();
                await _dismissBalanceGap(gap);
              },
              child: const Text('Dismiss'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBalanceGapCard(BuildContext context, BalanceGapEvent gap) {
    final c = context.colors;
    final theme = Theme.of(context);
    final message = gap.homeCardTitle;

    return Container(
      key: const Key('home_balance_gap_card'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.borderHairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('home_balance_gap_card_tap'),
              onTap: () => _showBalanceGapDetailsDialog(context, gap),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.account_balance_wallet_outlined,
                        size: 18,
                        color: c.warning,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        message,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: c.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 6,
            children: [
              TextButton(
                key: const Key('home_balance_gap_add_button'),
                onPressed: () => _openManualTransactionFromGap(gap),
                style: TextButton.styleFrom(
                  foregroundColor: c.accent,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('Add payment'),
              ),
              TextButton(
                key: const Key('home_balance_gap_dismiss_button'),
                onPressed: () => _dismissBalanceGap(gap),
                style: TextButton.styleFrom(
                  foregroundColor: c.textSecondary,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('Dismiss'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openBackgroundReliabilityScreen() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BackgroundReliabilityScreen(smsService: _smsService),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.colors;

    if (_isCheckingInitialLock) {
      return Scaffold(
        backgroundColor: c.background,
        body: const SizedBox.shrink(),
      );
    }

    if (_isLocked) {
      return LockScreen(
        appLockService: _appLockService,
        onUnlocked: () {
          if (mounted) {
            setState(() => _isLocked = false);
          }
        },
        onBiometricPromptStateChanged: (active) {
          _isBiometricPromptActive = active;
        },
      );
    }

    if (_showOnboarding) {
      return OnboardingScreen(
        smsService: _smsService,
        notificationService: _notificationService,
        onboardingService: _onboardingService,
        consentService: _consentService,
        initialStep: _onboardingStep,
        listenerRequiredOverride: widget.listenerRequiredOverride,
        onRunInitialBackfill: _runInitial180dBackfillFromOnboarding,
        onFinished: _handleOnboardingFinished,
      );
    }

    if (!_hasConsent) {
      return PrivacyConsentScreen(
        consentService: _consentService,
        onAgreed: () async {
          final profile = await _profileRepository.getProfile();
          final accounts = await _profileRepository.listAccounts();
          if (!mounted) return;
          setState(() {
            _profile = profile;
            _accounts = accounts;
            _hasConsent = true;
          });
          await _runPostConsentStartupTasks(
            profile: profile,
            accounts: accounts,
            skipInitialBackfill: true,
          );
          _triggerReload();
        },
      );
    }

    if (_effectiveEnforceSmsGate &&
        _hasCheckedInitialPermissions &&
        !_hasSmsPermission) {
      return SmsRequiredBlockerScreen(
        permanentlyDenied: _smsPermanentlyDenied,
        onAllow: () async {
          final granted = await _smsService.requestPermissions();
          await _recheckAllPermissions();
          if (granted && mounted) {
            _triggerReload();
          }
        },
        onOpenSettings: () async {
          await _smsService.openAppSettings();
          await _recheckAllPermissions();
        },
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.borderHairline, width: 1),
              ),
              child: Icon(
                Icons.account_balance_wallet_outlined,
                size: 18,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            const Flexible(
              child: Text(
                AppConstants.appName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              tooltip: 'Profile',
              onPressed: _openProfileScreen,
              icon: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: c.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.borderHairline, width: 1),
                ),
                alignment: Alignment.center,
                child: _profile.hasName
                    ? Text(
                        _profile.initials,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      )
                    : Icon(
                        Icons.person_outline_rounded,
                        size: 18,
                        color: c.textPrimary,
                      ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isBackfilling)
            LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: c.silverLight,
              valueColor: AlwaysStoppedAnimation<Color>(c.accent),
            ),
          if (_selectedTabIndex == 0 &&
              _effectiveListenerRequired &&
              _bannerMissingText != null &&
              !_bannerDismissed)
            _buildPermissionWarningBanner(context),
          if (_selectedTabIndex == 0 && _showListenerDisabledCard)
            _buildListenerDisabledCard(context),
          if (_selectedTabIndex == 0 && _showListenerSuggestionCard)
            _buildListenerSuggestionCard(context),
          if (_selectedTabIndex == 0 && _showCaptureGapCard)
            _buildCaptureGapCard(context),
          if (_selectedTabIndex == 0 && _activeBalanceGaps.isNotEmpty)
            _buildBalanceGapCard(context, _activeBalanceGaps.first),
          Expanded(
            child: IndexedStack(
              index: _selectedTabIndex,
              children: [
                // Tab 0: Home
                HomeView(
                  key: ValueKey('home_view_$_refreshKey'),
                  repository: _repository,
                  analyticsRepository: _analyticsRepository,
                  hasSmsPermission: _hasSmsPermission,
                  userProfile: _profile,
                  budgetRepository: _budgetRepository,
                  onEditBudgetRequested: () {
                    BudgetEditorSheet.show(
                      context,
                      budgetRepository: _budgetRepository,
                      smsService: _smsService,
                    );
                  },
                  onPermissionRequested: _requestSmsPermissions,
                  onBackfillRequested: _runBackfill,
                  onSeedRequested: _seedSampleTransactions,
                  onDaySelected: (day) {
                    setState(() {
                      _filterDayForTransactions = day;
                      _selectedTabIndex = 1; // switch to Transactions tab
                    });
                  },
                ),
                // Tab 1: Transactions
                TransactionsView(
                  key: ValueKey('tx_view_${_refreshKey}_$_filterDayForTransactions'),
                  repository: _repository,
                  filterDay: _filterDayForTransactions,
                  userAccounts: _accounts,
                  onTransactionChanged: _triggerReload,
                ),
                // Tab 2: Insights
                InsightsView(
                  key: ValueKey('insights_view_$_refreshKey'),
                  analyticsRepository: _analyticsRepository,
                  repository: _repository,
                  monthStartDay: _profile.monthStartDay,
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _RautrexBottomBar(
        selectedIndex: _selectedTabIndex,
        onSelected: (idx) {
          setState(() {
            if (idx != 1) {
              _filterDayForTransactions = null;
            }
            _selectedTabIndex = idx;
          });
        },
      ),
    );
  }
}

class _RautrexBottomBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _RautrexBottomBar({
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final items = const [
      (icon: Icons.home_outlined, label: 'Home'),
      (icon: Icons.receipt_long_outlined, label: 'Transactions'),
      (icon: Icons.insights_outlined, label: 'Insights'),
    ];

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(
          top: BorderSide(color: c.borderHairline, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: List.generate(items.length, (i) {
              final item = items[i];
              final isSelected = selectedIndex == i;
              return Expanded(
                child: InkWell(
                  onTap: () => onSelected(i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        item.icon,
                        size: 22,
                        color: isSelected ? c.accent : c.silverDark,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontSize: 11,
                              fontWeight:
                                  isSelected ? FontWeight.w600 : FontWeight.w500,
                              color: isSelected ? c.accent : c.textSecondary,
                            ),
                      ),
                      const SizedBox(height: 3),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        width: isSelected ? 4 : 0,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isSelected ? c.accent : AppColors.transparent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
