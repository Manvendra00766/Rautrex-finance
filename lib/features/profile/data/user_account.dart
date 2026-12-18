import 'package:flutter/foundation.dart';

enum UserAccountType {
  savings,
  creditCard,
  wallet,
  other;

  String get dbValue {
    switch (this) {
      case UserAccountType.savings:
        return 'savings';
      case UserAccountType.creditCard:
        return 'credit_card';
      case UserAccountType.wallet:
        return 'wallet';
      case UserAccountType.other:
        return 'other';
    }
  }

  String get label {
    switch (this) {
      case UserAccountType.savings:
        return 'Savings';
      case UserAccountType.creditCard:
        return 'Credit Card';
      case UserAccountType.wallet:
        return 'Wallet';
      case UserAccountType.other:
        return 'Other';
    }
  }

  static UserAccountType fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'savings':
        return UserAccountType.savings;
      case 'credit_card':
        return UserAccountType.creditCard;
      case 'wallet':
        return UserAccountType.wallet;
      case 'other':
      default:
        return UserAccountType.other;
    }
  }
}

@immutable
class UserAccount {
  final int? id;
  final String bankName;
  final String suffix;
  final String? nickname;
  final UserAccountType type;
  final DateTime? createdAt;

  const UserAccount({
    this.id,
    required this.bankName,
    required this.suffix,
    this.nickname,
    this.type = UserAccountType.savings,
    this.createdAt,
  });

  /// Returns nickname if present and non-empty, otherwise "Bank ••suffix".
  String get displayLabel {
    final trimmedNick = nickname?.trim();
    if (trimmedNick != null && trimmedNick.isNotEmpty) {
      return trimmedNick;
    }
    return maskedLabel;
  }

  String get maskedLabel => '$bankName ••$suffix';

  UserAccount copyWith({
    int? id,
    String? bankName,
    String? suffix,
    Object? nickname = _sentinel,
    UserAccountType? type,
    DateTime? createdAt,
  }) {
    return UserAccount(
      id: id ?? this.id,
      bankName: bankName ?? this.bankName,
      suffix: suffix ?? this.suffix,
      nickname: identical(nickname, _sentinel)
          ? this.nickname
          : nickname as String?,
      type: type ?? this.type,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'bank_name': bankName.trim(),
      'suffix': suffix.trim().toUpperCase(),
      'nickname': nickname?.trim().isEmpty == true ? null : nickname?.trim(),
      'type': type.dbValue,
      'created_at': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
    };
  }

  factory UserAccount.fromMap(Map<String, dynamic> map) {
    final createdMs = map['created_at'] as int?;
    return UserAccount(
      id: map['id'] as int?,
      bankName: map['bank_name'] as String,
      suffix: (map['suffix'] as String).toUpperCase(),
      nickname: map['nickname'] as String?,
      type: UserAccountType.fromString(map['type'] as String?),
      createdAt: createdMs != null
          ? DateTime.fromMillisecondsSinceEpoch(createdMs)
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserAccount &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          bankName == other.bankName &&
          suffix == other.suffix &&
          nickname == other.nickname &&
          type == other.type &&
          createdAt == other.createdAt;

  @override
  int get hashCode =>
      id.hashCode ^
      bankName.hashCode ^
      suffix.hashCode ^
      nickname.hashCode ^
      type.hashCode ^
      createdAt.hashCode;
}

const Object _sentinel = Object();
