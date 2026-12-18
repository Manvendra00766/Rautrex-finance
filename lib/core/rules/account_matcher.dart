import 'package:rautrex_test/features/profile/data/user_account.dart';

/// Pure Dart utility that matches a transaction's [accountHint] (e.g. "XX8910", "8910")
/// against the user's configured [UserAccount] list.
class AccountMatcher {
  AccountMatcher._();

  static const Set<String> _genericBankWords = <String>{
    'bank',
    'ltd',
    'limited',
    'payments',
    'payment',
    'india',
    'of',
    'the',
    'co',
    'corp',
  };

  /// Matches [accountHint] against [accounts] by trailing 4 digits.
  /// When multiple accounts share the same suffix, [bankHint] and [rawText]
  /// are used strictly as tiebreakers.
  static UserAccount? match(
    String? accountHint,
    List<UserAccount> accounts, {
    String? rawText,
    String? bankHint,
  }) {
    if (accountHint == null || accounts.isEmpty) return null;

    final suffix = extractTrailing4Digits(accountHint);
    if (suffix == null) return null;

    final matches = accounts
        .where((account) => account.suffix.trim().toUpperCase() == suffix)
        .toList();

    if (matches.isEmpty) return null;
    if (matches.length == 1) return matches.first;

    final contextParts = <String>[
      if (bankHint != null && bankHint.trim().isNotEmpty) bankHint.trim(),
      if (rawText != null && rawText.trim().isNotEmpty) rawText.trim(),
    ];

    if (contextParts.isNotEmpty) {
      final combinedContext = contextParts.join(' ').toLowerCase();
      for (final candidate in matches) {
        if (matchesBankName(candidate.bankName, combinedContext)) {
          return candidate;
        }
      }
    }

    return matches.first;
  }

  /// Extracts trailing 4 digits from [accountHint], or returns `null`
  /// if fewer than 4 digits are present.
  static String? extractTrailing4Digits(String? accountHint) {
    if (accountHint == null) return null;
    final digits = accountHint.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 4) return null;
    return digits.substring(digits.length - 4);
  }

  /// Checks whether [bankName] or its distinguishing tokens appear in [textLower].
  static bool matchesBankName(String bankName, String textLower) {
    final normalizedBank = bankName.trim().toLowerCase();
    if (normalizedBank.isEmpty || textLower.isEmpty) return false;

    if (textLower.contains(normalizedBank)) {
      return true;
    }

    final tokens = normalizedBank
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 2 && !_genericBankWords.contains(t))
        .toList();

    for (final token in tokens) {
      if (RegExp('\\b${RegExp.escape(token)}').hasMatch(textLower)) {
        return true;
      }
    }

    return false;
  }
}
