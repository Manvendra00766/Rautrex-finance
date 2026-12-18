import 'package:rautrex_test/core/rules/category_rule.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/utils/hash_utils.dart';
import 'package:rautrex_test/core/utils/privacy_masker.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

class MergeResult {
  final List<Transaction> mergedTransactions;
  final List<int> droppedIds;
  final List<Transaction> updatedTransactions;

  const MergeResult({
    required this.mergedTransactions,
    required this.droppedIds,
    required this.updatedTransactions,
  });

  int get mergedCount => droppedIds.length;
}

/// Pure Dart second-pass deduplication rule for collapsing dual alerts
/// (e.g. dual HDFC SMS within 60s, or SMS + notification within 120s).
class DuplicateMergeRule {
  DuplicateMergeRule._();

  static const int sameSourceWindowMs = 60000;
  static const int sameAppNotificationWindowMs = 30000;
  static const int crossSourceWindowMs = 120000;

  /// Merges duplicate alert rows:
  /// - Same amount
  /// - Same direction
  /// - Same account suffix when both rows provide one
  /// - Same-source timestamps within 60 seconds; cross-source within 120 seconds
  /// - NEVER merge if both have different non-empty UPI references.
  static MergeResult mergeDuplicates(List<Transaction> transactions) {
    if (transactions.length < 2) {
      return MergeResult(
        mergedTransactions: List<Transaction>.from(transactions),
        droppedIds: const <int>[],
        updatedTransactions: const <Transaction>[],
      );
    }

    final sorted = List<Transaction>.from(transactions)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final droppedIds = <int>[];
    final updatedTransactions = <Transaction>[];
    final mergedList = <Transaction>[];
    final mergedIndices = <int>{};

    for (int i = 0; i < sorted.length; i++) {
      if (mergedIndices.contains(i)) continue;

      var current = sorted[i];

      for (int j = i + 1; j < sorted.length; j++) {
        if (mergedIndices.contains(j)) continue;

        final candidate = sorted[j];

        // Break early once timestamp difference exceeds the largest possible merge window (120s)
        final diffMs = (candidate.timestamp.millisecondsSinceEpoch -
                current.timestamp.millisecondsSinceEpoch)
            .abs();
        if (diffMs > crossSourceWindowMs) {
          break;
        }

        if (isDuplicatePair(current, candidate)) {
          current = mergePair(current, candidate);
          mergedIndices.add(j);

          if (candidate.id != null) {
            droppedIds.add(candidate.id!);
          }
        }
      }

      mergedList.add(current);
      if (current.id != null &&
          (sorted[i].id != current.id || sorted[i] != current)) {
        updatedTransactions.add(current);
      }
    }

    return MergeResult(
      mergedTransactions: mergedList,
      droppedIds: droppedIds,
      updatedTransactions: updatedTransactions,
    );
  }

  /// Returns true if [a] and [b] represent the same underlying transaction.
  static bool isDuplicatePair(Transaction a, Transaction b) {
    if (a.amount != b.amount) return false;
    if (a.direction != b.direction) return false;

    // Never merge rows with different non-empty UPI refs
    if (a.upiRef != null &&
        b.upiRef != null &&
        a.upiRef!.isNotEmpty &&
        b.upiRef!.isNotEmpty &&
        a.upiRef!.toUpperCase() != b.upiRef!.toUpperCase()) {
      return false;
    }

    // Compare account suffixes when both rows have one
    final suffixA = extractAccountSuffix(a.accountHint, a.rawText);
    final suffixB = extractAccountSuffix(b.accountHint, b.rawText);
    if (suffixA != null && suffixB != null && suffixA != suffixB) {
      return false;
    }

    final diffMs = (a.timestamp.millisecondsSinceEpoch -
            b.timestamp.millisecondsSinceEpoch)
        .abs();

    // Cross-source (SMS <-> notification): 120s window, and only if neither
    // row has already been matched to another cross-source row.
    if (a.sourceType != b.sourceType) {
      if (a.hasMergedCrossSource || b.hasMergedCrossSource) {
        return false;
      }
      return diffMs <= crossSourceWindowMs;
    }

    // Two notification rows:
    // - Never merge across different payment apps.
    // - Never merge if > 30s apart.
    // - Distinct notification events (different notificationKey or postTime) stay separate rows.
    if (a.sourceType == TransactionSourceType.notification) {
      if (a.sourceApp != null &&
          b.sourceApp != null &&
          a.sourceApp != b.sourceApp) {
        return false;
      }
      if (diffMs > sameAppNotificationWindowMs) {
        return false;
      }
      final keyA = a.notificationKey ??
          '${a.sourceApp ?? ""}|${a.timestamp.millisecondsSinceEpoch}';
      final keyB = b.notificationKey ??
          '${b.sourceApp ?? ""}|${b.timestamp.millisecondsSinceEpoch}';
      return keyA == keyB;
    }

    // Two SMS rows: 60s window for dual-SMS alerts (e.g. HDFC + UPDATE).
    return diffMs <= sameSourceWindowMs;
  }

  /// Combines [primary] and [secondary], preserving [primary.id] while selecting
  /// the richer fields across SMS and notification sources:
  /// - Prefers notification's payee when SMS merchant is "Unknown payee" (or generic)
  /// - Prefers SMS's accountHint and upiRef
  /// - Preserves manual overrides (isManual == true)
  static Transaction mergePair(Transaction primary, Transaction secondary) {
    final isCrossSource = primary.sourceType != secondary.sourceType;
    final Transaction? smsRow = isCrossSource
        ? (primary.sourceType == TransactionSourceType.sms ? primary : secondary)
        : null;
    final Transaction? notifRow = isCrossSource
        ? (primary.sourceType == TransactionSourceType.notification
            ? primary
            : secondary)
        : null;

    final isManual = primary.isManual || secondary.isManual;
    final Transaction? manualRow = primary.isManual
        ? primary
        : (secondary.isManual ? secondary : null);

    final String payee;
    if (manualRow != null) {
      payee = MerchantNormaliser.normalise(manualRow.merchant);
    } else if (smsRow != null && notifRow != null) {
      final normSms = MerchantNormaliser.normalise(smsRow.merchant);
      final normNotif = MerchantNormaliser.normalise(notifRow.merchant);
      if (isLowQualityPayee(normSms) && !isLowQualityPayee(normNotif)) {
        payee = normNotif;
      } else if (!isLowQualityPayee(normSms) && isLowQualityPayee(normNotif)) {
        payee = normSms;
      } else {
        payee = _preferRealPayee(normSms, normNotif);
      }
    } else {
      payee = _preferRealPayee(primary.merchant, secondary.merchant);
    }

    final String? upiRef;
    if (smsRow != null && smsRow.upiRef != null && smsRow.upiRef!.isNotEmpty) {
      upiRef = smsRow.upiRef;
    } else if (primary.upiRef != null && primary.upiRef!.isNotEmpty) {
      upiRef = primary.upiRef;
    } else {
      upiRef = secondary.upiRef;
    }

    final String? accountHint;
    if (smsRow != null &&
        smsRow.accountHint != null &&
        smsRow.accountHint!.isNotEmpty) {
      accountHint = smsRow.accountHint;
    } else if (primary.accountHint != null &&
        primary.accountHint!.isNotEmpty) {
      accountHint = primary.accountHint;
    } else {
      accountHint = secondary.accountHint;
    }

    String? category;
    if (manualRow != null) {
      category = manualRow.category;
    } else if (primary.category != null && primary.category != 'Other') {
      category = primary.category;
    } else if (secondary.category != null && secondary.category != 'Other') {
      category = secondary.category;
    } else {
      category = CategoryRule.categorise(payee, primary.rawText);
    }

    final TransactionKind kind;
    if (manualRow != null) {
      kind = manualRow.kind;
    } else if (primary.kind == TransactionKind.transfer ||
        secondary.kind == TransactionKind.transfer) {
      kind = TransactionKind.transfer;
    } else {
      kind = primary.kind;
    }

    final canonicalSource = smsRow?.sourceType ?? primary.sourceType;
    final canonicalTimestamp = smsRow?.timestamp ?? primary.timestamp;
    final canonicalRawText =
        PrivacyMasker.maskRawText(smsRow?.rawText ?? primary.rawText);
    final canonicalSender = smsRow?.sender ?? primary.sender ?? secondary.sender;
    final id = primary.id ?? secondary.id;

    final TransactionCaptureSource? mergedCaptureSource;
    if (primary.captureSource == TransactionCaptureSource.receiver ||
        secondary.captureSource == TransactionCaptureSource.receiver) {
      mergedCaptureSource = TransactionCaptureSource.receiver;
    } else if (primary.captureSource == TransactionCaptureSource.backfill ||
        secondary.captureSource == TransactionCaptureSource.backfill) {
      mergedCaptureSource = TransactionCaptureSource.backfill;
    } else {
      mergedCaptureSource = null;
    }

    final dedupeHash = HashUtils.computeDedupeKey(
      upiRef: upiRef,
      direction: primary.direction.value,
      amount: primary.amount,
      timestamp: canonicalTimestamp,
      sender: canonicalSender,
      accountHint: accountHint,
      sourceApp: notifRow?.sourceApp ?? primary.sourceApp ?? secondary.sourceApp,
      notificationKey: notifRow?.notificationKey ??
          primary.notificationKey ??
          secondary.notificationKey,
    );

    return Transaction(
      id: id,
      amount: primary.amount,
      direction: primary.direction,
      merchant: payee,
      accountHint: accountHint,
      timestamp: canonicalTimestamp,
      rawText: canonicalRawText,
      sourceType: canonicalSource,
      captureSource: mergedCaptureSource,
      balancePaise: smsRow?.balancePaise ??
          primary.balancePaise ??
          secondary.balancePaise,
      sourceApp: notifRow?.sourceApp ?? primary.sourceApp ?? secondary.sourceApp,
      notificationKey: notifRow?.notificationKey ??
          primary.notificationKey ??
          secondary.notificationKey,
      hasMergedCrossSource: isCrossSource ||
          primary.hasMergedCrossSource ||
          secondary.hasMergedCrossSource,
      sender: canonicalSender,
      vpa: smsRow?.vpa ?? notifRow?.vpa ?? primary.vpa ?? secondary.vpa,
      category: category,
      upiRef: upiRef,
      kind: kind,
      isManual: isManual,
      dedupeHash: dedupeHash,
    );
  }

  static String _preferRealPayee(String nameA, String nameB) {
    final normA = MerchantNormaliser.normalise(nameA);
    final normB = MerchantNormaliser.normalise(nameB);

    final lowA = isLowQualityPayee(normA);
    final lowB = isLowQualityPayee(normB);

    if (lowA && !lowB) return normB;
    if (!lowA && lowB) return normA;
    if (!lowA && !lowB) {
      return normB.length > normA.length ? normB : normA;
    }
    return normA;
  }

  /// Returns true when [name] is a generic placeholder, VPA handle (`x@bank`),
  /// `"UPI · x@bank"`, `"UPI credit"`, or junk string that a human-readable
  /// payment-app payee should beat during cross-source merge.
  static bool isLowQualityPayee(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return true;
    if (MerchantNormaliser.isVpa(trimmed)) return true;
    if (trimmed.toLowerCase().startsWith('upi ·')) return true;
    return _isGeneric(trimmed);
  }

  static bool _isGeneric(String name) {
    if (MerchantNormaliser.isJunkPayee(name)) return true;
    final lower = name.trim().toLowerCase();
    return lower == MerchantNormaliser.unknownPayee.toLowerCase() ||
        lower == 'upi payment' ||
        lower == 'upi credit' ||
        lower == 'unknown payee' ||
        lower == 'unknown' ||
        lower == 'bank credit' ||
        lower.startsWith('upi ·') ||
        lower.startsWith('upi-');
  }

  static String? extractAccountSuffix(String? hint, String rawText) {
    if (hint != null && hint.isNotEmpty) {
      final digits = hint.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 3) {
        return digits.substring(digits.length - (digits.length >= 4 ? 4 : 3));
      }
    }

    final match = RegExp(
      r'(?:A/c|Account|Acct|Card|Bank|XX)[^\d]*(\d{3,4})\b',
      caseSensitive: false,
    ).firstMatch(rawText);

    if (match != null) {
      return match.group(1);
    }
    return null;
  }
}
