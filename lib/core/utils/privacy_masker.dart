/// Privacy scrubber for persisting masked SMS/notification text without raw PII.
///
/// Preserves sender/bank/transaction keywords and the last 4 digits of account
/// or card numbers, masks VPA local parts as `•••@handle`, drops phone numbers,
/// and replaces all other digit runs of 6 or more digits with `•`.
class PrivacyMasker {
  PrivacyMasker._();

  static final RegExp _accountLongDigitsRegex = RegExp(
    r'\b(A\/?c(?:\s*No\.?)?|Ac(?:\s*No\.?)?|Account(?:\s*(?:No\.?|ending(?:\s+with)?))?|Acct(?:\s*No\.?)?|Card(?:\s*ending(?:\s+with)?)?)(\s*[:\-]?\s*)([X\*•]*)(\d{6,})\b',
    caseSensitive: false,
  );

  // Use a temporary placeholder marker around preserved account last-4 suffixes
  // ONLY if the total number wasn't already reduced below 6 digits (`•1234` is 4 digits).
  static final RegExp _vpaRegex = RegExp(
    r'\b[A-Za-z0-9._-]+@([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*)\b',
  );

  static final RegExp _intlPhoneRegex = RegExp(
    r'(?:\+91[\s-]?\d{5}[\s-]?\d{5}|\+91[\s-]?\d{10}|\+\d{1,3}[\s-]?\d{6,12})\b',
  );

  static final RegExp _contextPhoneRegex = RegExp(
    r'(\b(?:call|helpline|contact|phone|mob(?:ile)?|dial|sms(?:\s+[A-Za-z]+){0,3}\s+to)\s+(?:(?:us|at|on)\s+)*)(\+?91[\s-]?)?(?:\d{3,5}[\s-]?\d{3,5}(?:[\s-]?\d{3,5})?|\d{8,12})\b',
    caseSensitive: false,
  );

  static final RegExp _tollFreeRegex = RegExp(
    r'\b(?:1800|1860)(?:[\s-]?\d{2,5}){1,3}\b',
  );

  static final RegExp _spacedMobileRegex = RegExp(
    r'\b[6-9]\d{4}[\s-]\d{5}\b',
  );

  static final RegExp _refPrefixFollowedBy10DigitsRegex = RegExp(
    r'\b(?:UPI|Ref|RRN|UTR|Txn|IMPS|NEFT)(?:\s*No\.?)?\s*[:\-]?\s*([6-9]\d{9})\b',
    caseSensitive: false,
  );

  static final RegExp _bareMobileRegex = RegExp(r'\b[6-9]\d{9}\b');

  static final RegExp _longDigitRunRegex = RegExp(r'\d{6,}');

  static final RegExp _multiSpaceRegex = RegExp(r'[ \t]{2,}');

  static String maskRawText(String? input) {
    if (input == null || input.isEmpty) return '';

    var result = input;

    // 1. Keep last 4 digits of account/card numbers when full digit run is >= 6.
    //    Wait: replace preceding digits with single bullet `•` + last 4 digits
    //    so e.g. `A/c 123456789012` -> `A/c •9012` (< 6 contiguous digits).
    result = result.replaceAllMapped(_accountLongDigitsRegex, (m) {
      final label = m.group(1)!;
      final sep = m.group(2)!;
      final digits = m.group(4)!;
      final last4 = digits.substring(digits.length - 4);
      return '$label$sep•$last4';
    });

    // 2. Replace any VPA local part with "•••@handle" before phone scrubbing
    //    so numeric VPAs like 9876543210@ybl preserve the handle cleanly.
    result = result.replaceAllMapped(_vpaRegex, (m) => '•••@${m.group(1)}');

    // 3. Temporarily protect 10-digit numbers explicitly labeled as transaction refs
    //    so step 4 turns them into `•` instead of dropping them as phone numbers.
    final protectedRefs = <String>[];
    result = result.replaceAllMapped(_refPrefixFollowedBy10DigitsRegex, (m) {
      final token = '__RAUTREX_REF_${protectedRefs.length}__';
      protectedRefs.add(m.group(0)!);
      return token;
    });

    // 4. Drop phone numbers (international, toll-free, call/SMS helplines, mobile numbers).
    result = result.replaceAll(_intlPhoneRegex, '');
    result = result.replaceAllMapped(
      _contextPhoneRegex,
      (m) => m.group(1)!.trimRight(),
    );
    result = result.replaceAll(_tollFreeRegex, '');
    result = result.replaceAll(_spacedMobileRegex, '');
    result = result.replaceAll(_bareMobileRegex, '');

    for (int i = 0; i < protectedRefs.length; i++) {
      result = result.replaceAll('__RAUTREX_REF_${i}__', protectedRefs[i]);
    }

    // 5. Replace all remaining digit runs of 6 or more (UPI refs, OTPs, etc.) with "•".
    result = result.replaceAll(_longDigitRunRegex, '•');

    // 6. Clean whitespace artifacts left behind by dropped phone numbers while preserving newlines.
    final lines = result.split('\n').map((line) {
      var cleaned = line.replaceAll(_multiSpaceRegex, ' ');
      cleaned = cleaned.replaceAll(RegExp(r'\s+([,;:.!?])'), r'$1');
      cleaned = cleaned.replaceAll(RegExp(r'/\s+'), '/');
      cleaned = cleaned.replaceAll(RegExp(r'\s+/'), '/');
      return cleaned.trim();
    }).where((line) => line.isNotEmpty);

    return lines.join('\n').trim();
  }
}
