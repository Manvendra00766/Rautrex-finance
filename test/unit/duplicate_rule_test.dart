import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/rules/duplicate_rule.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

void main() {
  group('DuplicateMergeRule unit tests', () {
    test('HDFC dual alerts A+B (14,905) collapse to 1 row with payee "HD Fire Protect Limi"', () {
      final now = DateTime(2026, 10, 17, 1, 37, 22);

      final msgA = Transaction(
        id: 104,
        amount: 1490500, // ₹14,905.00
        direction: TransactionDirection.debit,
        merchant: 'Unknown payee',
        accountHint: 'XX8910',
        timestamp: now.add(const Duration(seconds: 2)),
        rawText:
            'UPDATE: INR 14,905.00 debited from HDFC Bank XX8910 on 17-OCT-26. Info: UPI-110935724378-ICI5dfbab9c647a1da6e0635428e60a7c42-XXXXXXXXXX9924',
        sourceType: TransactionSourceType.sms,
        upiRef: '110935724378',
      );

      final msgB = Transaction(
        id: 105,
        amount: 1490500, // ₹14,905.00
        direction: TransactionDirection.debit,
        merchant: 'HD Fire Protect Limi',
        accountHint: '**8910',
        timestamp: now,
        rawText:
            'HDFC Bank: Rs 14905.00 debited from A/c **8910 towards HD Fire Protect Limi on 17-10-26. Application No. ICI5dfbab9c647a1da6e0635428e60a7c42, UMN: 5dcfabe1fd7bb8a9e0634bcee10a5083@okhdfcbank.',
        sourceType: TransactionSourceType.sms,
        upiRef: null,
      );

      final result = DuplicateMergeRule.mergeDuplicates([msgB, msgA]);

      expect(result.mergedCount, equals(1));
      expect(result.mergedTransactions.length, equals(1));

      final merged = result.mergedTransactions.first;
      expect(merged.amount, equals(1490500));
      expect(merged.merchant, equals('HD Fire Protect Limi'));
      expect(merged.upiRef, equals('110935724378'));
      expect(result.droppedIds, contains(104));
    });

    test('JIO PLATFORMS dual alerts (13,428) collapse to 1 row with payee "Jio Platforms Limited"', () {
      final now = DateTime(2026, 10, 27, 7, 28, 16);

      final msgA = Transaction(
        id: 79,
        amount: 1342800, // ₹13,428.00
        direction: TransactionDirection.debit,
        merchant: 'Unknown payee',
        accountHint: 'XX8910',
        timestamp: now.add(const Duration(seconds: 52)),
        rawText:
            'UPDATE: INR 13,428.00 debited from HDFC Bank XX8910 on 27-OCT-26. Info: UPI-630087549749-630087549749-XXXXXXXXXX9924. Avl bal:INR 3,768.78',
        sourceType: TransactionSourceType.sms,
        upiRef: '630087549749',
      );

      final msgB = Transaction(
        id: 80,
        amount: 1342800, // ₹13,428.00
        direction: TransactionDirection.debit,
        merchant: 'Jio Platforms Limited',
        accountHint: '**8910',
        timestamp: now,
        rawText:
            'HDFC Bank: Rs 13428.00 debited from A/c **8910 towards JIO PLATFORMS LIMITED on 27-10-26. Application No. 630087549749, UMN: 5dc834743f21b4b7e0634dcee10af1a6@okhdfcbank.',
        sourceType: TransactionSourceType.sms,
        upiRef: null,
      );

      final result = DuplicateMergeRule.mergeDuplicates([msgB, msgA]);

      expect(result.mergedCount, equals(1));
      expect(result.mergedTransactions.length, equals(1));

      final merged = result.mergedTransactions.first;
      expect(merged.amount, equals(1342800));
      expect(merged.merchant, equals('Jio Platforms Limited'));
      expect(merged.upiRef, equals('630087549749'));
    });

    test('two genuinely separate same-amount payments 5 minutes apart must stay 2 rows', () {
      final now = DateTime(2026, 10, 20, 14, 0, 0);

      final tx1 = Transaction(
        id: 1,
        amount: 50000,
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        accountHint: 'XX8910',
        timestamp: now,
        rawText: 'Paid 500 at Swiggy',
        sourceType: TransactionSourceType.sms,
        upiRef: '111111111111',
      );

      final tx2 = Transaction(
        id: 2,
        amount: 50000,
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        accountHint: 'XX8910',
        timestamp: now.add(const Duration(minutes: 5)),
        rawText: 'Paid 500 at Swiggy again',
        sourceType: TransactionSourceType.sms,
        upiRef: '222222222222',
      );

      final result = DuplicateMergeRule.mergeDuplicates([tx1, tx2]);

      expect(result.mergedCount, equals(0));
      expect(result.mergedTransactions.length, equals(2));
      expect(result.droppedIds, isEmpty);
    });

    test('same amount to different payees within 60s with different refs must stay 2 rows', () {
      final now = DateTime(2026, 10, 20, 14, 0, 0);

      final tx1 = Transaction(
        id: 1,
        amount: 20000,
        direction: TransactionDirection.debit,
        merchant: 'Zomato',
        accountHint: 'XX8910',
        timestamp: now,
        rawText: 'Paid 200 at Zomato',
        sourceType: TransactionSourceType.sms,
        upiRef: '111111111111',
      );

      final tx2 = Transaction(
        id: 2,
        amount: 20000,
        direction: TransactionDirection.debit,
        merchant: 'Chai Point',
        accountHint: 'XX8910',
        timestamp: now.add(const Duration(seconds: 25)),
        rawText: 'Paid 200 at Chai Point',
        sourceType: TransactionSourceType.sms,
        upiRef: '222222222222',
      );

      final result = DuplicateMergeRule.mergeDuplicates([tx1, tx2]);

      expect(result.mergedCount, equals(0));
      expect(result.mergedTransactions.length, equals(2));
    });
  });
}
