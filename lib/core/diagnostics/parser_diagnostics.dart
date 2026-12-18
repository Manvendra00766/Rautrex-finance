import 'package:flutter/foundation.dart';
import 'package:rautrex_test/core/diagnostics/diagnostics_store.dart';

class UnparsedMessage {
  final String sender;
  final String maskedBody;
  final DateTime timestamp;
  final String? skipReason;

  const UnparsedMessage({
    required this.sender,
    required this.maskedBody,
    required this.timestamp,
    this.skipReason,
  });

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'sender': sender,
      'maskedBody': maskedBody,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'skipReason': skipReason,
    };
  }

  factory UnparsedMessage.fromJson(Map<String, dynamic> map) {
    return UnparsedMessage(
      sender: map['sender'] as String? ?? '',
      maskedBody: map['maskedBody'] as String? ?? '',
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (map['timestamp'] as num?)?.toInt() ?? 0,
      ),
      skipReason: map['skipReason'] as String?,
    );
  }
}

/// Debug-only record of a transaction row merged or deleted during deduplication migration.
/// Contains masked keys and no raw SMS text for privacy.
class MergedMigrationRecord {
  final int id;
  final int amount; // in paise
  final String direction;
  final DateTime timestamp;
  final String oldDedupeKey;
  final String newDedupeKey;
  final int? collidedWithId;

  const MergedMigrationRecord({
    required this.id,
    required this.amount,
    required this.direction,
    required this.timestamp,
    required this.oldDedupeKey,
    required this.newDedupeKey,
    this.collidedWithId,
  });

  /// Dedupe key with numbers masked for privacy display
  String get maskedOldKey => oldDedupeKey.replaceAll(RegExp(r'\d'), 'X');
  String get maskedNewKey => newDedupeKey.replaceAll(RegExp(r'\d'), 'X');
}

class ParserDiagnostics {
  static const int maxPersistedMessages = 200;

  static final RegExp _currencyAmountRegex = RegExp(
    r'(?:Rs\.?|INR|₹)\s*[0-9,]+(?:\.[0-9]{1,2})?',
    caseSensitive: false,
  );
  static final RegExp _directionKeywordRegex = RegExp(
    r'\b(?:debited|credited|spent|withdrawn|received|sent|paid|deposited|debit|credit|dr|cr)\b',
    caseSensitive: false,
  );

  DiagnosticsStore? _store;
  bool _loaded = false;

  int totalScanned = 0;
  int bankSenderCount = 0;
  int parsedSuccessCount = 0;
  int unparsedBankCount = 0;
  DateTime? lastScannedAt;
  final List<UnparsedMessage> unparsedBankMessages = <UnparsedMessage>[];
  final List<UnparsedMessage> skippedMessages = <UnparsedMessage>[];
  final Map<String, int> skipReasonCounts = <String, int>{};

  ParserDiagnostics({DiagnosticsStore? store})
      : _store = store ?? (kDebugMode ? SqliteDiagnosticsStore() : null);

  void attachStore(DiagnosticsStore store) {
    _store = store;
    _loaded = false;
  }

  bool get hasStoredScan => lastScannedAt != null;

  /// Shared log of rows merged or removed during migration
  static final List<MergedMigrationRecord> mergedMigrationRecords =
      <MergedMigrationRecord>[];

  void reset() {
    totalScanned = 0;
    bankSenderCount = 0;
    parsedSuccessCount = 0;
    unparsedBankCount = 0;
    lastScannedAt = null;
    unparsedBankMessages.clear();
    skippedMessages.clear();
    skipReasonCounts.clear();
  }

  Future<void> ensureLoaded() async {
    if (!kDebugMode || _loaded) return;
    _loaded = true;
    final store = _store;
    if (store == null) return;
    final snap = await store.loadParserDiagnostics();
    if (snap == null) return;

    // Only hydrate from storage if this instance does not already hold a newer scan.
    if (lastScannedAt != null || totalScanned > 0) return;

    totalScanned = (snap['totalScanned'] as num?)?.toInt() ?? 0;
    bankSenderCount = (snap['bankSenderCount'] as num?)?.toInt() ?? 0;
    parsedSuccessCount = (snap['parsedSuccessCount'] as num?)?.toInt() ?? 0;
    unparsedBankCount = (snap['unparsedBankCount'] as num?)?.toInt() ?? 0;
    final tsMs = (snap['lastScannedMillis'] as num?)?.toInt();
    lastScannedAt =
        tsMs != null ? DateTime.fromMillisecondsSinceEpoch(tsMs) : null;

    final rawCounts = snap['skipReasonCounts'];
    if (rawCounts is Map) {
      skipReasonCounts.clear();
      rawCounts.forEach((k, v) {
        if (k is String && v is num) {
          skipReasonCounts[k] = v.toInt();
        }
      });
    }

    final rawUnparsed = snap['unparsedBankMessages'];
    if (rawUnparsed is List) {
      unparsedBankMessages
        ..clear()
        ..addAll(
          rawUnparsed
              .whereType<Map>()
              .map((m) => UnparsedMessage.fromJson(Map<String, dynamic>.from(m))),
        );
    }
  }

  Future<void> persist() async {
    if (!kDebugMode) return;
    final store = _store;
    if (store == null) return;
    final snapshot = <String, dynamic>{
      'totalScanned': totalScanned,
      'bankSenderCount': bankSenderCount,
      'parsedSuccessCount': parsedSuccessCount,
      'unparsedBankCount': unparsedBankCount,
      'lastScannedMillis': lastScannedAt?.millisecondsSinceEpoch,
      'skipReasonCounts': skipReasonCounts,
      'unparsedBankMessages': unparsedBankMessages
          .take(maxPersistedMessages)
          .map((m) => m.toJson())
          .toList(),
    };
    await store.saveParserDiagnostics(snapshot);
  }

  /// Returns true when [body] contains both a currency amount (`Rs`/`INR`/`₹`)
  /// and a debit/credit direction keyword, helping isolate likely missed transactions.
  static bool hasAmountAndDirectionKeyword(String body) {
    if (body.isEmpty) return false;
    return _currencyAmountRegex.hasMatch(body) &&
        _directionKeywordRegex.hasMatch(body);
  }

  static void recordMergedMigration(MergedMigrationRecord record) {
    if (!kDebugMode) return;
    // Avoid duplicate records in diagnostic list
    if (!mergedMigrationRecords.any(
      (r) => r.id == record.id && r.oldDedupeKey == record.oldDedupeKey,
    )) {
      mergedMigrationRecords.add(record);
    }
  }

  /// Masks sensitive digits (account numbers, UPI refs, OTPs, phone numbers)
  /// with 'X', while keeping financial amount patterns (Rs., INR, ₹, decimals) visible
  /// so failure cases can be safely copied and diagnosed.
  static String maskDiagnosticText(String input) {
    if (input.isEmpty) return '';

    // Step 1: Temporarily preserve amount patterns (e.g. "Rs. 450.00", "INR 1,299.50", "₹ 85.00")
    final amountTokens = <String>[];
    const alpha = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    var masked = input.replaceAllMapped(_currencyAmountRegex, (match) {
      amountTokens.add(match.group(0)!);
      final tokenTag = amountTokens.length <= alpha.length
          ? alpha[amountTokens.length - 1]
          : '${alpha[(amountTokens.length - 1) % alpha.length]}${alpha[(amountTokens.length - 1) ~/ alpha.length]}';
      return '___AMTTOKEN_${tokenTag}___';
    });

    // Step 2: Mask all remaining digits with 'X'
    masked = masked.replaceAll(RegExp(r'\d'), 'X');

    // Step 3: Restore the amount patterns
    for (int i = 0; i < amountTokens.length; i++) {
      final tokenTag = i < alpha.length
          ? alpha[i]
          : '${alpha[i % alpha.length]}${alpha[i ~/ alpha.length]}';
      masked = masked.replaceAll('___AMTTOKEN_${tokenTag}___', amountTokens[i]);
    }

    return masked;
  }

  /// Masks digit runs of 6 or more digits except their last 4 digits
  /// (e.g. `222387256713` -> `XXXXXXXX6713`, `18001031906` -> `XXXXXXX1906`),
  /// preserving financial amounts while scrubbing full refs/helplines/OTPs.
  static String maskDiagnosticLongRuns(String input) {
    if (input.isEmpty) return '';
    return input.replaceAllMapped(RegExp(r'\d{6,}'), (match) {
      final raw = match.group(0)!;
      final prefixLen = raw.length - 4;
      return '${'X' * prefixLen}${raw.substring(prefixLen)}';
    });
  }
}
