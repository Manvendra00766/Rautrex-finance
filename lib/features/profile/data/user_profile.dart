import 'package:flutter/foundation.dart';

@immutable
class UserProfile {
  final int id;
  final String? displayName;
  final int? monthlyIncomePaise;
  final int? salaryDay;
  final int monthStartDay;
  final bool appLockEnabled;
  final DateTime? updatedAt;

  const UserProfile({
    this.id = 1,
    this.displayName,
    this.monthlyIncomePaise,
    this.salaryDay,
    this.monthStartDay = 1,
    this.appLockEnabled = false,
    this.updatedAt,
  });

  static const UserProfile empty = UserProfile();

  bool get hasName => displayName != null && displayName!.trim().isNotEmpty;

  /// Returns 1-2 uppercase initials derived from [displayName], or empty string if unset.
  String get initials {
    if (!hasName) return '';
    final parts = displayName!
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '';
    if (parts.length == 1) {
      return parts[0][0].toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  UserProfile copyWith({
    int? id,
    Object? displayName = _sentinel,
    Object? monthlyIncomePaise = _sentinel,
    Object? salaryDay = _sentinel,
    int? monthStartDay,
    bool? appLockEnabled,
    Object? updatedAt = _sentinel,
  }) {
    return UserProfile(
      id: id ?? this.id,
      displayName: identical(displayName, _sentinel)
          ? this.displayName
          : displayName as String?,
      monthlyIncomePaise: identical(monthlyIncomePaise, _sentinel)
          ? this.monthlyIncomePaise
          : monthlyIncomePaise as int?,
      salaryDay: identical(salaryDay, _sentinel)
          ? this.salaryDay
          : salaryDay as int?,
      monthStartDay: monthStartDay ?? this.monthStartDay,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      updatedAt: identical(updatedAt, _sentinel)
          ? this.updatedAt
          : updatedAt as DateTime?,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': 1,
      'display_name': displayName,
      'monthly_income_paise': monthlyIncomePaise,
      'salary_day': salaryDay,
      'month_start_day': monthStartDay.clamp(1, 28),
      'app_lock_enabled': appLockEnabled ? 1 : 0,
      'updated_at': (updatedAt ?? DateTime.now()).millisecondsSinceEpoch,
    };
  }

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    final startDayRaw = map['month_start_day'] as int? ?? 1;
    final updatedMs = map['updated_at'] as int?;
    return UserProfile(
      id: map['id'] as int? ?? 1,
      displayName: map['display_name'] as String?,
      monthlyIncomePaise: map['monthly_income_paise'] as int?,
      salaryDay: map['salary_day'] as int?,
      monthStartDay: startDayRaw.clamp(1, 28),
      appLockEnabled: (map['app_lock_enabled'] as int? ?? 0) == 1,
      updatedAt: updatedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(updatedMs)
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserProfile &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          displayName == other.displayName &&
          monthlyIncomePaise == other.monthlyIncomePaise &&
          salaryDay == other.salaryDay &&
          monthStartDay == other.monthStartDay &&
          appLockEnabled == other.appLockEnabled &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode =>
      id.hashCode ^
      displayName.hashCode ^
      monthlyIncomePaise.hashCode ^
      salaryDay.hashCode ^
      monthStartDay.hashCode ^
      appLockEnabled.hashCode ^
      updatedAt.hashCode;
}

const Object _sentinel = Object();
