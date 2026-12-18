import 'dart:async';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_notification_channel.dart';
import 'package:rautrex_test/features/budget/domain/budget_models.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';

abstract class BudgetRepository {
  Stream<BudgetStatus> watchBudgetStatus();
  BudgetStatus get currentStatus;

  Future<BudgetSettings> getSettings();
  Future<BudgetAlertState> getAlertState(String periodKey);

  Future<BudgetStatus> getBudgetStatus({DateTime? now});
  Future<BudgetStatus> refreshAndNotify({DateTime? now});

  Future<void> saveBudget({
    required int monthlyBudgetPaise,
    required bool notificationsEnabled,
    required int alertAtPercent,
  });

  Future<void> removeBudget();
  Future<void> resetAfterWipe();
  void dispose();
}

abstract class _BaseBudgetRepository implements BudgetRepository {
  final TransactionRepository transactionRepository;
  final ProfileRepository profileRepository;
  final BudgetNotificationChannel notificationChannel;
  final DateTime Function() nowProvider;

  final StreamController<BudgetStatus> _statusController =
      StreamController<BudgetStatus>.broadcast();
  BudgetStatus _currentStatus = BudgetStatus.empty();
  StreamSubscription<void>? _txSub;
  StreamSubscription<UserProfile>? _profileSub;
  StreamSubscription<List<UserAccount>>? _accountsSub;
  Future<BudgetStatus>? _inFlightRefresh;
  bool _disposed = false;

  _BaseBudgetRepository({
    required this.transactionRepository,
    required this.profileRepository,
    BudgetNotificationChannel? notificationChannel,
    DateTime Function()? nowProvider,
  })  : notificationChannel =
            notificationChannel ?? const BudgetNotificationChannel(),
        nowProvider = nowProvider ?? DateTime.now {
    _txSub = transactionRepository.changes.listen((_) {
      refreshAndNotify();
    });
    _profileSub = profileRepository.watchProfile().listen((_) {
      refreshAndNotify();
    });
    _accountsSub = profileRepository.watchAccounts().listen((_) {
      refreshAndNotify();
    });
  }

  @override
  Stream<BudgetStatus> watchBudgetStatus() => _statusController.stream;

  @override
  BudgetStatus get currentStatus => _currentStatus;

  Future<void> persistSettings(BudgetSettings settings);
  Future<BudgetAlertState> readAlertState(String periodKey);
  Future<void> persistAlertState(BudgetAlertState state);

  @override
  Future<BudgetStatus> getBudgetStatus({DateTime? now}) {
    return refreshAndNotify(now: now);
  }

  @override
  Future<BudgetStatus> refreshAndNotify({DateTime? now}) {
    final active = _inFlightRefresh;
    if (active != null && now == null) return active;

    final future = _doRefresh(now: now).whenComplete(() {
      if (now == null) {
        _inFlightRefresh = null;
      }
    });
    if (now == null) {
      _inFlightRefresh = future;
    }
    return future;
  }

  Future<BudgetStatus> _doRefresh({DateTime? now}) async {
    if (_disposed) return _currentStatus;
    try {
      final effectiveNow = now ?? nowProvider();
      final settings = await getSettings();
      final profile = await profileRepository.getProfile();
      final accounts = await profileRepository.listAccounts();
      if (_disposed) return _currentStatus;

    final provisionalStatus = BudgetCalculator.computeStatus(
      settings: settings,
      transactions: const [],
      monthStartDay: profile.monthStartDay,
      now: effectiveNow,
    );

    final periodTransactions = await transactionRepository.getByDateRange(
      provisionalStatus.periodStart,
      provisionalStatus.periodEnd,
    );

    final status = BudgetCalculator.computeStatus(
      settings: settings,
      transactions: periodTransactions,
      monthStartDay: profile.monthStartDay,
      now: effectiveNow,
      userDisplayName: profile.displayName,
      userAccounts: accounts,
    );

    if (!status.hasBudget) {
      final emptyAlert = BudgetAlertState(periodKey: status.periodKey);
      await persistAlertState(emptyAlert);
      await notificationChannel.syncBudgetState(
        status: status,
        alertState: emptyAlert,
        monthStartDay: profile.monthStartDay,
      );
      await notificationChannel.cancelAllBudgetNotifications();
      _emitStatus(status);
      return status;
    }

    var alertState = await readAlertState(status.periodKey);
    final nativeMirror = await notificationChannel.readMirroredAlertFlags();
    if (nativeMirror != null && nativeMirror.periodKey == status.periodKey) {
      final syncedWarned = alertState.warned || nativeMirror.warned;
      final syncedExceeded = alertState.exceeded || nativeMirror.exceeded;
      if (syncedWarned != alertState.warned ||
          syncedExceeded != alertState.exceeded) {
        alertState = alertState.copyWith(
          warned: syncedWarned,
          exceeded: syncedExceeded,
        );
        await persistAlertState(alertState);
      }
    }

    final transition = BudgetCalculator.evaluateAlertTransition(
      status: status,
      currentAlertState: alertState,
    );
    alertState = transition.nextState;
    await persistAlertState(alertState);

    await notificationChannel.syncBudgetState(
      status: status,
      alertState: alertState,
      monthStartDay: profile.monthStartDay,
    );

    if (transition.trigger != null && status.notificationsEnabled) {
      await notificationChannel.fireBudgetAlert(
        trigger: transition.trigger!,
        spentPaise: status.spent,
        budgetPaise: status.budget!,
        alertPercent: status.alertAtPercent,
      );
    } else if (!status.notificationsEnabled) {
      await notificationChannel.cancelAllBudgetNotifications();
    }

      _emitStatus(status);
      return status;
    } catch (_) {
      // Safe if a stream triggers mid-wipe or after repository teardown.
      return _currentStatus;
    }
  }

  void _emitStatus(BudgetStatus status) {
    _currentStatus = status;
    if (!_disposed && !_statusController.isClosed) {
      _statusController.add(status);
    }
  }

  @override
  Future<void> saveBudget({
    required int monthlyBudgetPaise,
    required bool notificationsEnabled,
    required int alertAtPercent,
  }) async {
    if (monthlyBudgetPaise <= 0) {
      throw ArgumentError('Monthly budget must be greater than zero');
    }
    final normalizedPercent = alertAtPercent.clamp(1, 100);
    final newSettings = BudgetSettings(
      monthlyBudgetPaise: monthlyBudgetPaise,
      notificationsEnabled: notificationsEnabled,
      alertAtPercent: normalizedPercent,
    );

    await persistSettings(newSettings);

    // Compute current spend cleanly from DB to reconcile alert re-firing rules
    // (e.g. if budget was raised above current spend, allow re-firing).
    final profile = await profileRepository.getProfile();
    final accounts = await profileRepository.listAccounts();
    final effectiveNow = nowProvider();
    final provisional = BudgetCalculator.computeStatus(
      settings: newSettings,
      transactions: const [],
      monthStartDay: profile.monthStartDay,
      now: effectiveNow,
    );
    final periodTxns = await transactionRepository.getByDateRange(
      provisional.periodStart,
      provisional.periodEnd,
    );
    final currentSpent = BudgetCalculator.computePeriodSpent(
      transactions: periodTxns,
      periodStart: provisional.periodStart,
      periodEnd: provisional.periodEnd,
      userDisplayName: profile.displayName,
      userAccounts: accounts,
    );

    final existingAlertState = await readAlertState(provisional.periodKey);
    final reconciledAlert = BudgetCalculator.reconcileAlertStateForEditedBudget(
      existingState: existingAlertState,
      periodKey: provisional.periodKey,
      newBudgetPaise: monthlyBudgetPaise,
      newAlertAtPercent: normalizedPercent,
      currentSpentPaise: currentSpent,
    );
    await persistAlertState(reconciledAlert);

    await notificationChannel.syncBudgetState(
      status: BudgetCalculator.computeStatus(
        settings: newSettings,
        transactions: periodTxns,
        monthStartDay: profile.monthStartDay,
        now: effectiveNow,
        userDisplayName: profile.displayName,
        userAccounts: accounts,
      ),
      alertState: reconciledAlert,
      monthStartDay: profile.monthStartDay,
    );

    await refreshAndNotify(now: effectiveNow);
  }

  @override
  Future<void> removeBudget() async {
    final current = await getSettings();
    final cleared = current.copyWith(monthlyBudgetPaise: null);
    await persistSettings(cleared);
    await notificationChannel.cancelAllBudgetNotifications();
    await refreshAndNotify();
  }

  @override
  Future<void> resetAfterWipe() async {
    await notificationChannel.cancelAllBudgetNotifications();
    _emitStatus(BudgetStatus.empty());
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _txSub?.cancel();
    _profileSub?.cancel();
    _accountsSub?.cancel();
    _statusController.close();
  }
}

class SqliteBudgetRepository extends _BaseBudgetRepository {
  final AppDatabase _dbProvider;

  SqliteBudgetRepository({
    AppDatabase? dbProvider,
    required super.transactionRepository,
    required super.profileRepository,
    super.notificationChannel,
    super.nowProvider,
  }) : _dbProvider = dbProvider ?? AppDatabase.instance;

  @override
  Future<BudgetSettings> getSettings() async {
    final db = await _dbProvider.database;
    final rows = await db.query(
      AppDatabase.tableBudgetSettings,
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (rows.isEmpty) return BudgetSettings.empty;
    return BudgetSettings.fromMap(rows.first);
  }

  @override
  Future<void> persistSettings(BudgetSettings settings) async {
    final db = await _dbProvider.database;
    await db.insert(
      AppDatabase.tableBudgetSettings,
      settings.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<BudgetAlertState> getAlertState(String periodKey) =>
      readAlertState(periodKey);

  @override
  Future<BudgetAlertState> readAlertState(String periodKey) async {
    final db = await _dbProvider.database;
    final rows = await db.query(
      AppDatabase.tableBudgetAlertState,
      where: 'period_key = ?',
      whereArgs: [periodKey],
      limit: 1,
    );
    if (rows.isEmpty) {
      return BudgetAlertState(periodKey: periodKey);
    }
    return BudgetAlertState.fromMap(rows.first);
  }

  @override
  Future<void> persistAlertState(BudgetAlertState state) async {
    if (state.periodKey.isEmpty) return;
    final db = await _dbProvider.database;
    await db.insert(
      AppDatabase.tableBudgetAlertState,
      state.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

class InMemoryBudgetRepository extends _BaseBudgetRepository {
  BudgetSettings _settings;
  final Map<String, BudgetAlertState> _alertStates = <String, BudgetAlertState>{};

  InMemoryBudgetRepository({
    BudgetSettings initialSettings = BudgetSettings.empty,
    required super.transactionRepository,
    required super.profileRepository,
    super.notificationChannel,
    super.nowProvider,
  }) : _settings = initialSettings;

  @override
  Future<BudgetSettings> getSettings() async => _settings;

  @override
  Future<void> persistSettings(BudgetSettings settings) async {
    _settings = settings;
  }

  @override
  Future<BudgetAlertState> getAlertState(String periodKey) =>
      readAlertState(periodKey);

  @override
  Future<BudgetAlertState> readAlertState(String periodKey) async {
    return _alertStates[periodKey] ?? BudgetAlertState(periodKey: periodKey);
  }

  @override
  Future<void> persistAlertState(BudgetAlertState state) async {
    if (state.periodKey.isEmpty) return;
    _alertStates[state.periodKey] = state;
  }

  @override
  Future<void> resetAfterWipe() async {
    _settings = BudgetSettings.empty;
    _alertStates.clear();
    await super.resetAfterWipe();
  }
}
