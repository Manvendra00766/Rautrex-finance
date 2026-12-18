import 'package:rautrex_test/core/rules/account_matcher.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';

/// Pure Dart rule for classifying transactions as spend, income, or transfer.
/// Evaluates:
/// 1. Keyword heuristics (self-transfers, own-account transfers, credit card bill payments, broker fundings).
/// 2. Profile-aware heuristics (own-name debit payee, own-account payee suffix + bank name).
/// 3. Same-amount-opposite-direction-within-24h heuristic.
/// 4. Preserves user manual overrides (where isManual == true).
class TransferClassifier {
  TransferClassifier._();

  static final RegExp _transferKeywordRegex = RegExp(
    r'(?:self\s+transfer|transfer\s+to\s+self|to\s+self|own\s+a\/?c|own\s+account|fund\s+transfer\s+to\s+own|'
    r'credit\s+card(?:\s+bill|\s+payment)?|cc\s+payment|card\s+bill|card\s+payment|'
    r'\bcred\b|billdesk|zerodha|groww|angelone|upstox|paytm\s+wallet)',
    caseSensitive: false,
  );

  /// Checks if the merchant name or raw SMS text contains keywords indicating
  /// a self-transfer, credit card payment, or investment account funding.
  static bool hasTransferKeywords(String merchant, [String? rawText]) {
    if (_transferKeywordRegex.hasMatch(merchant)) {
      return true;
    }
    if (rawText != null && _transferKeywordRegex.hasMatch(rawText)) {
      return true;
    }
    return false;
  }

  /// Checks if [tx] represents a self-transfer based on optional user profile
  /// [userDisplayName] and [userAccounts].
  static bool matchesProfileTransfer(
    Transaction tx, {
    String? userDisplayName,
    List<UserAccount> userAccounts = const <UserAccount>[],
  }) {
    if (tx.isDebit &&
        userDisplayName != null &&
        userDisplayName.trim().isNotEmpty &&
        _matchesOwnDisplayName(tx.merchant, userDisplayName)) {
      return true;
    }

    if (userAccounts.isNotEmpty && _matchesOwnAccountPayee(tx, userAccounts)) {
      return true;
    }

    return false;
  }

  /// Classifies a single transaction based on keywords, optional profile context,
  /// or defaults to spend/income.
  /// Does not override if [Transaction.isManual] is true.
  static TransactionKind classifySingle(
    Transaction tx, {
    String? userDisplayName,
    List<UserAccount> userAccounts = const <UserAccount>[],
  }) {
    if (tx.isManual) return tx.kind;

    if (hasTransferKeywords(tx.merchant, tx.rawText) ||
        matchesProfileTransfer(
          tx,
          userDisplayName: userDisplayName,
          userAccounts: userAccounts,
        )) {
      return TransactionKind.transfer;
    }

    return tx.isCredit ? TransactionKind.income : TransactionKind.spend;
  }

  /// Evaluates a list of transactions using keyword matching, optional profile
  /// rules, and the same-amount-opposite-direction-within-24h heuristic.
  /// Transactions with identical UPI ref and opposite direction are also flagged as transfer.
  /// Returns a new list of transactions with updated [TransactionKind].
  static List<Transaction> classifyAll(
    List<Transaction> transactions, {
    String? userDisplayName,
    List<UserAccount> userAccounts = const <UserAccount>[],
  }) {
    if (transactions.isEmpty) return <Transaction>[];

    final result = List<Transaction>.from(transactions);
    final count = result.length;

    // First pass: keyword + optional profile classification
    for (int i = 0; i < count; i++) {
      final tx = result[i];
      if (tx.isManual) continue;

      result[i] = tx.copyWith(
        kind: classifySingle(
          tx,
          userDisplayName: userDisplayName,
          userAccounts: userAccounts,
        ),
      );
    }

    // Second pass: same-amount-opposite-direction-within-24h heuristic
    // Also checks if two transactions share the same UPI ref with opposite directions
    for (int i = 0; i < count; i++) {
      final txA = result[i];

      for (int j = i + 1; j < count; j++) {
        final txB = result[j];

        // Opposing directions required
        if (txA.direction == txB.direction) continue;

        final isSameUpi = txA.upiRef != null &&
            txB.upiRef != null &&
            txA.upiRef!.isNotEmpty &&
            txA.upiRef!.toUpperCase() == txB.upiRef!.toUpperCase();

        final isSameAmountWithin24h = txA.amount == txB.amount &&
            txA.timestamp.difference(txB.timestamp).abs() <=
                const Duration(hours: 24);

        if (isSameUpi || isSameAmountWithin24h) {
          if (!result[i].isManual) {
            result[i] = result[i].copyWith(kind: TransactionKind.transfer);
          }
          if (!result[j].isManual) {
            result[j] = result[j].copyWith(kind: TransactionKind.transfer);
          }
        }
      }
    }

    return result;
  }

  static bool _matchesOwnDisplayName(String merchant, String displayName) {
    final normUser = _normalizeWords(displayName);
    if (normUser.length < 2) return false;

    final rawMerchantLower = merchant.trim().toLowerCase();
    if (rawMerchantLower.isEmpty ||
        rawMerchantLower == 'unknown payee' ||
        rawMerchantLower == 'atm withdrawal') {
      return false;
    }

    // Check VPA handle local part if merchant is a UPI ID (e.g. manvendra.rautela@okhdfcbank)
    if (rawMerchantLower.contains('@')) {
      final localPart = rawMerchantLower.split('@').first;
      final normVpa = _normalizeWords(localPart.replaceAll(RegExp(r'[._-]+'), ' '));
      if (normVpa == normUser || _isCloseWordMatch(normVpa, normUser)) {
        return true;
      }
    }

    final normMerchant = _normalizeWords(merchant);
    if (normMerchant.isEmpty ||
        normMerchant == 'unknown payee' ||
        normMerchant == 'atm withdrawal') {
      return false;
    }

    if (normMerchant == normUser) return true;
    return _isCloseWordMatch(normMerchant, normUser);
  }

  static bool _isCloseWordMatch(String normMerchant, String normUser) {
    final userWords =
        normUser.split(' ').where((w) => w.isNotEmpty).toList();
    final merchantWords =
        normMerchant.split(' ').where((w) => w.isNotEmpty).toList();

    if (userWords.length >= 2 && merchantWords.length >= 2) {
      final userSet = userWords.toSet();
      final merchantSet = merchantWords.toSet();
      if (userWords.every(merchantSet.contains) ||
          merchantWords.every(userSet.contains)) {
        return true;
      }
      // Handle middle/last initial match like "Manvendra Singh" vs "Manvendra S"
      if (userWords.first == merchantWords.first &&
          userWords.first.length >= 3 &&
          (userWords.last.startsWith(merchantWords.last) ||
              merchantWords.last.startsWith(userWords.last))) {
        return true;
      }
    }

    return false;
  }

  static bool _matchesOwnAccountPayee(
    Transaction tx,
    List<UserAccount> userAccounts,
  ) {
    final merchantLower = tx.merchant.trim().toLowerCase();
    for (final account in userAccounts) {
      if (_textContainsBankAndSuffix(merchantLower, account)) {
        return true;
      }
    }

    // Also inspect explicit destination clauses in rawText in case parser
    // masked a "Bank XX1234" payee into "Unknown payee".
    if (tx.isDebit && tx.rawText.isNotEmpty) {
      final destMatches = RegExp(
        r'(?:trf\s+to|transfer\s+to|paid\s+to|towards|\bto)\s+([^\r\n.,;]+)',
        caseSensitive: false,
      ).allMatches(tx.rawText);
      for (final m in destMatches) {
        final destLower = m.group(1)!.toLowerCase();
        for (final account in userAccounts) {
          if (_textContainsBankAndSuffix(destLower, account)) {
            return true;
          }
        }
      }
    }

    return false;
  }

  static bool _textContainsBankAndSuffix(String textLower, UserAccount account) {
    if (textLower.isEmpty || account.suffix.length != 4) return false;
    final suffixLower = account.suffix.toLowerCase();
    final hasSuffix = RegExp(
      '(?:^|[^0-9])${RegExp.escape(suffixLower)}(?:[^0-9]|\$)',
    ).hasMatch(textLower);
    if (!hasSuffix) return false;
    return AccountMatcher.matchesBankName(account.bankName, textLower);
  }

  static String _normalizeWords(String input) {
    return input
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .join(' ');
  }
}
