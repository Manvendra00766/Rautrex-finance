import 'package:rautrex_test/core/rules/category_rule.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/rules/transfer_rule.dart';
import 'package:rautrex_test/core/utils/atm_utils.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/core/utils/privacy_masker.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

/// Standard skip reason identifiers recorded when an SMS fails the parser gate.
class SmsSkipReason {
  SmsSkipReason._();

  static const String badSender = 'bad_sender';
  static const String rejectedKeyword = 'rejected_keyword';
  static const String noDirection = 'no_direction';
  static const String noAmount = 'no_amount';
}

/// Detailed parse outcome returning either a [transaction] or the [skipReason].
class SmsParseResult {
  final Transaction? transaction;
  final String? skipReason;
  final String? bankLabel;
  final String? accountSuffix;

  const SmsParseResult({
    this.transaction,
    this.skipReason,
    this.bankLabel,
    this.accountSuffix,
  });
}

/// Pure Dart SMS parser for extracting structured payment transactions
/// from Indian bank and UPI SMS alerts with zero external dependencies.
class SmsParser {
  SmsParser._();

  /// Lookup map from TRAI sender middle token to friendly bank label.
  /// Unknown tokens return the token text itself and never block parsing.
  static const Map<String, String> bankLabelMap = <String, String>{
    'BOIIND': 'Bank of India',
    'BOISMS': 'Bank of India',
    'BOITXN': 'Bank of India',
    'HDFCBK': 'HDFC Bank',
    'HDFC': 'HDFC Bank',
    'PNBSMS': 'PNB',
    'PNB': 'PNB',
    'PUNBNK': 'PNB',
    'SBIINB': 'SBI',
    'SBIPSG': 'SBI',
    'SBIUPI': 'SBI',
    'SBICRD': 'SBI',
    'SBISMS': 'SBI',
    'SBI': 'SBI',
    'ICICIB': 'ICICI',
    'ICICIT': 'ICICI',
    'ICICI': 'ICICI',
    'AXISBK': 'Axis',
    'AXIS': 'Axis',
    'KOTAKB': 'Kotak',
    'KOTAK': 'Kotak',
    'CANBNK': 'Canara',
    'CANARA': 'Canara',
    'UNIONB': 'Union Bank',
    'UNION': 'Union Bank',
    'UBI': 'Union Bank',
    'BOBTXN': 'Bank of Baroda',
    'BOB': 'Bank of Baroda',
    'IDFCFB': 'IDFC First',
    'IDFC': 'IDFC First',
    'YESBNK': 'Yes Bank',
    'YESB': 'Yes Bank',
    'INDBNK': 'Indian Bank',
    'PAYTMB': 'Paytm Payments Bank',
    'PAYTM': 'Paytm Payments Bank',
    'INDUSB': 'IndusInd Bank',
    'FEDBNK': 'Federal Bank',
    'AUBANK': 'AU Small Finance Bank',
    'RBLBNK': 'RBL Bank',
    'SCBL': 'Standard Chartered',
    'SCISMS': 'Standard Chartered',
    'CITIBK': 'Citibank',
  };

  /// TRAI DLT header format: `^[A-Z]{2}-[A-Z0-9]{3,10}(-[A-Z])?$` (case-insensitive).
  static final RegExp _traiHeaderRegex = RegExp(
    r'^[A-Z]{2}-([A-Z0-9]{3,10})(?:-[A-Z])?$',
    caseSensitive: false,
  );

  /// Obvious non-financial e-commerce / food / telecom senders to exclude.
  static final RegExp _nonBankSenderRegex = RegExp(
    r'(?:SWIGGY|ZOMATO|AMAZON|FLPKRT|FLIPKART|DOMINOS?|AIRTEL|VI-CARE|MYNTRA)',
    caseSensitive: false,
  );

  static final RegExp _phoneNumberRegex = RegExp(r'^\+?[0-9]{6,15}$');

  static final RegExp _accountSuffixRegex = RegExp(
    r'(?:A/c|Ac|a/c|account|Acct|Bank)\s*(?:no\.?|is)?\s*(?:ending(?:\s+with)?\s*)?(?:X+|\*+|•+)?(\d{3,18})\b',
    caseSensitive: false,
  );

  static const Map<String, int> _monthMap = <String, int>{
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  /// Extracts the bank/sender token from a TRAI header (`JD-BOIIND-S` -> `BOIIND`)
  /// or returns the trimmed uppercase sender if there are no hyphens.
  static String? extractSenderToken(String sender) {
    final upper = sender.trim().toUpperCase();
    if (upper.isEmpty) return null;
    final traiMatch = _traiHeaderRegex.firstMatch(upper);
    if (traiMatch != null) {
      return traiMatch.group(1)!.toUpperCase();
    }
    if (RegExp(r'^[A-Z0-9]{3,10}$').hasMatch(upper)) {
      return upper;
    }
    return null;
  }

  /// Resolves a human-friendly bank label from the sender token lookup map,
  /// falling back to the raw token string for unknown tokens. Never returns a blocker.
  static String? extractBankLabel(String sender) {
    final token = extractSenderToken(sender);
    if (token == null || token.isEmpty) return null;
    return bankLabelMap[token] ?? token;
  }

  /// Accepts TRAI DLT transactional/service headers (`^[A-Z]{2}-[A-Z0-9]{3,10}(-[A-Z])?$`)
  /// regardless of bank allowlist, rejecting `-P` (promo) and `-G` (govt) suffixes,
  /// personal phone numbers, and non-financial brand headers. Also accepts known bare
  /// bank shortcodes without telecom prefixes (e.g. `HDFCBK`, `PNBSMS`, `PAYTMB`).
  static bool isBankSender(String sender) {
    final trimmed = sender.trim();
    if (trimmed.isEmpty) return false;

    final compact = trimmed.replaceAll(RegExp(r'[\s-]'), '');
    if (_phoneNumberRegex.hasMatch(compact)) return false;

    final upper = trimmed.toUpperCase();
    if (upper.endsWith('-P') || upper.endsWith('-G')) {
      return false;
    }

    if (_nonBankSenderRegex.hasMatch(upper)) {
      return false;
    }

    if (_traiHeaderRegex.hasMatch(upper)) {
      return true;
    }

    // Legacy bare bank shortcode without 2-letter TRAI prefix (e.g. HDFCBK, PNBSMS, PAYTMB)
    return bankLabelMap.containsKey(upper);
  }

  /// Extracts the 9–14 digit UPI reference number from an SMS body, or returns null.
  static String? extractUpiRef(String body) {
    return _extractUpiRef(body);
  }

  /// Extracts trailing 3–6 digits of the account/card suffix (e.g. `5873` from
  /// `A/cXX5873`, `Ac XX5873`, or last 4 digits `8910` from `A/c 123456788910`).
  static String? extractAccountSuffix(String body) {
    final match = _accountSuffixRegex.firstMatch(body);
    if (match != null) {
      final digits = match.group(1)!;
      return digits.length > 6 ? digits.substring(digits.length - 4) : digits;
    }
    final cardMatch = RegExp(
      r'Card\s+(?:ending(?:\s+with)?\s*)?(?:x|X|\*|•)?(\d{3,18})\b',
      caseSensitive: false,
    ).firstMatch(body);
    if (cardMatch != null) {
      final digits = cardMatch.group(1)!;
      return digits.length > 6 ? digits.substring(digits.length - 4) : digits;
    }
    return null;
  }

  static final RegExp _availableBalanceRegex = RegExp(
    r'(?:Avl\.?\s*Bal(?:ance)?|Available\s+Bal(?:ance)?)\s*(?:is|:|-)?\s*(?:(?:INR|Rs\.?|₹)\s*)?([\d,]+(?:\.\d{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _bankBalWithCurrencyRegex = RegExp(
    r'(?:^|[.\s])Bal\s+(?:INR|Rs\.?|₹)\s*([\d,]+(?:\.\d{1,2})?)',
    caseSensitive: false,
  );

  /// Strictly extracts available balance in paise from explicit "Avl Bal" /
  /// "Available balance" fields (ignoring limits, min balance, or other numbers).
  static int? extractAvailableBalancePaise(String body) {
    final match = _availableBalanceRegex.firstMatch(body);
    if (match == null) return null;
    final raw = match.group(1);
    if (raw == null || raw.isEmpty) return null;
    return CurrencyUtils.parseRupeesToPaise(raw);
  }

  /// Extracts available balance in paise (e.g. from `Avl Bal Rs 2157.49`,
  /// `Available balance INR 5000`, or PNB `. Bal INR 13423.50`).
  static int? extractBalancePaise(String body) {
    final strict = extractAvailableBalancePaise(body);
    if (strict != null) return strict;

    final match = _bankBalWithCurrencyRegex.firstMatch(body);
    if (match == null) return null;
    final raw = match.group(1);
    if (raw == null || raw.isEmpty) return null;
    return CurrencyUtils.parseRupeesToPaise(raw);
  }

  /// Parses an in-text date (`ddMMMyy` e.g. `08Dec26` or `dd-MM-yy` e.g. `09-12-26`)
  /// in local time if present, or returns `null`.
  static DateTime? extractInTextDate(String body) {
    // 1. ddMMMyy or dd-MMM-yy (e.g. 08Dec26, 25-OCT-26)
    final mmmMatch = RegExp(
      r'\b(\d{2})[-\s]?([A-Za-z]{3})[-\s]?(\d{2,4})\b',
    ).firstMatch(body);
    if (mmmMatch != null) {
      final day = int.tryParse(mmmMatch.group(1)!);
      final month = _monthMap[mmmMatch.group(2)!.toLowerCase()];
      final rawYear = int.tryParse(mmmMatch.group(3)!);
      if (day != null && month != null && rawYear != null) {
        final year = rawYear < 100 ? 2000 + rawYear : rawYear;
        if (day >= 1 && day <= 31) {
          return DateTime(year, month, day);
        }
      }
    }

    // 2. dd-MM-yy or dd/MM/yy or dd-MM-yyyy
    final numMatch = RegExp(
      r'\b(\d{2})[-/](\d{2})[-/](\d{2,4})\b',
    ).firstMatch(body);
    if (numMatch != null) {
      final day = int.tryParse(numMatch.group(1)!);
      final month = int.tryParse(numMatch.group(2)!);
      final rawYear = int.tryParse(numMatch.group(3)!);
      if (day != null &&
          month != null &&
          rawYear != null &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        final year = rawYear < 100 ? 2000 + rawYear : rawYear;
        return DateTime(year, month, day);
      }
    }

    return null;
  }

  /// Parses an SMS body and sender ID into a [Transaction].
  static Transaction? parse({
    required String body,
    required String sender,
    DateTime? timestamp,
  }) {
    return parseDetailed(
      body: body,
      sender: sender,
      timestamp: timestamp,
    ).transaction;
  }

  /// Bank-agnostic gate + tolerant extractor returning either a [Transaction]
  /// or an explicit [SmsSkipReason].
  static SmsParseResult parseDetailed({
    required String body,
    required String sender,
    DateTime? timestamp,
  }) {
    if (!isBankSender(sender)) {
      return const SmsParseResult(skipReason: SmsSkipReason.badSender);
    }

    final cleanBody = body.trim();
    if (cleanBody.isEmpty) {
      return const SmsParseResult(skipReason: SmsSkipReason.noDirection);
    }

    final lower = cleanBody.toLowerCase();

    if (_isOtpMessage(lower) ||
        _isFailedOrDeclined(lower) ||
        _isPromotionalOrLoan(lower) ||
        (lower.contains('mandate') &&
            (lower.contains('created') || lower.contains('scheduled')))) {
      return const SmsParseResult(skipReason: SmsSkipReason.rejectedKeyword);
    }

    final direction = _extractDirection(lower);
    if (direction == null) {
      return const SmsParseResult(skipReason: SmsSkipReason.noDirection);
    }

    final amountPaise = _extractAmount(cleanBody, lower);
    if (amountPaise == null || amountPaise <= 0) {
      return const SmsParseResult(skipReason: SmsSkipReason.noAmount);
    }

    final upiRef = _extractUpiRef(cleanBody);
    final balancePaise = extractAvailableBalancePaise(cleanBody);
    final accountHint = _extractAccountHint(cleanBody);
    final accountSuffix = extractAccountSuffix(cleanBody);
    final bankLabel = extractBankLabel(sender);
    final merchant = _extractMerchant(cleanBody, lower, direction);
    final autoCategory = CategoryRule.categorise(merchant, cleanBody);
    final effectiveTimestamp =
        timestamp ?? extractInTextDate(cleanBody) ?? DateTime.now();

    final initialKind = TransferClassifier.hasTransferKeywords(merchant, cleanBody)
        ? TransactionKind.transfer
        : (direction == TransactionDirection.credit
            ? TransactionKind.income
            : TransactionKind.spend);

    final cleanSender = sender.trim();
    final vpa = MerchantNormaliser.extractVpa(merchant, cleanBody);
    final tx = Transaction(
      amount: amountPaise,
      direction: direction,
      merchant: merchant,
      accountHint: accountHint,
      timestamp: effectiveTimestamp,
      rawText: PrivacyMasker.maskRawText(body),
      sourceType: TransactionSourceType.sms,
      category: autoCategory,
      upiRef: upiRef,
      kind: initialKind,
      balancePaise: balancePaise,
      sender: cleanSender.isEmpty ? null : cleanSender,
      vpa: vpa,
    );

    return SmsParseResult(
      transaction: tx,
      bankLabel: bankLabel,
      accountSuffix: accountSuffix,
    );
  }

  static bool _isOtpMessage(String lower) {
    return RegExp(
          r'\botp\b|one[\s-]+time\s+password|verification\s+code|security\s+code',
        ).hasMatch(lower) ||
        lower.contains('do not share') ||
        (lower.contains('valid for') && lower.contains('min'));
  }

  static bool _isFailedOrDeclined(String lower) {
    return RegExp(
          r'\b(?:failed|declined|unsuccessful|cancelled|rejected|bounced|reversed)\b',
        ).hasMatch(lower) ||
        lower.contains('reversal pending') ||
        lower.contains('timed out') ||
        lower.contains('could not be processed') ||
        lower.contains('could not be completed') ||
        lower.contains('insufficient funds') ||
        lower.contains('transaction limit exceeded');
  }

  static bool _isPromotionalOrLoan(String lower) {
    if (RegExp(r'pre[\s-]?approved|\boffers?\b|\bclick\b').hasMatch(lower)) {
      return true;
    }
    return lower.contains('http') ||
        RegExp(r'\brequested\b').hasMatch(lower) ||
        lower.contains('emi offer') ||
        lower.contains('apply for loan') ||
        lower.contains('instant personal loan') ||
        (lower.contains('eligible for') && lower.contains('loan')) ||
        lower.contains('congratulations!') ||
        lower.contains('discount coupon') ||
        lower.contains('upgrade your card');
  }

  static TransactionDirection? _extractDirection(String lower) {
    final debitRegex = RegExp(
      r'\b(?:debited|spent|withdrawn|sent|paid|trf\s+to|transfer\s+to|dr)\b',
    );
    final creditRegex = RegExp(
      r'\b(?:credited|received|deposited|refunded|cr)\b',
    );

    final debitMatch = debitRegex.firstMatch(lower);
    final creditMatch = creditRegex.firstMatch(lower);

    if (debitMatch != null && creditMatch == null) {
      return TransactionDirection.debit;
    }
    if (creditMatch != null && debitMatch == null) {
      return TransactionDirection.credit;
    }
    if (debitMatch != null && creditMatch != null) {
      // Earliest keyword wins (e.g. "Rs.32.00 debited ... and credited to Delhi Metro" -> debit)
      return debitMatch.start <= creditMatch.start
          ? TransactionDirection.debit
          : TransactionDirection.credit;
    }
    return null;
  }

  static int? _extractAmount(String body, String lower) {
    // Strategy 1: Amount attached to action keywords (require currency prefix or explicit action phrasing)
    final actionRegexes = [
      RegExp(
        r'(?:debited|credited|paid|sent|received|spent|withdrawn|deposited)\s+(?:by|for|with|of)?\s*(?:(?:INR|Rs\.?|₹)\s*)?([0-9,]+(?:\.[0-9]{1,2})?)',
        caseSensitive: false,
      ),
      RegExp(
        r'(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]{1,2})?)\s+(?:has\s+been\s+)?(?:debited|credited|paid|sent|received|withdrawn|spent|deposited)',
        caseSensitive: false,
      ),
      RegExp(
        r'(?:Paid|Sent|Received|Withdrawn|Deposited)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]{1,2})?)',
        caseSensitive: false,
      ),
    ];

    for (final regex in actionRegexes) {
      final match = regex.firstMatch(body);
      if (match != null) {
        final amtStr = match.group(1);
        if (amtStr != null) {
          final paise = CurrencyUtils.parseRupeesToPaise(amtStr);
          if (paise != null && paise > 0) return paise;
        }
      }
    }

    // Strategy 2: Scan explicit currency matches (Rs./INR/₹), skipping trailing balance/limit amounts
    final genericRegex = RegExp(
      r'(?:Rs\.?|INR|₹)\s*([\d,]+(?:\.\d{1,2})?)',
      caseSensitive: false,
    );
    for (final match in genericRegex.allMatches(body)) {
      final startIndex = match.start;
      final precedingText = body
          .substring(startIndex > 25 ? startIndex - 25 : 0, startIndex)
          .toLowerCase();

      if (precedingText.contains('bal') ||
          precedingText.contains('balance') ||
          precedingText.contains('lmt') ||
          precedingText.contains('limit')) {
        continue;
      }

      final amtStr = match.group(1);
      if (amtStr != null) {
        final paise = CurrencyUtils.parseRupeesToPaise(amtStr);
        if (paise != null && paise > 0) return paise;
      }
    }

    return null;
  }

  static String? _extractUpiRef(String body) {
    // Priority order matches 9-14 digit UPI refs cleanly even when glued to ".Avl" or ".Bal".
    // Never matches standalone helpline numbers like "Call 18001031906".
    final refPatterns = [
      RegExp(r'UPI:(?<!\d)(\d{9,14})(?!\d)', caseSensitive: false),
      RegExp(
        r'(?:UPI\s*Ref\s*No\.?|UPI\s*Ref)\s*[:\-]?\s*(?<!\d)(\d{9,14})(?!\d)',
        caseSensitive: false,
      ),
      RegExp(
        r'\bRef\s*No\.?\s*[:\-]?\s*(?<!\d)(\d{9,14})(?!\d)',
        caseSensitive: false,
      ),
      RegExp(
        r'\bRef\s*[:\-]?\s*(?<!\d)(\d{9,14})(?!\d)',
        caseSensitive: false,
      ),
      RegExp(r'\bUPI-(\d{9,14})\b', caseSensitive: false),
      RegExp(r'Application\s+No\.?\s*(\d{9,14})\b', caseSensitive: false),
      RegExp(
        r'\bRef(?:erence)?(?:\s*No\.?)?[\s:/#-]+(?<!\d)(\d{9,14})(?!\d)',
        caseSensitive: false,
      ),
      RegExp(
        r'(?:UPI\s*(?:Ref(?:erence)?(?:\s*No\.?)?|RRN|Txn(?:\s*Id)?)|RRN|Refno|UTR)[\s:/#-]+(?<!\d)([0-9A-Za-z]{9,14})(?!\d)',
        caseSensitive: false,
      ),
      RegExp(
        r'UPI[:/](?<!\d)([0-9A-Za-z]{9,14})(?!\d)',
        caseSensitive: false,
      ),
    ];

    for (final pattern in refPatterns) {
      final match = pattern.firstMatch(body);
      if (match != null) {
        return match.group(1);
      }
    }

    return null;
  }

  static String? _extractAccountHint(String body) {
    // Handles "A/cXX5873", "Ac XX5873", "A/c XX4589", "Account XX1234", "Card ending 6789", "A/C *1234"
    final acctPatterns = [
      RegExp(
        r'(?:A/c|Ac|Account|Acct|Bank)\s*(?:no\.?|is|ending(?:\s+with)?)?\s*(XX+[0-9]{3,6}|[*Xx.-]*[0-9]{3,6})\b',
        caseSensitive: false,
      ),
      RegExp(
        r'Card\s+(?:ending(?:\s+with)?\s*)?(?:x|X|\*)?([0-9]{3,6})\b',
        caseSensitive: false,
      ),
      RegExp(r'\b(XX[0-9]{3,6})\b', caseSensitive: false),
    ];

    for (final pattern in acctPatterns) {
      final match = pattern.firstMatch(body);
      if (match != null) {
        var hint = match.group(1)!.trim();
        if (hint.startsWith('*') || hint.startsWith('.')) {
          hint = hint.replaceAll(RegExp(r'^[*.]*'), '');
        }
        return hint.toUpperCase();
      }
    }

    return null;
  }

  static String _collapseSpaces(String raw) {
    return raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _extractMerchant(
    String body,
    String lower,
    TransactionDirection direction,
  ) {
    if (AtmUtils.isAtmWithdrawal(body)) {
      return 'ATM withdrawal';
    }

    // Bank of India & generic debit format: "credited to <payee> via|on ..."
    // Preserves case and collapses multiple spaces to one.
    if (direction == TransactionDirection.debit) {
      final creditedToMatch = RegExp(
        r'credited\s+to\s+(.+?)\s+(?:via|on)\b',
        caseSensitive: false,
      ).firstMatch(body);
      if (creditedToMatch != null) {
        final collapsed = _collapseSpaces(creditedToMatch.group(1)!);
        if (collapsed.isNotEmpty && !MerchantNormaliser.isJunkPayee(collapsed)) {
          return collapsed;
        }
      }
    }

    // Format B: "towards <NAME> on"
    final towardsMatch = RegExp(
      r'towards\s+([A-Za-z0-9@._\s&-]+?)\s+on\b',
      caseSensitive: false,
    ).firstMatch(body);
    if (towardsMatch != null) {
      final m = MerchantNormaliser.normalise(towardsMatch.group(1)!);
      if (m.isNotEmpty && m != MerchantNormaliser.unknownPayee) {
        return m;
      }
    }

    // Multiline pattern: "To <Payee>" as a standalone line (debit)
    if (direction == TransactionDirection.debit) {
      final toLineMatch = RegExp(
        r'^\s*To\s+([^\r\n]+)',
        multiLine: true,
        caseSensitive: false,
      ).firstMatch(body);
      if (toLineMatch != null) {
        final m = MerchantNormaliser.normalise(toLineMatch.group(1)!);
        if (m.isNotEmpty &&
            m != MerchantNormaliser.unknownPayee &&
            !m.toLowerCase().startsWith('vpa') &&
            !m.toLowerCase().startsWith('7308080808')) {
          return m;
        }
      }
    }

    // Multiline pattern: "From <Sender>" as a standalone line (credit)
    if (direction == TransactionDirection.credit) {
      final fromLineMatch = RegExp(
        r'^\s*From\s+([^\r\n]+)',
        multiLine: true,
        caseSensitive: false,
      ).firstMatch(body);
      if (fromLineMatch != null) {
        final m = MerchantNormaliser.normalise(fromLineMatch.group(1)!);
        if (m.isNotEmpty &&
            m != MerchantNormaliser.unknownPayee &&
            !m.toLowerCase().contains('bank') &&
            !m.toLowerCase().startsWith('a/c')) {
          return m;
        }
      }
    }

    // Pattern 1: VPA
    final vpaMatch = RegExp(
      r'(?:by\s+VPA|to\s+VPA|VPA)\s+([A-Za-z0-9@._-]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (vpaMatch != null) {
      final vpa = vpaMatch.group(1)!.trim();
      return MerchantNormaliser.normalise(vpa);
    }

    // Pattern 2: "Info: <Merchant>"
    final infoUpiMatch = RegExp(
      r'Info:\s*UPI-[0-9]+-([A-Za-z0-9@._\s&-]+?)(?:\.|\s+(?:on|dated|bal|avl|inr|rs)|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (infoUpiMatch != null) {
      final m = MerchantNormaliser.normalise(infoUpiMatch.group(1)!);
      if (m.isNotEmpty && m != MerchantNormaliser.unknownPayee) {
        return m;
      }
    }

    final infoMatch = RegExp(
      r'Info:\s*([A-Za-z0-9@._\s&-]+?)(?:\.|\s+(?:UPI|Ref|on|dated|Avl|INR|Rs)|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (infoMatch != null) {
      final raw = infoMatch.group(1)!;
      final stripped = raw.replaceFirst(
        RegExp(r'^UPI-[0-9]+-', caseSensitive: false),
        '',
      );
      final m = MerchantNormaliser.normalise(stripped);
      if (m.isNotEmpty && m != MerchantNormaliser.unknownPayee) return m;
    }

    // Pattern 3: "to <Merchant>" or "trf to <Merchant>" (for debit)
    if (direction == TransactionDirection.debit) {
      final toMatch = RegExp(
        r'(?:trf\s+to|transfer\s+to|paid\s+to|to)\s+([A-Za-z0-9@._\s&-]+?)(?:\r?\n|\s+(?:UPI|Ref|Refno|on|dated|Avl|Bal|using|via|\.|$))',
        caseSensitive: false,
      ).firstMatch(body);
      if (toMatch != null) {
        final m = MerchantNormaliser.normalise(toMatch.group(1)!);
        if (m.isNotEmpty && m != MerchantNormaliser.unknownPayee) return m;
      }

      final atMatch = RegExp(
        r'at\s+([A-Za-z0-9@._\s&-]+?)(?:\r?\n|\s+(?:on|dated|Avl|Bal|via|\.|$))',
        caseSensitive: false,
      ).firstMatch(body);
      if (atMatch != null) {
        final m = MerchantNormaliser.normalise(atMatch.group(1)!);
        if (m.isNotEmpty && m != MerchantNormaliser.unknownPayee) return m;
      }
    }

    // Pattern 4: "from <Sender>" (for credit)
    if (direction == TransactionDirection.credit) {
      final fromMatch = RegExp(
        r'(?:transfer\s+from|from)\s+([A-Za-z0-9@._\s&-]+?)(?:\r?\n|\s+(?:UPI|Ref|Ref\s*No|on|dated|Avl|Bal|\.|$))',
        caseSensitive: false,
      ).firstMatch(body);
      if (fromMatch != null) {
        final m = MerchantNormaliser.normalise(fromMatch.group(1)!);
        if (m.isNotEmpty && m != MerchantNormaliser.unknownPayee) return m;
      }

      // Credits with "by UPI ref" have no payer name -> use "UPI credit", never invent a name
      if (RegExp(r'\bby\s+UPI\b', caseSensitive: false).hasMatch(body)) {
        return 'UPI credit';
      }
    }

    return MerchantNormaliser.unknownPayee;
  }
}
