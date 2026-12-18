import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/rules/category_rule.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/rules/transfer_rule.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/core/utils/hash_utils.dart';
import 'package:rautrex_test/core/utils/privacy_masker.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

/// Pure Dart parser for notifications from allowlisted payment apps
/// (Google Pay, PhonePe, Paytm, super.money, BHIM).
///
/// NOTE: Notification strings below are written against ASSUMED notification
/// formats (clearly marked per app). Real device notifications captured via the
/// debug Notification Diagnostics screen should be used to refine these rules.
class NotificationParser {
  NotificationParser._();

  static const String gpayPackage = 'com.google.android.apps.nbu.paisa.user';
  static const String phonePePackage = 'com.phonepe.app';
  static const String paytmPackage = 'net.one97.paytm';
  static const String superMoneyPackage = 'money.super.payments';
  static const String bhimPackage = 'in.org.npci.upiapp';

  /// Single allowlist constant for payment apps. All other packages are ignored immediately.
  static const Set<String> allowedPackages = <String>{
    gpayPackage,
    phonePePackage,
    paytmPackage,
    superMoneyPackage,
    bhimPackage,
  };

  /// Parses an allowlisted payment-app notification into a [Transaction], or returns `null`
  /// if unrecognised, ignored (failed/pending/promo/request), or from a non-allowlisted package.
  /// Never throws or guesses.
  static Transaction? parse({
    required String package,
    required String title,
    required String text,
    DateTime? timestamp,
    String? bigText,
    String? notificationKey,
  }) {
    try {
      final pkg = package.trim();
      if (!allowedPackages.contains(pkg)) {
        return null;
      }

      final cleanTitle = title.trim();
      final cleanText = text.trim();
      final cleanBigText = bigText?.trim() ?? '';

      final parts = <String>[
        if (cleanTitle.isNotEmpty) cleanTitle,
        if (cleanText.isNotEmpty) cleanText,
        if (cleanBigText.isNotEmpty && cleanBigText != cleanText) cleanBigText,
      ];
      if (parts.isEmpty) {
        return null;
      }

      final combined = parts.join('\n');
      final lower = combined.toLowerCase();

      if (_shouldIgnore(lower)) {
        return null;
      }

      final ts = timestamp ?? DateTime.now();

      final Transaction? parsed;
      switch (pkg) {
        case gpayPackage:
          parsed = _parseGPay(
            title: cleanTitle,
            body: combined,
            lower: lower,
            timestamp: ts,
          );
          break;
        case phonePePackage:
          parsed = _parsePhonePe(
            title: cleanTitle,
            body: combined,
            lower: lower,
            timestamp: ts,
          );
          break;
        case paytmPackage:
          parsed = _parsePaytm(
            title: cleanTitle,
            body: combined,
            lower: lower,
            timestamp: ts,
          );
          break;
        case superMoneyPackage:
          parsed = _parseSuperMoney(
            title: cleanTitle,
            body: combined,
            lower: lower,
            timestamp: ts,
          );
          break;
        case bhimPackage:
          parsed = _parseBhim(
            title: cleanTitle,
            body: combined,
            lower: lower,
            timestamp: ts,
          );
          break;
        default:
          return null;
      }

      if (parsed == null) return null;
      final cleanNotifKey = notificationKey?.trim();
      final effectiveNotifKey = (cleanNotifKey != null && cleanNotifKey.isNotEmpty)
          ? cleanNotifKey
          : '$pkg|${ts.millisecondsSinceEpoch}|${HashUtils.sha256Hex(combined)}';
      return parsed.copyWith(
        sourceApp: pkg,
        notificationKey: effectiveNotifKey,
        dedupeHash: HashUtils.computeDedupeKey(
          upiRef: parsed.upiRef,
          direction: parsed.direction.value,
          amount: parsed.amount,
          timestamp: parsed.timestamp,
          sender: parsed.sender,
          accountHint: parsed.accountHint,
          sourceApp: pkg,
          notificationKey: effectiveNotifKey,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  /// Debug-only diagnostic classification explaining why [parse] returned `null`.
  static String diagnoseUnparsedReason({
    required String package,
    required String title,
    required String text,
    String? bigText,
  }) {
    final pkg = package.trim();
    if (!allowedPackages.contains(pkg)) {
      return 'not_allowlisted';
    }
    final cleanTitle = title.trim();
    final cleanText = text.trim();
    final cleanBigText = bigText?.trim() ?? '';
    final parts = <String>[
      if (cleanTitle.isNotEmpty) cleanTitle,
      if (cleanText.isNotEmpty) cleanText,
      if (cleanBigText.isNotEmpty && cleanBigText != cleanText) cleanBigText,
    ];
    if (parts.isEmpty) {
      return 'empty_payload';
    }
    final lower = parts.join('\n').toLowerCase();
    if (_shouldIgnore(lower)) {
      return 'ignored_keyword';
    }
    return 'unrecognized_format';
  }

  /// Ignores failed, pending, promotional, cashback, reward, reminder,
  /// money-request, OTP, and mandate setup notifications.
  static bool _shouldIgnore(String lower) {
    if (lower.contains('failed') ||
        lower.contains('declined') ||
        lower.contains('unsuccessful') ||
        lower.contains('cancelled') ||
        lower.contains('canceled') ||
        lower.contains('pending') ||
        lower.contains('processing') ||
        lower.contains('awaiting') ||
        lower.contains('timed out') ||
        lower.contains('expired')) {
      return true;
    }

    if (lower.contains('cashback') ||
        lower.contains('cash back') ||
        lower.contains('cash-back') ||
        lower.contains('reward') ||
        lower.contains('scratch card') ||
        lower.contains('offer') ||
        lower.contains('promo') ||
        lower.contains('voucher') ||
        lower.contains('discount') ||
        lower.contains('refer') ||
        lower.contains('invite') ||
        lower.contains('reminder') ||
        lower.contains('due on') ||
        lower.contains('bill due') ||
        lower.contains('autopay') ||
        lower.contains('mandate') ||
        RegExp(r'\b(?:won|earned)\s+(?:Rs\.?|INR|₹)').hasMatch(lower) ||
        RegExp(r'\b(?:bonus|supercoins|coins)\b').hasMatch(lower)) {
      return true;
    }

    // Money requests ("X requested ₹500", "Request from X", "asking for")
    if (lower.contains('requested') ||
        lower.contains('request money') ||
        lower.contains('payment request') ||
        lower.contains('asking for') ||
        lower.contains('collect request')) {
      return true;
    }

    // OTP / security alerts
    if (lower.contains('otp') || lower.contains('verification code')) {
      return true;
    }

    return false;
  }

  /// ASSUMED FORMAT (Google Pay - com.google.android.apps.nbu.paisa.user):
  /// - Sent: "Paid ₹450 to Swiggy" / "You paid ₹1,299.50 to Amazon India" / "Sent ₹500 to Ravi"
  /// - Received: "You received ₹1,500 from Friend" / "Received ₹500.00 from John" / "John paid you ₹500"
  static Transaction? _parseGPay({
    required String title,
    required String body,
    required String lower,
    required DateTime timestamp,
  }) {
    final receivedMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:you\s+)?(?:received|credited)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+from\s+([^\n.,]+))?',
        caseSensitive: false,
      ),
      body,
    );
    if (receivedMatch != null) {
      return _buildTransaction(
        amountStr: receivedMatch.group(1),
        direction: TransactionDirection.credit,
        rawPayee: receivedMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    // Pattern: "<Sender> paid you ₹500"
    final paidYouMatch = RegExp(
      r'([^\n]+?)\s+paid\s+you\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (paidYouMatch != null) {
      return _buildTransaction(
        amountStr: paidYouMatch.group(2),
        direction: TransactionDirection.credit,
        rawPayee: paidYouMatch.group(1),
        rawText: body,
        timestamp: timestamp,
      );
    }

    // Sent pattern 1: "(You )Paid/Sent ₹450 to Swiggy"
    final sentToMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:you\s+)?(?:paid|sent)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+(?:to|at)\s+([^\n.,]+))?',
        caseSensitive: false,
      ),
      body,
    );
    if (sentToMatch != null) {
      return _buildTransaction(
        amountStr: sentToMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: sentToMatch.group(2) ?? _fallbackPayeeFromTitle(title),
        rawText: body,
        timestamp: timestamp,
      );
    }

    // Sent pattern 2: "Paid Swiggy ₹450"
    final paidNameAmtMatch = RegExp(
      r'(?:you\s+)?(?:paid|sent\s+to)\s+([A-Za-z0-9@._&\s-]+?)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (paidNameAmtMatch != null) {
      return _buildTransaction(
        amountStr: paidNameAmtMatch.group(2),
        direction: TransactionDirection.debit,
        rawPayee: paidNameAmtMatch.group(1),
        rawText: body,
        timestamp: timestamp,
      );
    }

    return null;
  }

  /// ASSUMED FORMAT (PhonePe - com.phonepe.app):
  /// - Sent: "Paid ₹450 to Swiggy" / "Payment of ₹1,250.00 to Zomato" / "Money sent to Ravi ₹500"
  /// - Received: "Received ₹1,500 from Priya" / "Money received ₹2,000 from Amit"
  static Transaction? _parsePhonePe({
    required String title,
    required String body,
    required String lower,
    required DateTime timestamp,
  }) {
    final receivedMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:money\s+)?(?:received|credited)(?:\s+of)?\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+from\s+([^\n.,]+))?',
        caseSensitive: false,
      ),
      body,
    );
    if (receivedMatch != null) {
      return _buildTransaction(
        amountStr: receivedMatch.group(1),
        direction: TransactionDirection.credit,
        rawPayee: receivedMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final paymentOfMatch = RegExp(
      r'(?:payment|transfer)\s+of\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+(?:to|at)\s+([^\n.,]+?)(?:\s+(?:is\s+)?successful|\s+via|\s+UPI|\n|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (paymentOfMatch != null) {
      return _buildTransaction(
        amountStr: paymentOfMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: paymentOfMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final sentMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:paid|sent)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+(?:to|at)\s+([^\n.,]+))?',
        caseSensitive: false,
      ),
      body,
    );
    if (sentMatch != null) {
      return _buildTransaction(
        amountStr: sentMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: sentMatch.group(2) ?? _fallbackPayeeFromTitle(title),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final moneySentToMatch = RegExp(
      r'money\s+sent\s+to\s+([A-Za-z0-9@._&\s-]+?)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(body);
    if (moneySentToMatch != null) {
      return _buildTransaction(
        amountStr: moneySentToMatch.group(2),
        direction: TransactionDirection.debit,
        rawPayee: moneySentToMatch.group(1),
        rawText: body,
        timestamp: timestamp,
      );
    }

    return null;
  }

  /// ASSUMED FORMAT (Paytm - net.one97.paytm):
  /// - Sent: "Paid Rs. 250 to Uber" / "Paid ₹199.00 at Metro" / "Payment of Rs 1,499 to Flipkart"
  /// - Received: "Received Rs. 500 from Ankit" / "You received ₹1,000.00 from Acme"
  static Transaction? _parsePaytm({
    required String title,
    required String body,
    required String lower,
    required DateTime timestamp,
  }) {
    final receivedMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:you\s+)?(?:received|credited)(?:\s+of)?\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+from\s+([^\n.,]+))?',
        caseSensitive: false,
      ),
      body,
    );
    if (receivedMatch != null) {
      return _buildTransaction(
        amountStr: receivedMatch.group(1),
        direction: TransactionDirection.credit,
        rawPayee: receivedMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final paymentOfMatch = RegExp(
      r'payment\s+of\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+(?:to|at)\s+([^\n.,]+?)(?:\s+(?:is\s+)?successful|\s+via|\s+UPI|\n|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (paymentOfMatch != null) {
      return _buildTransaction(
        amountStr: paymentOfMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: paymentOfMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final paidMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:you\s+)?(?:paid|sent)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+(?:to|at)\s+([^\n.,]+))?',
        caseSensitive: false,
      ),
      body,
    );
    if (paidMatch != null) {
      return _buildTransaction(
        amountStr: paidMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: paidMatch.group(2) ?? _fallbackPayeeFromTitle(title),
        rawText: body,
        timestamp: timestamp,
      );
    }

    return null;
  }

  /// ASSUMED FORMAT (super.money - money.super.payments):
  /// - Sent:
  ///   * `"Paid ₹<amt> to <Payee>"`
  ///   * `"₹<amt> paid to <Payee>"`
  ///   * `"Payment of ₹<amt> to <Payee> successful"`
  /// - Received:
  ///   * `"Received ₹<amt> from <Sender>"`
  /// Note: Strict cashback/reward filtering runs in _shouldIgnore before this runs.
  static Transaction? _parseSuperMoney({
    required String title,
    required String body,
    required String lower,
    required DateTime timestamp,
  }) {
    final receivedMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:you\s+)?(?:received|credited)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+from\s+([^\n,]+?))?(?:\.\s|\.\s*$|\n|$)',
        caseSensitive: false,
      ),
      body,
    );
    if (receivedMatch != null) {
      return _buildTransaction(
        amountStr: receivedMatch.group(1),
        direction: TransactionDirection.credit,
        rawPayee: receivedMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final paymentOfMatch = RegExp(
      r'payment\s+of\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+(?:to|at)\s+([^\n,]+?)(?:\s+(?:is\s+)?successful|\s+via|\s+UPI|\.\s|\.\s*$|\n|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (paymentOfMatch != null) {
      return _buildTransaction(
        amountStr: paymentOfMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: paymentOfMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final amtPaidToMatch = RegExp(
      r'(?:^|\s)(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+paid\s+(?:to|at)\s+([^\n,]+?)(?:\.\s|\.\s*$|\n|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (amtPaidToMatch != null) {
      return _buildTransaction(
        amountStr: amtPaidToMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: amtPaidToMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final paidToMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:you\s+)?(?:paid|sent)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+(?:to|at)\s+([^\n,]+?))?(?:\.\s|\.\s*$|\n|$)',
        caseSensitive: false,
      ),
      body,
    );
    if (paidToMatch != null) {
      return _buildTransaction(
        amountStr: paidToMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: paidToMatch.group(2) ?? _fallbackPayeeFromTitle(title),
        rawText: body,
        timestamp: timestamp,
      );
    }

    return null;
  }

  /// ASSUMED FORMAT (BHIM - in.org.npci.upiapp):
  /// - Sent:
  ///   * `"₹<amt> paid to <Payee>"`
  ///   * `"Paid ₹<amt> to <Payee>"`
  /// - Received:
  ///   * `"₹<amt> received from <Sender>"`
  static Transaction? _parseBhim({
    required String title,
    required String body,
    required String lower,
    required DateTime timestamp,
  }) {
    final amtReceivedMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:^|\s)(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+(?:received|credited)(?:\s+from\s+([^\n,]+?))?(?:\.\s|\.\s*$|\n|$)',
        caseSensitive: false,
      ),
      body,
    );
    if (amtReceivedMatch != null) {
      return _buildTransaction(
        amountStr: amtReceivedMatch.group(1),
        direction: TransactionDirection.credit,
        rawPayee: amtReceivedMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final receivedAmtMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:you\s+)?(?:received|credited)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+from\s+([^\n,]+?))?(?:\.\s|\.\s*$|\n|$)',
        caseSensitive: false,
      ),
      body,
    );
    if (receivedAmtMatch != null) {
      return _buildTransaction(
        amountStr: receivedAmtMatch.group(1),
        direction: TransactionDirection.credit,
        rawPayee: receivedAmtMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final amtPaidToMatch = RegExp(
      r'(?:^|\s)(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+paid\s+(?:to|at)\s+([^\n,]+?)(?:\.\s|\.\s*$|\n|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (amtPaidToMatch != null) {
      return _buildTransaction(
        amountStr: amtPaidToMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: amtPaidToMatch.group(2),
        rawText: body,
        timestamp: timestamp,
      );
    }

    final paidToMatch = _firstMatchPreferringGroup2(
      RegExp(
        r'(?:you\s+)?(?:paid|sent)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+(?:to|at)\s+([^\n,]+?))?(?:\.\s|\.\s*$|\n|$)',
        caseSensitive: false,
      ),
      body,
    );
    if (paidToMatch != null) {
      return _buildTransaction(
        amountStr: paidToMatch.group(1),
        direction: TransactionDirection.debit,
        rawPayee: paidToMatch.group(2) ?? _fallbackPayeeFromTitle(title),
        rawText: body,
        timestamp: timestamp,
      );
    }

    return null;
  }

  /// Picks the first match with a non-empty group 2 (payee/sender) when available,
  /// so a title like "Paid ₹49.00" never shadows "Paid ₹49.00 to Local Tea Stall" in text.
  static RegExpMatch? _firstMatchPreferringGroup2(RegExp pattern, String body) {
    RegExpMatch? fallback;
    for (final match in pattern.allMatches(body)) {
      fallback ??= match;
      final payee = match.groupCount >= 2 ? match.group(2) : null;
      if (payee != null && payee.trim().isNotEmpty) {
        return match;
      }
    }
    return fallback;
  }

  static Transaction? _buildTransaction({
    required String? amountStr,
    required TransactionDirection direction,
    required String? rawPayee,
    required String rawText,
    required DateTime timestamp,
  }) {
    if (amountStr == null || amountStr.trim().isEmpty) return null;
    final paise = CurrencyUtils.parseRupeesToPaise(amountStr);
    if (paise == null || paise <= 0) return null;

    final cleanedPayee = _stripTrailingMeta(rawPayee);
    final merchant = MerchantNormaliser.normalise(cleanedPayee);
    final vpa = MerchantNormaliser.extractVpa(merchant, rawText);
    final upiRef = SmsParser.extractUpiRef(rawText);
    final category = CategoryRule.categorise(merchant, rawText);
    final initialKind = TransferClassifier.hasTransferKeywords(merchant, rawText)
        ? TransactionKind.transfer
        : (direction == TransactionDirection.credit
            ? TransactionKind.income
            : TransactionKind.spend);

    return Transaction(
      amount: paise,
      direction: direction,
      merchant: merchant,
      accountHint: null,
      timestamp: timestamp,
      rawText: PrivacyMasker.maskRawText(rawText),
      sourceType: TransactionSourceType.notification,
      category: category,
      upiRef: upiRef,
      kind: initialKind,
      vpa: vpa,
    );
  }

  static String? _stripTrailingMeta(String? rawPayee) {
    if (rawPayee == null) return null;
    var s = rawPayee.trim();
    if (s.isEmpty) return null;
    // Strip trailing boilerplate like "via UPI", "using HDFC", "successful", "UPI Ref..."
    s = s.replaceFirst(
      RegExp(
        r'\s+(?:is\s+successful|successful|successfully|via\s+upi|using\s+.*|upi\s*(?:ref|rrn|id).*|ref\s*(?:no)?.*)$',
        caseSensitive: false,
      ),
      '',
    );
    return s.trim();
  }

  static String? _fallbackPayeeFromTitle(String title) {
    // Only use title as payee hint if it does not contain currency/action verbs
    final lower = title.toLowerCase();
    if (lower.isEmpty ||
        lower.contains('paid') ||
        lower.contains('sent') ||
        lower.contains('received') ||
        lower.contains('google pay') ||
        lower.contains('gpay') ||
        lower.contains('phonepe') ||
        lower.contains('paytm') ||
        lower.contains('super.money') ||
        lower.contains('supermoney') ||
        lower.contains('bhim') ||
        lower.contains('payment') ||
        lower.contains('₹') ||
        lower.contains('rs')) {
      return null;
    }
    return title;
  }
}
