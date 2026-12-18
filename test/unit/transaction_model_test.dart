import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

void main() {
  group('Transaction model tests', () {
    final testTime = DateTime(2026, 10, 25, 12, 0, 0);

    test('stores amount in paise correctly and calculates rupee display', () {
      final tx = Transaction(
        amount: 14950, // ₹149.50
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        accountHint: '1234',
        timestamp: testTime,
        rawText: 'Debited Rs 149.50',
        sourceType: TransactionSourceType.sms,
      );

      expect(tx.amount, 14950);
      expect(tx.amountInRupees, 149.50);
      expect(tx.formattedAmount, '-₹149.50');
      expect(tx.isDebit, isTrue);
      expect(tx.isCredit, isFalse);
    });

    test('formats credit amount with plus sign', () {
      final tx = Transaction(
        amount: 500000, // ₹5,000.00
        direction: TransactionDirection.credit,
        merchant: 'Salary Corp',
        accountHint: '9876',
        timestamp: testTime,
        rawText: 'Credited INR 5000.00',
        sourceType: TransactionSourceType.sms,
      );

      expect(tx.amount, 500000);
      expect(tx.amountInRupees, 5000.00);
      expect(tx.formattedAmount, '+₹5,000.00');
      expect(tx.isCredit, isTrue);
    });

    test('toMap and fromMap serialize and deserialize accurately', () {
      final original = Transaction(
        id: 42,
        amount: 25000,
        direction: TransactionDirection.debit,
        merchant: 'Zomato',
        accountHint: '5566',
        timestamp: testTime,
        rawText: 'Paid Rs 250 to Zomato UPI Ref 412345678901',
        sourceType: TransactionSourceType.sms,
        category: 'Food',
        upiRef: '412345678901',
      );

      final map = original.toMap();
      final reconstructed = Transaction.fromMap(map);

      expect(reconstructed, equals(original));
      expect(reconstructed.id, 42);
      expect(reconstructed.amount, 25000);
      expect(reconstructed.direction, TransactionDirection.debit);
      expect(reconstructed.merchant, 'Zomato');
      expect(reconstructed.accountHint, '5566');
      expect(reconstructed.timestamp.millisecondsSinceEpoch, testTime.millisecondsSinceEpoch);
      expect(reconstructed.upiRef, '412345678901');
      expect(reconstructed.dedupeHash, 'upi:412345678901:debit');
      expect(reconstructed.category, 'Food');
      expect(reconstructed.kind, TransactionKind.spend);
      expect(reconstructed.isManual, isFalse);
    });

    test('dedupe key prefers upiRef with direction when available', () {
      final tx = Transaction(
        amount: 3000,
        direction: TransactionDirection.debit,
        merchant: 'Tea Stall',
        timestamp: testTime,
        rawText: 'Paid 30 to Tea Stall UPI Ref 998877665544',
        sourceType: TransactionSourceType.sms,
        upiRef: '998877665544',
      );

      expect(tx.dedupeHash, 'upi:998877665544:debit');
    });

    test('dedupe key falls back to SHA-256 hash when upiRef is missing', () {
      final tx = Transaction(
        amount: 3000,
        direction: TransactionDirection.debit,
        merchant: 'ATM Withdrawal',
        timestamp: testTime,
        rawText: 'Withdrawn 30 at ATM',
        sourceType: TransactionSourceType.sms,
      );

      expect(tx.dedupeHash.startsWith('fallback:'), isTrue);
    });
  });
}
