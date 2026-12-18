import 'package:flutter/foundation.dart';
import 'package:rautrex_test/core/rules/transfer_rule.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/core/utils/period_utils.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';

enum BudgetHealthState {
  none,
  ok,
  warning,
  exceeded,
}

enum BudgetAlertTrigger {
  warning,
  exceeded,
}

@immutable
class BudgetSettings {
  final int? monthlyBudgetPaise;
  final bool notificationsEnabled;
  final int alertAtPercent;

  const BudgetSettings({
    this.monthlyBudgetPaise,
    this.notificationsEnabled = true,
    this.alertAtPercent = 80,
  });

  static const BudgetSettings empty = BudgetSettings();

  bool get hasBudget =>
      monthlyBudgetPaise != null && monthlyBudgetPaise! > 0;

  BudgetSettings copyWith({
    Object? monthlyBudgetPaise = _sentinel,
    bool? notificationsEnabled,
    int? alertAtPercent,
  }) {
    return BudgetSettings(
      monthlyBudgetPaise: identical(monthlyBudgetPaise, _sentinel)
          ? this.monthlyBudgetPaise
          : monthlyBudgetPaise as int?,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      alertAtPercent: alertAtPercent ?? this.alertAtPercent,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': 1,
      'monthly_budget_paise': monthlyBudgetPaise,
      'notifications_enabled': notificationsEnabled ? 1 : 0,
      'alert_at_percent': alertAtPercent,
    };
  }

  factory BudgetSettings.fromMap(Map<String, dynamic> map) {
    final rawBudget = map['monthly_budget_paise'] as int?;
    final rawPercent = map['alert_at_percent'] as int? ?? 80;
    return BudgetSettings(
      monthlyBudgetPaise: (rawBudget != null && rawBudget > 0) ? rawBudget : null,
      notificationsEnabled: (map['notifications_enabled'] as int? ?? 1) == 1,
      alertAtPercent: rawPercent.clamp(1, 100),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BudgetSettings &&
          monthlyBudgetPaise == other.monthlyBudgetPaise &&
          notificationsEnabled == other.notificationsEnabled &&
          alertAtPercent == other.alertAtPercent;

  @override
  int get hashCode =>
      Object.hash(monthlyBudgetPaise, notificationsEnabled, alertAtPercent);
}

const Object _sentinel = Object();

@immutable
class BudgetAlertState {
  final String periodKey;
  final bool warned;
  final bool exceeded;

  const BudgetAlertState({
    required this.periodKey,
    this.warned = false,
    this.exceeded = false,
  });

  BudgetAlertState copyWith({
    String? periodKey,
    bool? warned,
    bool? exceeded,
  }) {
    return BudgetAlertState(
      periodKey: periodKey ?? this.periodKey,
      warned: warned ?? this.warned,
      exceeded: exceeded ?? this.exceeded,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'period_key': periodKey,
      'warned': warned ? 1 : 0,
      'exceeded': exceeded ? 1 : 0,
    };
  }

  factory BudgetAlertState.fromMap(Map<String, dynamic> map) {
    return BudgetAlertState(
      periodKey: map['period_key'] as String? ?? '',
      warned: (map['warned'] as int? ?? 0) == 1,
      exceeded: (map['exceeded'] as int? ?? 0) == 1,
    );
  }
}

@immutable
class BudgetStatus {
  final int? budget;
  final int spent;
  final int remaining;
  final double percent;
  final DateTime periodStart;
  final DateTime periodEnd;
  final BudgetHealthState state;
  final int alertAtPercent;
  final bool notificationsEnabled;
  final String periodKey;
  final int daysLeft;
  final int? dailyAllowancePaise;

  const BudgetStatus({
    required this.budget,
    required this.spent,
    required this.remaining,
    required this.percent,
    required this.periodStart,
    required this.periodEnd,
    required this.state,
    this.alertAtPercent = 80,
    this.notificationsEnabled = true,
    this.periodKey = '',
    this.daysLeft = 1,
    this.dailyAllowancePaise,
  });

  factory BudgetStatus.empty({DateTime? now, int monthStartDay = 1}) {
    final effectiveNow = (now ?? DateTime.now()).toLocal();
    final window = PeriodUtils.budgetPeriodWindowFor(effectiveNow, monthStartDay);
    return BudgetStatus(
      budget: null,
      spent: 0,
      remaining: 0,
      percent: 0.0,
      periodStart: window.start,
      periodEnd: window.end,
      state: BudgetHealthState.none,
      periodKey: window.periodKey,
      daysLeft: PeriodUtils.budgetDaysLeft(effectiveNow, window.end),
      dailyAllowancePaise: null,
    );
  }

  bool get hasBudget => budget != null && budget! > 0;
  int get overBudgetPaise =>
      (budget != null && spent > budget!) ? (spent - budget!) : 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BudgetStatus &&
          budget == other.budget &&
          spent == other.spent &&
          remaining == other.remaining &&
          percent == other.percent &&
          periodStart == other.periodStart &&
          periodEnd == other.periodEnd &&
          state == other.state &&
          alertAtPercent == other.alertAtPercent &&
          notificationsEnabled == other.notificationsEnabled &&
          periodKey == other.periodKey &&
          daysLeft == other.daysLeft &&
          dailyAllowancePaise == other.dailyAllowancePaise;

  @override
  int get hashCode => Object.hash(
        budget,
        spent,
        remaining,
        percent,
        periodStart,
        periodEnd,
        state,
        alertAtPercent,
        notificationsEnabled,
        periodKey,
        daysLeft,
        dailyAllowancePaise,
      );
}

/// Single-source-of-truth pure Dart budget spend & threshold calculator.
class BudgetCalculator {
  BudgetCalculator._();

  static const List<int> alertThresholdOptions = <int>[70, 80, 90];

  /// Formats [paise] using Indian grouping, omitting `.00` for whole rupee values
  /// while retaining exact paise when non-zero (e.g. `₹10,000`, `₹3,200.50`).
  static String formatCompactRupees(int paise) {
    final full = CurrencyUtils.formatPaiseToRupees(paise);
    return full.endsWith('.00') ? full.substring(0, full.length - 3) : full;
  }

  /// Returns whether [tx] inside the period counts toward spending budget.
  /// Excludes credits/refunds, transfers, own-account moves, seed rows, and
  /// anything flagged non-spending.
  static bool countsTowardBudget(
    Transaction tx, {
    String? userDisplayName,
    List<UserAccount> userAccounts = const <UserAccount>[],
  }) {
    if (!tx.isDebit) return false;

    final catLower = tx.category?.trim().toLowerCase();
    if (catLower == 'seed') return false;

    if (tx.kind != TransactionKind.spend) return false;

    if (!tx.isManual) {
      if (TransferClassifier.hasTransferKeywords(tx.merchant, tx.rawText)) {
        return false;
      }
      if (TransferClassifier.matchesProfileTransfer(
        tx,
        userDisplayName: userDisplayName,
        userAccounts: userAccounts,
      )) {
        return false;
      }
    }

    return true;
  }

  /// Sums qualifying debit rows within `[periodStart, periodEnd)` in paise.
  static int computePeriodSpent({
    required Iterable<Transaction> transactions,
    required DateTime periodStart,
    required DateTime periodEnd,
    String? userDisplayName,
    List<UserAccount> userAccounts = const <UserAccount>[],
  }) {
    final startMs = periodStart.millisecondsSinceEpoch;
    final endMs = periodEnd.millisecondsSinceEpoch;
    int total = 0;

    for (final tx in transactions) {
      final ts = tx.timestamp.millisecondsSinceEpoch;
      if (ts < startMs || ts >= endMs) continue;
      if (countsTowardBudget(
        tx,
        userDisplayName: userDisplayName,
        userAccounts: userAccounts,
      )) {
        total += tx.amount;
      }
    }
    return total;
  }

  /// Computes full [BudgetStatus] for [now] using [settings], [transactions],
  /// and profile [monthStartDay].
  static BudgetStatus computeStatus({
    required BudgetSettings settings,
    required Iterable<Transaction> transactions,
    required int monthStartDay,
    DateTime? now,
    String? userDisplayName,
    List<UserAccount> userAccounts = const <UserAccount>[],
  }) {
    final effectiveNow = (now ?? DateTime.now()).toLocal();
    final window =
        PeriodUtils.budgetPeriodWindowFor(effectiveNow, monthStartDay);
    final daysLeft = PeriodUtils.budgetDaysLeft(effectiveNow, window.end);
    final spent = computePeriodSpent(
      transactions: transactions,
      periodStart: window.start,
      periodEnd: window.end,
      userDisplayName: userDisplayName,
      userAccounts: userAccounts,
    );

    final budget = settings.monthlyBudgetPaise;
    if (budget == null || budget <= 0) {
      return BudgetStatus(
        budget: null,
        spent: spent,
        remaining: 0,
        percent: 0.0,
        periodStart: window.start,
        periodEnd: window.end,
        state: BudgetHealthState.none,
        alertAtPercent: settings.alertAtPercent,
        notificationsEnabled: settings.notificationsEnabled,
        periodKey: window.periodKey,
        daysLeft: daysLeft,
        dailyAllowancePaise: null,
      );
    }

    final remaining = (budget - spent) > 0 ? (budget - spent) : 0;
    final percent = (spent * 100.0) / budget;
    final alertPct = settings.alertAtPercent.clamp(1, 100);

    final BudgetHealthState healthState;
    if (spent >= budget) {
      healthState = BudgetHealthState.exceeded;
    } else if (spent * 100 >= budget * alertPct) {
      healthState = BudgetHealthState.warning;
    } else {
      healthState = BudgetHealthState.ok;
    }

    final dailyAllowance =
        remaining > 0 && daysLeft > 0 ? (remaining ~/ daysLeft) : 0;

    return BudgetStatus(
      budget: budget,
      spent: spent,
      remaining: remaining,
      percent: double.parse(percent.toStringAsFixed(1)),
      periodStart: window.start,
      periodEnd: window.end,
      state: healthState,
      alertAtPercent: alertPct,
      notificationsEnabled: settings.notificationsEnabled,
      periodKey: window.periodKey,
      daysLeft: daysLeft,
      dailyAllowancePaise: dailyAllowance,
    );
  }

  /// Evaluates once-per-period warning and exceeded alerts for [status] against
  /// [currentAlertState]. Returns the alert to fire (if any) and the updated state.
  static ({BudgetAlertTrigger? trigger, BudgetAlertState nextState})
      evaluateAlertTransition({
    required BudgetStatus status,
    required BudgetAlertState currentAlertState,
  }) {
    final normalizedState = currentAlertState.periodKey == status.periodKey
        ? currentAlertState
        : BudgetAlertState(periodKey: status.periodKey);

    if (!status.hasBudget || status.state == BudgetHealthState.none) {
      return (trigger: null, nextState: normalizedState);
    }

    if (status.state == BudgetHealthState.exceeded) {
      if (!normalizedState.exceeded) {
        return (
          trigger: BudgetAlertTrigger.exceeded,
          nextState: normalizedState.copyWith(warned: true, exceeded: true),
        );
      }
      return (trigger: null, nextState: normalizedState);
    }

    if (status.state == BudgetHealthState.warning && !normalizedState.warned) {
      return (
        trigger: BudgetAlertTrigger.warning,
        nextState: normalizedState.copyWith(warned: true),
      );
    }

    return (trigger: null, nextState: normalizedState);
  }

  /// Adjusts stored alert flags when the user updates their budget amount or
  /// alert threshold so re-increasing a budget above current spend allows re-firing.
  static BudgetAlertState reconcileAlertStateForEditedBudget({
    required BudgetAlertState existingState,
    required String periodKey,
    required int newBudgetPaise,
    required int newAlertAtPercent,
    required int currentSpentPaise,
  }) {
    if (existingState.periodKey != periodKey) {
      return BudgetAlertState(periodKey: periodKey);
    }
    var warned = existingState.warned;
    var exceeded = existingState.exceeded;

    if (newBudgetPaise > currentSpentPaise) {
      exceeded = false;
      if (currentSpentPaise * 100 < newBudgetPaise * newAlertAtPercent) {
        warned = false;
      }
    }
    return BudgetAlertState(
      periodKey: periodKey,
      warned: warned,
      exceeded: exceeded,
    );
  }
}
