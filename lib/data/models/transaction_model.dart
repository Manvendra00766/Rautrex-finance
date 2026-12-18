import 'package:flutter/foundation.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/core/utils/hash_utils.dart';

enum TransactionDirection {
  debit,
  credit;

  static TransactionDirection fromString(String value) {
    switch (value.toLowerCase()) {
      case 'credit':
        return TransactionDirection.credit;
      case 'debit':
      default:
        return TransactionDirection.debit;
    }
  }

  String get value => name;
}

enum TransactionKind {
  spend,
  income,
  transfer;

  static TransactionKind fromString(String? value, {TransactionDirection? fallbackDirection}) {
    if (value != null) {
      switch (value.toLowerCase()) {
        case 'spend':
          return TransactionKind.spend;
        case 'income':
          return TransactionKind.income;
        case 'transfer':
          return TransactionKind.transfer;
      }
    }
    if (fallbackDirection == TransactionDirection.credit) {
      return TransactionKind.income;
    }
    return TransactionKind.spend;
  }

  String get value => name;
}

enum TransactionSourceType {
  sms,
  notification;

  static TransactionSourceType fromString(String value) {
    switch (value.toLowerCase()) {
      case 'notification':
        return TransactionSourceType.notification;
      case 'sms':
      default:
        return TransactionSourceType.sms;
    }
  }

  String get value => name;
}

/// Distinguishes whether a row arrived via live OS receiver/listener or inbox backfill.
enum TransactionCaptureSource {
  backfill,
  receiver;

  String get dbValue => name;

  static TransactionCaptureSource? fromDatabaseSource(String? raw) {
    if (raw == null) return null;
    switch (raw.toLowerCase()) {
      case 'backfill':
        return TransactionCaptureSource.backfill;
      case 'receiver':
        return TransactionCaptureSource.receiver;
      default:
        return null;
    }
  }
}

@immutable
class Transaction {
  final int? id;

  /// Amount stored in integer paise (1 Rupee = 100 paise).
  /// Never store financial amounts as floating-point numbers.
  final int amount;

  final TransactionDirection direction;
  final String merchant;
  final String? accountHint;
  final DateTime timestamp;
  final String rawText;
  final TransactionSourceType sourceType;
  final String? category;
  final String? upiRef;
  final String dedupeHash;
  final TransactionKind kind;
  final bool isManual;
  final TransactionCaptureSource? captureSource;
  final int? balancePaise;
  final String? sourceApp;
  final String? notificationKey;
  final bool hasMergedCrossSource;
  final String? sender;
  final String? vpa;

  Transaction({
    this.id,
    required this.amount,
    required this.direction,
    required this.merchant,
    this.accountHint,
    required this.timestamp,
    required this.rawText,
    required this.sourceType,
    this.category,
    this.upiRef,
    TransactionKind? kind,
    this.isManual = false,
    this.captureSource,
    this.balancePaise,
    this.sourceApp,
    this.notificationKey,
    this.hasMergedCrossSource = false,
    this.sender,
    this.vpa,
    String? dedupeHash,
  })  : kind = kind ??
            (direction == TransactionDirection.credit
                ? TransactionKind.income
                : TransactionKind.spend),
        dedupeHash = dedupeHash ??
            HashUtils.computeDedupeKey(
              upiRef: upiRef,
              direction: direction.value,
              amount: amount,
              timestamp: timestamp,
              sender: sender,
              accountHint: accountHint,
              sourceApp: sourceApp,
              notificationKey: notificationKey,
            );

  bool get isDebit => direction == TransactionDirection.debit;
  bool get isCredit => direction == TransactionDirection.credit;

  bool get isSpend => kind == TransactionKind.spend;
  bool get isIncome => kind == TransactionKind.income;
  bool get isTransfer => kind == TransactionKind.transfer;
  String get source => sourceType.value;

  /// Digits-only trailing account/card suffix extracted from [accountHint].
  String? get accountSuffix {
    final hint = accountHint;
    if (hint == null || hint.isEmpty) return null;
    final match = RegExp(r'(\d{3,6})$').firstMatch(hint.trim());
    return match?.group(1);
  }

  /// Human-readable merchant label, formatting raw UPI VPAs as `"UPI · <vpa>"`.
  String get displayMerchant => MerchantNormaliser.formatDisplay(merchant);

  /// Rupee representation as double for display calculations.
  double get amountInRupees => amount / 100.0;

  /// Formatted Indian Rupee string with Indian grouping, e.g. "-₹1,250.50" or "+₹5,000.00".
  String get formattedAmount {
    return CurrencyUtils.formatPaiseToRupees(
      isDebit ? -amount : amount,
      showPositiveSign: isCredit,
    );
  }

  Transaction copyWith({
    int? id,
    int? amount,
    TransactionDirection? direction,
    String? merchant,
    String? accountHint,
    DateTime? timestamp,
    String? rawText,
    TransactionSourceType? sourceType,
    String? category,
    String? upiRef,
    String? dedupeHash,
    TransactionKind? kind,
    bool? isManual,
    TransactionCaptureSource? captureSource,
    int? balancePaise,
    String? sourceApp,
    String? notificationKey,
    bool? hasMergedCrossSource,
    String? sender,
    String? vpa,
  }) {
    return Transaction(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      direction: direction ?? this.direction,
      merchant: merchant ?? this.merchant,
      accountHint: accountHint ?? this.accountHint,
      timestamp: timestamp ?? this.timestamp,
      rawText: rawText ?? this.rawText,
      sourceType: sourceType ?? this.sourceType,
      category: category ?? this.category,
      upiRef: upiRef ?? this.upiRef,
      dedupeHash: dedupeHash ?? this.dedupeHash,
      kind: kind ?? this.kind,
      isManual: isManual ?? this.isManual,
      captureSource: captureSource ?? this.captureSource,
      balancePaise: balancePaise ?? this.balancePaise,
      sourceApp: sourceApp ?? this.sourceApp,
      notificationKey: notificationKey ?? this.notificationKey,
      hasMergedCrossSource: hasMergedCrossSource ?? this.hasMergedCrossSource,
      sender: sender ?? this.sender,
      vpa: vpa ?? this.vpa,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'amount': amount,
      'direction': direction.value,
      'merchant': merchant,
      'account_hint': accountHint,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'raw_text': rawText,
      'source_type': sourceType.value,
      'source': captureSource?.dbValue ?? sourceType.value,
      'category': category,
      'upi_ref': upiRef,
      'dedupe_hash': dedupeHash,
      'kind': kind.value,
      'is_manual': isManual ? 1 : 0,
      'balance_paise': balancePaise,
      'source_app': sourceApp,
      'notification_key': notificationKey,
      'cross_source_matched': hasMergedCrossSource ? 1 : 0,
      'sender': sender,
      'vpa': vpa,
    };
  }

  factory Transaction.fromMap(Map<String, dynamic> map) {
    final direction = TransactionDirection.fromString(map['direction'] as String);
    final rawSource = map['source'] as String?;
    final rawSourceType = map['source_type'] as String?;
    return Transaction(
      id: map['id'] as int?,
      amount: map['amount'] as int,
      direction: direction,
      merchant: map['merchant'] as String,
      accountHint: map['account_hint'] as String?,
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int),
      rawText: map['raw_text'] as String? ?? '',
      sourceType: TransactionSourceType.fromString(
        rawSourceType ??
            ((rawSource == 'notification') ? 'notification' : 'sms'),
      ),
      captureSource: TransactionCaptureSource.fromDatabaseSource(rawSource),
      balancePaise: (map['balance_paise'] as num?)?.toInt(),
      sourceApp: map['source_app'] as String?,
      notificationKey: map['notification_key'] as String?,
      hasMergedCrossSource: (map['cross_source_matched'] as int? ?? 0) == 1,
      sender: map['sender'] as String?,
      vpa: map['vpa'] as String?,
      category: map['category'] as String?,
      upiRef: map['upi_ref'] as String?,
      dedupeHash: map['dedupe_hash'] as String?,
      kind: TransactionKind.fromString(map['kind'] as String?, fallbackDirection: direction),
      isManual: (map['is_manual'] as int? ?? 0) == 1,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Transaction &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          amount == other.amount &&
          direction == other.direction &&
          merchant == other.merchant &&
          accountHint == other.accountHint &&
          timestamp == other.timestamp &&
          rawText == other.rawText &&
          sourceType == other.sourceType &&
          captureSource == other.captureSource &&
          category == other.category &&
          upiRef == other.upiRef &&
          dedupeHash == other.dedupeHash &&
          kind == other.kind &&
          isManual == other.isManual &&
          balancePaise == other.balancePaise &&
          sourceApp == other.sourceApp &&
          notificationKey == other.notificationKey &&
          hasMergedCrossSource == other.hasMergedCrossSource &&
          sender == other.sender &&
          vpa == other.vpa;

  @override
  int get hashCode =>
      id.hashCode ^
      amount.hashCode ^
      direction.hashCode ^
      merchant.hashCode ^
      accountHint.hashCode ^
      timestamp.hashCode ^
      rawText.hashCode ^
      sourceType.hashCode ^
      captureSource.hashCode ^
      category.hashCode ^
      upiRef.hashCode ^
      dedupeHash.hashCode ^
      kind.hashCode ^
      isManual.hashCode ^
      balancePaise.hashCode ^
      sourceApp.hashCode ^
      notificationKey.hashCode ^
      hasMergedCrossSource.hashCode ^
      sender.hashCode ^
      vpa.hashCode;

  @override
  String toString() {
    return 'Transaction(id: $id, amount: $amount ($formattedAmount), direction: ${direction.value}, '
        'merchant: $merchant, hint: $accountHint, time: $timestamp, upiRef: $upiRef, kind: ${kind.value}, manual: $isManual, hash: $dedupeHash)';
  }
}
