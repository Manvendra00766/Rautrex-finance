/// Utility functions for currency and financial amount calculations.
/// Guarantees that amount conversions to integer paise NEVER use floating-point `double`
/// to avoid binary precision loss (e.g. 149.50 * 100 resulting in 14949.999999999998).
class CurrencyUtils {
  CurrencyUtils._();

  /// Converts a rupee string (e.g. "149.50", "1,299.05", "₹ 25,000", "Rs. 450", "0.75")
  /// into integer paise (1 Rupee = 100 paise) purely using integer arithmetic.
  /// Returns `null` if [input] cannot be parsed into a valid financial amount.
  static int? parseRupeesToPaise(String input) {
    if (input.trim().isEmpty) return null;

    // Remove commas, Rupee symbols, currency text and whitespace
    var cleaned = input.replaceAll(',', '').replaceAll(RegExp(r'[₹\s]'), '');
    cleaned = cleaned.replaceFirst(
      RegExp(r'^(?:Rs\.?|INR)\s*', caseSensitive: false),
      '',
    );
    cleaned = cleaned.trim();

    if (cleaned.isEmpty) return null;

    // Validate that only digits and an optional single decimal point remain
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(cleaned)) {
      return null;
    }

    final dotIndex = cleaned.indexOf('.');
    if (dotIndex == -1) {
      // Whole rupee amount without decimals (e.g. "500" -> 50000 paise)
      final rupees = int.tryParse(cleaned);
      if (rupees == null) return null;
      return rupees * 100;
    }

    final rupeesStr = cleaned.substring(0, dotIndex);
    final paiseStr = cleaned.substring(dotIndex + 1);

    final rupees = int.tryParse(rupeesStr.isEmpty ? '0' : rupeesStr);
    if (rupees == null) return null;

    int paisePart = 0;
    if (paiseStr.isNotEmpty) {
      if (paiseStr.length == 1) {
        // e.g. .5 -> 50 paise
        final p = int.tryParse(paiseStr);
        if (p == null) return null;
        paisePart = p * 10;
      } else {
        // Take the first two digits (e.g. .05 -> 5 paise, .50 -> 50 paise, .456 -> 45 paise)
        final twoDigits = paiseStr.substring(0, 2);
        final p = int.tryParse(twoDigits);
        if (p == null) return null;
        paisePart = p;
      }
    }

    return (rupees * 100) + paisePart;
  }

  /// Formats amount in integer paise to Indian Rupee string using standard Indian digit grouping:
  /// ₹1,23,456.78 (last 3 digits grouped, then groups of 2 digits).
  /// Strictly uses pure integer arithmetic, never floating point.
  static String formatPaiseToRupees(
    int paise, {
    bool includeSymbol = true,
    bool showPositiveSign = false,
  }) {
    final isNegative = paise < 0;
    final absPaise = paise.abs();
    final rupees = absPaise ~/ 100;
    final paiseRemainder = absPaise % 100;

    final rupeesStr = _formatIndianGrouping(rupees);
    final paiseStr = paiseRemainder.toString().padLeft(2, '0');

    final symbol = includeSymbol ? '₹' : '';
    final sign = isNegative
        ? '-'
        : (showPositiveSign && paise > 0 ? '+' : '');

    return '$sign$symbol$rupeesStr.$paiseStr';
  }

  static String _formatIndianGrouping(int rupees) {
    final str = rupees.toString();
    if (str.length <= 3) return str;

    final last3 = str.substring(str.length - 3);
    final remaining = str.substring(0, str.length - 3);

    final chunks = <String>[];
    var rem = remaining;
    while (rem.length > 2) {
      chunks.add(rem.substring(rem.length - 2));
      rem = rem.substring(0, rem.length - 2);
    }
    if (rem.isNotEmpty) {
      chunks.add(rem);
    }

    final groupedRemaining = chunks.reversed.join(',');
    return '$groupedRemaining,$last3';
  }
}
