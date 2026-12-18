import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/rules/transfer_rule.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

void main() {
  group('TransferClassifier unit tests', () {
    final now = DateTime(2026, 10, 25, 12, 0);

    test('defaults debit to spend and credit to income when no transfer indicators exist', () {
      final debit = Transaction(
        amount: 25000,
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        timestamp: now,
        rawText: 'Paid to Swiggy',
        sourceType: TransactionSourceType.sms,
      );
      final credit = Transaction(
        amount: 500000,
        direction: TransactionDirection.credit,
        merchant: 'Salary Corp',
        timestamp: now,
        rawText: 'Salary credited',
        sourceType: TransactionSourceType.sms,
      );

      expect(TransferClassifier.classifySingle(debit), TransactionKind.spend);
      expect(TransferClassifier.classifySingle(credit), TransactionKind.income);
    });

    test('classifies keyword-based self transfers, CC bills, and investment moves as transfer', () {
      final cases = [
        'Transfer to Self',
        'Self transfer via GPay',
        'Fund transfer to own A/c',
        'Own account move',
        'HDFC Credit Card Bill',
        'CC payment via Cred',
        'Card payment',
        'Billdesk Credit Card',
        'ZERODHA BROKING LIMITED',
        'Groww Invest Tech',
        'AngelOne Trading',
      ];

      for (final merchant in cases) {
        final tx = Transaction(
          amount: 50000,
          direction: TransactionDirection.debit,
          merchant: merchant,
          timestamp: now,
          rawText: 'Paid to $merchant',
          sourceType: TransactionSourceType.sms,
        );
        expect(
          TransferClassifier.classifySingle(tx),
          TransactionKind.transfer,
          reason: 'Expected $merchant to be classified as transfer',
        );
      }
    });

    test('same-amount opposite-direction within 24h heuristic flags both rows as transfer', () {
      final debitTx = Transaction(
        id: 1,
        amount: 1000000, // ₹10,000.00
        direction: TransactionDirection.debit,
        merchant: 'HDFC Bank Transfer',
        timestamp: now,
        rawText: 'Debited 10000',
        sourceType: TransactionSourceType.sms,
      );

      final creditTx = Transaction(
        id: 2,
        amount: 1000000, // ₹10,000.00
        direction: TransactionDirection.credit,
        merchant: 'PNB Bank Account',
        timestamp: now.add(const Duration(hours: 3)), // within 24h
        rawText: 'Credited 10000',
        sourceType: TransactionSourceType.sms,
      );

      final unassociatedSpend = Transaction(
        id: 3,
        amount: 45000,
        direction: TransactionDirection.debit,
        merchant: 'Zomato',
        timestamp: now.add(const Duration(hours: 1)),
        rawText: 'Debited 450',
        sourceType: TransactionSourceType.sms,
      );

      final classified = TransferClassifier.classifyAll([debitTx, creditTx, unassociatedSpend]);

      expect(classified[0].kind, TransactionKind.transfer);
      expect(classified[1].kind, TransactionKind.transfer);
      expect(classified[2].kind, TransactionKind.spend);
      // Ensures no rows are deleted
      expect(classified.length, 3);
    });

    test('does NOT flag as transfer if same-amount transactions are separated by more than 24h', () {
      final debitTx = Transaction(
        id: 1,
        amount: 1000000,
        direction: TransactionDirection.debit,
        merchant: 'Some Shop',
        timestamp: now,
        rawText: 'Debited 10000',
        sourceType: TransactionSourceType.sms,
      );

      final creditTx = Transaction(
        id: 2,
        amount: 1000000,
        direction: TransactionDirection.credit,
        merchant: 'Some Client',
        timestamp: now.add(const Duration(hours: 28)), // 28 hours later (> 24h)
        rawText: 'Credited 10000',
        sourceType: TransactionSourceType.sms,
      );

      final classified = TransferClassifier.classifyAll([debitTx, creditTx]);

      expect(classified[0].kind, TransactionKind.spend);
      expect(classified[1].kind, TransactionKind.income);
    });

    test('preserves user manual override (isManual == true)', () {
      final manualSpendTx = Transaction(
        id: 1,
        amount: 50000,
        direction: TransactionDirection.debit,
        merchant: 'Self transfer',
        timestamp: now,
        rawText: 'Self transfer',
        sourceType: TransactionSourceType.sms,
        kind: TransactionKind.spend, // user explicitly marked as spend
        isManual: true,
      );

      final classified = TransferClassifier.classifyAll([manualSpendTx]);
      expect(classified[0].kind, TransactionKind.spend);
    });
  });
}
