import 'package:rautrex_test/core/utils/currency_utils.dart';

/// Pure Dart validation and sanitization helpers for user profile and account inputs.
class ProfileValidators {
  ProfileValidators._();

  static const int maxNameLength = 40;

  /// Validates display name: trimmed, optional (may be empty), max 40 characters.
  /// Returns an error message or `null` if valid.
  static String? validateName(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.length > maxNameLength) {
      return 'Name must be $maxNameLength characters or fewer';
    }
    return null;
  }

  /// Trims display name and returns `null` if empty.
  static String? normalizeName(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    if (trimmed.length > maxNameLength) {
      throw ArgumentError('Name exceeds $maxNameLength characters');
    }
    return trimmed;
  }

  /// Validates account suffix: must be exactly 4 numeric digits.
  static String? validateSuffix(String? raw) {
    final trimmed = raw?.trim().toUpperCase() ?? '';
    if (!RegExp(r'^\d{4}$').hasMatch(trimmed)) {
      return 'Enter the last 4 digits only';
    }
    return null;
  }

  /// Normalizes and validates account suffix (last 4 digits, uppercase).
  /// Throws [ArgumentError] if invalid.
  static String normalizeSuffix(String raw) {
    final trimmed = raw.trim().toUpperCase();
    if (!RegExp(r'^\d{4}$').hasMatch(trimmed)) {
      throw ArgumentError('Account suffix must be exactly 4 digits');
    }
    return trimmed;
  }

  /// Validates bank name (must not be empty).
  static String? validateBankName(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Enter a bank or wallet name';
    }
    if (trimmed.length > 50) {
      return 'Bank name must be 50 characters or fewer';
    }
    return null;
  }

  /// Validates optional salary day input string (1-31). Empty is valid.
  static String? validateSalaryDayText(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final parsed = int.tryParse(trimmed);
    if (parsed == null) return 'Enter a day between 1 and 31';
    return validateSalaryDay(parsed);
  }

  /// Validates salary day integer (1-31, or null if unset).
  static String? validateSalaryDay(int? day) {
    if (day == null) return null;
    if (day < 1 || day > 31) {
      return 'Salary day must be between 1 and 31';
    }
    return null;
  }

  /// Validates month start day integer (1-28 only).
  static String? validateMonthStartDay(int? day) {
    if (day == null || day < 1 || day > 28) {
      return 'Month start day must be between 1 and 28';
    }
    return null;
  }

  /// Validates whole-rupee monthly income input string (empty is valid/unset).
  static String? validateIncomeText(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;

    final cleaned = _stripCurrencyFormatting(trimmed);
    if (cleaned.isEmpty || !RegExp(r'^\d+$').hasMatch(cleaned)) {
      return 'Enter a valid whole rupee amount';
    }
    final paise = CurrencyUtils.parseRupeesToPaise(cleaned);
    if (paise == null || paise <= 0) {
      return 'Income must be greater than zero';
    }
    return null;
  }

  /// Parses whole-rupee income string to integer paise via [CurrencyUtils]
  /// (pure integer arithmetic, never double). Returns `null` when empty,
  /// or throws [ArgumentError] if invalid.
  static int? parseIncomeToPaise(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;

    final cleaned = _stripCurrencyFormatting(trimmed);
    if (cleaned.isEmpty || !RegExp(r'^\d+$').hasMatch(cleaned)) {
      throw ArgumentError('Income must be a whole rupee amount');
    }

    final paise = CurrencyUtils.parseRupeesToPaise(cleaned);
    if (paise == null || paise <= 0) {
      throw ArgumentError('Income must be greater than zero');
    }
    return paise;
  }

  static String _stripCurrencyFormatting(String input) {
    var cleaned = input.replaceAll(',', '').replaceAll(RegExp(r'[₹\s]'), '');
    cleaned = cleaned.replaceFirst(
      RegExp(r'^(?:Rs\.?|INR)\s*', caseSensitive: false),
      '',
    );
    return cleaned.trim();
  }
}
