/// Pure Dart utility to clean, format, and normalise extracted merchant / payee names.
class MerchantNormaliser {
  MerchantNormaliser._();

  static const String unknownPayee = 'Unknown payee';

  /// Matches standard UPI VPA identifiers such as `merchant@okicici` or `foo.bar-1@ybl`.
  static final RegExp vpaRegex = RegExp(r'^[\w.\-]+@\w+$');

  static final RegExp _embeddedVpaRegex = RegExp(
    r'(?:^|[\s:(])([\w.\-]+@\w+)(?=$|[\s).,;])',
  );

  /// Returns true when [value] matches a UPI VPA (`^[\w.\-]+@\w+$`).
  static bool isVpa(String? value) {
    if (value == null) return false;
    return vpaRegex.hasMatch(value.trim());
  }

  /// Formats a stored merchant string for UI display.
  /// VPAs matching `^[\w.\-]+@\w+$` are formatted as `"UPI · <vpa>"`.
  static String formatDisplay(String merchant) {
    final trimmed = merchant.trim();
    if (trimmed.isEmpty) return unknownPayee;
    if (vpaRegex.hasMatch(trimmed)) {
      return 'UPI · $trimmed';
    }
    return trimmed;
  }

  /// Extracts the normalised lowercase VPA from [merchant] or fallback [rawText], if present.
  static String? extractVpa(String merchant, [String? rawText]) {
    final cleanMerchant = merchant.trim();
    if (vpaRegex.hasMatch(cleanMerchant)) {
      return cleanMerchant.toLowerCase();
    }
    if (rawText != null && rawText.isNotEmpty) {
      final match = _embeddedVpaRegex.firstMatch(rawText);
      if (match != null) {
        return match.group(1)!.trim().toLowerCase();
      }
    }
    return null;
  }

  /// Returns true when [rawText] contains the exact [vpa] as a standalone token.
  static bool containsVpa(String rawText, String vpa) {
    final normVpa = vpa.trim().toLowerCase();
    if (normVpa.isEmpty || rawText.isEmpty) return false;
    final tokenRegex = RegExp(
      '(?:^|[\\s:(])${RegExp.escape(normVpa)}(?=\$|[\\s).,;])',
      caseSensitive: false,
    );
    return tokenRegex.hasMatch(rawText);
  }

  /// Normalises raw payee string according to Phase 5.1 rules:
  /// 1. Collapses repeated whitespace.
  /// 2. Strips trailing " thru", " via", "thru UPI".
  /// 3. Trims leading/trailing punctuation.
  /// 4. Converts generic UPI placeholder tokens ("UPI-...", "UPI Payment") to "Unknown payee".
  /// 5. Applies Title Case only to names that are ALL CAPS and longer than 4 characters.
  /// 6. Truncates nothing.
  static String normalise(String? raw) {
    if (raw == null) return unknownPayee;

    var cleaned = raw.trim();
    if (cleaned.isEmpty) return unknownPayee;

    // 1. Collapse repeated whitespace using split and join
    final tokens = cleaned.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return unknownPayee;
    cleaned = tokens.join(' ');

    // 2. Strip trailing " thru UPI", " thru", " via" (max 5 iterations)
    for (int i = 0; i < 5; i++) {
      final lower = cleaned.toLowerCase();
      if (lower.endsWith(' thru upi')) {
        cleaned = cleaned.substring(0, cleaned.length - 9).trim();
      } else if (lower.endsWith(' thru')) {
        cleaned = cleaned.substring(0, cleaned.length - 5).trim();
      } else if (lower.endsWith(' via')) {
        cleaned = cleaned.substring(0, cleaned.length - 4).trim();
      } else {
        break;
      }
    }

    // 3. Trim punctuation from start and end
    cleaned = _trimPunctuation(cleaned);
    if (cleaned.isEmpty) return unknownPayee;

    // 4. Check for junk strings and generic placeholders
    if (isJunkPayee(cleaned)) {
      return unknownPayee;
    }

    // 5. Apply Title Case only to names that are ALL CAPS and longer than 4 characters
    final hasUppercase = RegExp(r'[A-Z]').hasMatch(cleaned);
    final hasLowercase = RegExp(r'[a-z]').hasMatch(cleaned);

    if (hasUppercase && !hasLowercase && cleaned.length > 4) {
      cleaned = _toTitleCase(cleaned);
    }

    return cleaned;
  }

  /// Returns true if [s] is a placeholder or junk string:
  /// - Any token matching ^[A-Za-z0-9]{20,}(-X+\d*)?$
  /// - Any string containing 'XXXX' (case-insensitive)
  /// - Any masked account pattern (\bX{2,}\d{2,}\b, e.g. 'HDFC Bank XX8910')
  /// - Bare ref-like string (all digits or digits with dashes/spaces, or ref/rrn/utr prefix)
  /// - Generic placeholders ('UPI Payment', 'Unknown payee', 'UPI', 'UPI-...', etc.)
  static bool isJunkPayee(String? s) {
    if (s == null) return true;
    final trimmed = s.trim();
    if (trimmed.isEmpty) return true;

    final lower = trimmed.toLowerCase();
    if (lower == 'unknown payee' ||
        lower == 'unknown' ||
        lower == 'upi payment' ||
        lower == 'bank credit' ||
        lower == 'upi' ||
        lower.startsWith('upi-') ||
        _isGenericUpiToken(trimmed)) {
      return true;
    }

    // Any string containing 'XXXX' (case-insensitive)
    if (lower.contains('xxxx')) {
      return true;
    }

    // Masked account pattern (e.g. 'HDFC Bank XX8910', 'XX1234', 'XXXX9924')
    if (RegExp(r'\bX{2,}\d{2,}\b', caseSensitive: false).hasMatch(trimmed)) {
      return true;
    }

    // Any token matching ^[A-Za-z0-9]{20,}(-X+\d*)?$
    final junkTokenRegex = RegExp(r'^[A-Za-z0-9]{20,}(?:-[Xx]+\d*)?$');
    if (junkTokenRegex.hasMatch(trimmed)) {
      return true;
    }
    if (trimmed.split(RegExp(r'\s+')).any((tok) => junkTokenRegex.hasMatch(tok))) {
      return true;
    }

    // Bare ref-like string (e.g. only digits, dashes, spaces)
    final digitsOnly = trimmed.replaceAll(RegExp(r'[\s-]'), '');
    if (digitsOnly.isNotEmpty && RegExp(r'^\d+$').hasMatch(digitsOnly)) {
      return true;
    }
    if (RegExp(r'^(?:ref(?:erence)?|rrn|utr|txn|upi)[\s:#-]*[0-9A-Za-z]+$', caseSensitive: false).hasMatch(trimmed)) {
      return true;
    }

    return false;
  }

  static bool _isGenericUpiToken(String s) {
    final lower = s.toLowerCase();
    if (!lower.startsWith('upi')) return false;
    // Check if remainder is digits, dashes, spaces
    final rest = lower.substring(3).trim();
    if (rest.startsWith('-') || rest.startsWith(':')) {
      return true;
    }
    return RegExp(r'^[0-9\s-]+$').hasMatch(rest);
  }

  static String _trimPunctuation(String s) {
    const punct = '.,-_:;*#~`!?"\'/\\|()[]{}';
    int start = 0;
    while (start < s.length && punct.contains(s[start])) {
      start++;
    }
    int end = s.length;
    while (end > start && punct.contains(s[end - 1])) {
      end--;
    }
    return s.substring(start, end).trim();
  }

  static String _toTitleCase(String text) {
    return text.split(' ').map((word) {
      if (word.isEmpty) return word;
      if (word.contains('-')) {
        return word.split('-').map((sub) {
          if (sub.isEmpty) return sub;
          return sub[0].toUpperCase() + sub.substring(1).toLowerCase();
        }).join('-');
      }
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    }).join(' ');
  }
}
