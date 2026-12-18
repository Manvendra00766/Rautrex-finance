import 'package:rautrex_test/core/rules/merchant_normaliser.dart';

/// Pure Dart utility to detect and extract details from ATM and cash withdrawal SMS alerts.
class AtmUtils {
  AtmUtils._();

  static final RegExp _atmPattern = RegExp(
    r'(?:\batm\b|cash\s*wdl|nfs(?:\*|\b)|atm/card\s+txn|withdrawn\s+(?:rs\.?|inr|₹)?[0-9,.]+\s+from.*?\batm\b)',
    caseSensitive: false,
  );

  /// Checks if the SMS text matches ATM / cash-withdrawal patterns.
  static bool isAtmWithdrawal(String body) {
    final lower = body.toLowerCase();
    if (_atmPattern.hasMatch(lower)) return true;

    // Checks "Withdrawn ... At <Location> On" (e.g. HDFC Debit Card ATM withdrawal)
    if (lower.contains('withdrawn') && (lower.contains('card') || lower.contains('a/c')) && lower.contains(' at ')) {
      return true;
    }

    return false;
  }

  /// Extracts the original ATM location text to display as a subtitle.
  static String extractAtmLocation(String body) {
    // Pattern 1: "At <Location> On" (e.g. "At SBI MOULSARI ARCADE DL On 2026-11-03...")
    final atMatch = RegExp(
      r'\bAt\s+([A-Za-z0-9\s.,-]+?)\s+(?:On\b|dated\b|Bal\b)',
      caseSensitive: false,
    ).firstMatch(body);
    if (atMatch != null) {
      final loc = atMatch.group(1)!.trim();
      if (loc.isNotEmpty && !loc.toLowerCase().startsWith('a/c')) {
        return MerchantNormaliser.normalise(loc);
      }
    }

    // Pattern 2: "from ATM <Location>" or "at ATM <Location>"
    final fromAtmMatch = RegExp(
      r'(?:from|at)\s+ATM\s*([A-Za-z0-9\s.,-]+?)(?:\s+(?:on|dated|bal)|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (fromAtmMatch != null) {
      final loc = fromAtmMatch.group(1)!.trim();
      if (loc.isNotEmpty) {
        return MerchantNormaliser.normalise(loc);
      }
    }

    // Pattern 3: NFS pattern (e.g. "NFS*ATM WDL*CONN PLACE*NEW DELHI")
    final nfsMatch = RegExp(
      r'NFS\*(?:ATM\s*WDL\*)?([A-Za-z0-9\s.,*-]+?)(?:\s+(?:on|bal)|\.|$)',
      caseSensitive: false,
    ).firstMatch(body);
    if (nfsMatch != null) {
      final loc = nfsMatch.group(1)!.replaceAll('*', ' ').trim();
      if (loc.isNotEmpty) {
        return MerchantNormaliser.normalise(loc);
      }
    }

    // Pattern 4: Fallback to "from ATM" or "ATM A/c ..."
    final genericMatch = RegExp(
      r'(?:from\s+ATM\s+[A-Za-z0-9\s*]+|ATM\s+A/c\s+[A-Za-z0-9*]+)',
      caseSensitive: false,
    ).firstMatch(body);
    if (genericMatch != null) {
      return genericMatch.group(0)!.trim();
    }

    return 'ATM';
  }
}
