import 'package:rautrex_test/core/utils/atm_utils.dart';

/// Default category definitions and keyword-based auto-categoriser for Rautrex.
/// Pure Dart implementation with zero external dependencies.
class CategoryRule {
  CategoryRule._();

  static const String food = 'Food';
  static const String groceries = 'Groceries';
  static const String transport = 'Transport';
  static const String shopping = 'Shopping';
  static const String bills = 'Bills';
  static const String rent = 'Rent';
  static const String health = 'Health';
  static const String entertainment = 'Entertainment';
  static const String education = 'Education';
  static const String transfers = 'Transfers';
  static const String cash = 'Cash';
  static const String other = 'Other';

  static const List<String> defaultCategories = <String>[
    food,
    groceries,
    transport,
    shopping,
    bills,
    rent,
    health,
    entertainment,
    education,
    transfers,
    cash,
    other,
  ];

  static final Map<String, RegExp> _categoryKeywords = {
    food: RegExp(
      r'(?:swiggy|zomato|restaurant|cafe|burger|pizza|hunger\s+bull|kathi\s+rolls|'
      r'bhelpu|pav\s+bhaji|dining|bakery|chai|tea|dhaba|starbucks|mcdonald|domino|'
      r'subway|kfc|food|kitchen|sweets|bakes|eats|biryani)',
      caseSensitive: false,
    ),
    groceries: RegExp(
      r'(?:zepto|blinkit|instamart|bigbasket|safal|general\s+store|supermarket|'
      r'grocery|kirana|provision|vegetable|fruit|mart|dairy|milk|spencer|dmart)',
      caseSensitive: false,
    ),
    transport: RegExp(
      r'(?:uber|ola|rapido|metro|delhi\s+metro|dmrc|irctc|railways|fuel|petrol|'
      r'diesel|hpcl|bpcl|iocl|indian\s+oil|fastag|parking|toll|cng|flight|indigo|air\s+india)',
      caseSensitive: false,
    ),
    shopping: RegExp(
      r'(?:amazon|flipkart|myntra|meesho|tata\s+neu|zara|h&m|retail|nykaa|'
      r'ajio|lifestyle|trends|croma|reliance\s+digital|westside|cloth|fashion)',
      caseSensitive: false,
    ),
    bills: RegExp(
      r'(?:airtel|jio|vi\s+|vodafone|electricity|bescom|tata\s+power|water|gas|'
      r'recharge|broadband|dth|tatasky|billdesk|utility|postpaid|prepaid)',
      caseSensitive: false,
    ),
    rent: RegExp(
      r'(?:rent|nobroker|nestaway|pg|landlord|house\s+rent|maintenance|housing)',
      caseSensitive: false,
    ),
    health: RegExp(
      r'(?:apollo|pharmeasy|1mg|hospital|clinic|pharmacy|medplus|traya|doctor|'
      r'lab|pathology|diagnostic|dentist|healthcare|medical|chemist|opticals)',
      caseSensitive: false,
    ),
    entertainment: RegExp(
      r'(?:pvr|inox|bookmyshow|netflix|spotify|prime\s+video|hotstar|cinema|'
      r'multiplex|movie|youtube|theatre|gaming|steam|playstation)',
      caseSensitive: false,
    ),
    education: RegExp(
      r'(?:school|college|university|udemy|coursera|unacademy|tuition|fees|'
      r'coaching|institute|academy|classes)',
      caseSensitive: false,
    ),
    transfers: RegExp(
      r'(?:zerodha|groww|angelone|upstox|cred|card\s+payment|credit\s+card|'
      r'self\s+transfer|own\s+account|wallet|mutual\s+fund)',
      caseSensitive: false,
    ),
  };

  /// Determines the best category based on merchant name and optional raw SMS text.
  /// Falls back to 'Other' if no keyword matches.
  static String categorise(String merchant, [String? rawText]) {
    final cleanMerchant = merchant.trim();
    final textToMatch = '$cleanMerchant ${rawText ?? ""}';

    if (rawText != null && AtmUtils.isAtmWithdrawal(rawText)) {
      return cash;
    }

    if (cleanMerchant.toLowerCase().contains('atm withdrawal') ||
        cleanMerchant.toLowerCase() == 'cash') {
      return cash;
    }

    if (cleanMerchant.isEmpty && (rawText == null || rawText.isEmpty)) {
      return other;
    }

    for (final entry in _categoryKeywords.entries) {
      if (entry.value.hasMatch(textToMatch)) {
        return entry.key;
      }
    }

    return other;
  }
}
