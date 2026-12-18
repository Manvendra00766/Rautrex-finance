import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

void main() {
  group('TransactionRepository deduplication and storage tests', () {
    late TransactionRepository repository;

    setUp(() {
      repository = InMemoryTransactionRepository();
    });

    test('inserts transaction and assigns auto-increment id', () async {
      final tx = Transaction(
        amount: 25000,
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        timestamp: DateTime(2026, 10, 25, 10, 0),
        rawText: 'Paid 250 to Swiggy UPI Ref 112233445566',
        sourceType: TransactionSourceType.sms,
        upiRef: '112233445566',
      );

      final id = await repository.insert(tx);
      expect(id, isNotNull);
      expect(id, 1);

      final count = await repository.count();
      expect(count, 1);

      final stored = await repository.getById(id!);
      expect(stored, isNotNull);
      expect(stored!.merchant, 'Swiggy');
      expect(stored.amount, 25000);
      expect(stored.dedupeHash, 'upi:112233445566:debit');
    });

    test('deduplicates based on UPI reference even if raw text and timestamps differ', () async {
      final now = DateTime(2026, 10, 25, 10, 0);

      // SMS arrival
      final txSms = Transaction(
        amount: 50000,
        direction: TransactionDirection.debit,
        merchant: 'Zomato',
        timestamp: now,
        rawText: 'HDFC: Sent Rs 500.00 to Zomato UPI Ref 998877665544',
        sourceType: TransactionSourceType.sms,
        upiRef: '998877665544',
      );

      final firstId = await repository.insert(txSms);
      expect(firstId, 1);

      // Same transaction arriving later from a notification with different text and timestamp
      final txNotification = Transaction(
        amount: 50000,
        direction: TransactionDirection.debit,
        merchant: 'Zomato Online',
        timestamp: now.add(const Duration(seconds: 4)),
        rawText: 'Google Pay: Paid ₹500 to Zomato UPI RRN 998877665544',
        sourceType: TransactionSourceType.notification,
        upiRef: '998877665544',
      );

      final secondId = await repository.insert(txNotification);
      // Must be rejected as duplicate!
      expect(secondId, isNull);

      final count = await repository.count();
      expect(count, 1);
    });

    test('enforces deduplication under concurrent insertions (no race condition)', () async {
      final tx = Transaction(
        amount: 35000,
        direction: TransactionDirection.debit,
        merchant: 'Uber Rides',
        timestamp: DateTime(2026, 10, 25, 12, 30),
        rawText: 'Uber payment debit alert UPI Ref 554433221100',
        sourceType: TransactionSourceType.sms,
        upiRef: '554433221100',
      );

      // Simulates concurrent insertion by inbox backfill and real-time SMS listener
      final results = await Future.wait([
        repository.insert(tx),
        repository.insert(tx),
      ]);

      // Exactly one must succeed with an ID, and one must be null (rejected)
      final successfulInserts = results.where((id) => id != null).toList();
      expect(successfulInserts.length, 1);
      expect(await repository.count(), 1);
    });

    test('deduplicates based on fallback hash when UPI reference is missing', () async {
      final now = DateTime(2026, 10, 25, 11, 0);

      final tx1 = Transaction(
        amount: 100000,
        direction: TransactionDirection.debit,
        merchant: 'ATM Cash',
        timestamp: now,
        rawText: 'Rs 1,000 withdrawn from ATM A/c XX1234',
        sourceType: TransactionSourceType.sms,
      );

      final txDuplicate = Transaction(
        amount: 100000,
        direction: TransactionDirection.debit,
        merchant: 'ATM Cash',
        timestamp: now,
        rawText: 'Rs 1,000 withdrawn from ATM A/c XX1234',
        sourceType: TransactionSourceType.sms,
      );

      final firstId = await repository.insert(tx1);
      expect(firstId, 1);

      final secondId = await repository.insert(txDuplicate);
      expect(secondId, isNull);

      expect(await repository.count(), 1);
    });

    test('filters transactions by date range accurately', () async {
      final d1 = DateTime(2026, 10, 20, 10, 0);
      final d2 = DateTime(2026, 10, 22, 10, 0);
      final d3 = DateTime(2026, 10, 24, 10, 0);

      await repository.insert(Transaction(
        amount: 1000,
        direction: TransactionDirection.debit,
        merchant: 'M1',
        timestamp: d1,
        rawText: 'tx1',
        sourceType: TransactionSourceType.sms,
        upiRef: 'REF1',
      ));
      await repository.insert(Transaction(
        amount: 2000,
        direction: TransactionDirection.debit,
        merchant: 'M2',
        timestamp: d2,
        rawText: 'tx2',
        sourceType: TransactionSourceType.sms,
        upiRef: 'REF2',
      ));
      await repository.insert(Transaction(
        amount: 3000,
        direction: TransactionDirection.debit,
        merchant: 'M3',
        timestamp: d3,
        rawText: 'tx3',
        sourceType: TransactionSourceType.sms,
        upiRef: 'REF3',
      ));

      final rangeResults = await repository.getByDateRange(
        DateTime(2026, 10, 21),
        DateTime(2026, 10, 23, 23, 59, 59),
      );

      expect(rangeResults.length, 1);
      expect(rangeResults.first.merchant, 'M2');
    });

    test('deletes by id and clears all correctly', () async {
      final now = DateTime(2026, 10, 25);
      final id1 = await repository.insert(Transaction(
        amount: 1000,
        direction: TransactionDirection.debit,
        merchant: 'A',
        timestamp: now,
        rawText: 'a',
        sourceType: TransactionSourceType.sms,
        upiRef: 'R1',
      ));
      final id2 = await repository.insert(Transaction(
        amount: 2000,
        direction: TransactionDirection.debit,
        merchant: 'B',
        timestamp: now,
        rawText: 'b',
        sourceType: TransactionSourceType.sms,
        upiRef: 'R2',
      ));

      expect(await repository.count(), 2);

      final deleted = await repository.delete(id1!);
      expect(deleted, isTrue);
      expect(await repository.count(), 1);
      expect(await repository.getById(id1), isNull);
      expect(await repository.getById(id2!), isNotNull);

      final clearedCount = await repository.deleteAllTransactions();
      expect(clearedCount, 1);
      expect(await repository.count(), 0);
    });

    test('deleteSeedTransactions removes only seed-marked rows, leaving real transactions intact', () async {
      final now = DateTime(2026, 10, 25);

      // Seed transactions
      await repository.insert(Transaction(
        amount: 45000,
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        timestamp: now,
        rawText: 'Seed Swiggy',
        sourceType: TransactionSourceType.sms,
        category: 'seed',
        upiRef: '429811223344',
      ));
      await repository.insert(Transaction(
        amount: 2500000,
        direction: TransactionDirection.credit,
        merchant: 'Salary',
        timestamp: now,
        rawText: 'Seed Salary',
        sourceType: TransactionSourceType.sms,
        category: 'seed',
        upiRef: '429855667788',
      ));

      // Real SMS transaction
      final realTxId = await repository.insert(Transaction(
        amount: 3200,
        direction: TransactionDirection.debit,
        merchant: 'RAVI SHARMA',
        timestamp: now,
        rawText: 'Real SMS transaction from HDFC',
        sourceType: TransactionSourceType.sms,
        category: null,
        upiRef: '123456789012',
      ));

      expect(await repository.count(), 3);

      final removedCount = await repository.deleteSeedTransactions();
      expect(removedCount, 2);

      // Verify only real transaction remains
      expect(await repository.count(), 1);
      final remaining = await repository.getById(realTxId!);
      expect(remaining, isNotNull);
      expect(remaining!.merchant, 'RAVI SHARMA');
      expect(remaining.category, isNull);
    });

    test('reparseStoredTransactions normalises merchant, preserves upiRef, and backfill run twice adds 0 rows', () async {
      final now = DateTime(2026, 10, 25);
      const hdfcSms = '''
Sent Rs.32.00
From HDFC Bank A/C *1234
To RAVI SHARMA
On 25/10/26
Ref 123456789012
Not You?
Call 18002586161/SMS BLOCK UPI to 7308080808''';

      // Insert row with un-normalised merchant and masked rawText persisted at ingest
      final rowTx = Transaction(
        amount: 3200,
        direction: TransactionDirection.debit,
        merchant: 'RAVI SHARMA',
        accountHint: '1234',
        timestamp: now,
        rawText: hdfcSms,
        sourceType: TransactionSourceType.sms,
        upiRef: '123456789012',
      );

      final oldId = await repository.insert(rowTx);
      expect(oldId, isNotNull);

      final storedBefore = await repository.getById(oldId!);
      expect(storedBefore!.rawText.contains('123456789012'), isFalse);
      expect(storedBefore.rawText.contains('18002586161'), isFalse);
      expect(storedBefore.dedupeHash, 'upi:123456789012:debit');

      // Run in-place re-parse (normalises merchant cleanly without raw UPI ref)
      final updatedCount = await repository.reparseStoredTransactions();
      expect(updatedCount, 1);

      final storedAfter = await repository.getById(oldId);
      expect(storedAfter!.upiRef, '123456789012');
      expect(storedAfter.merchant, 'Ravi Sharma');
      expect(storedAfter.dedupeHash, 'upi:123456789012:debit');

      // Simulate backfill runs -> rejected as duplicate
      final parsedBackfillTx1 = Transaction(
        amount: 3200,
        direction: TransactionDirection.debit,
        merchant: 'RAVI SHARMA',
        accountHint: '1234',
        timestamp: now,
        rawText: hdfcSms,
        sourceType: TransactionSourceType.sms,
        upiRef: '123456789012',
      );
      expect(await repository.insert(parsedBackfillTx1), isNull);
      expect(await repository.insert(parsedBackfillTx1), isNull);
      expect(await repository.count(), 1);
    });

    test('a debit and a credit with the same ref both persist, and two debits with the same ref collapse to one', () async {
      final now = DateTime(2026, 10, 25, 14, 0);
      const sharedRef = '628233183928';

      // 1. Insert original debit (e.g. ₹20,000 sent)
      final debitTx1 = Transaction(
        amount: 2000000,
        direction: TransactionDirection.debit,
        merchant: 'MANVENDRA SINGH RAUTELA',
        timestamp: now,
        rawText: 'Sent Rs.20000.00 Ref 628233183928',
        sourceType: TransactionSourceType.sms,
        upiRef: sharedRef,
      );
      final debitId1 = await repository.insert(debitTx1);
      expect(debitId1, isNotNull);
      expect(await repository.count(), 1);

      // 2. Insert refund/reversal credit sharing the EXACT same UPI ref
      final creditTx = Transaction(
        amount: 2000000,
        direction: TransactionDirection.credit,
        merchant: 'Refund / Account Credit',
        timestamp: now.add(const Duration(minutes: 5)),
        rawText: 'Credited INR 20000.00 UPI:628233183928',
        sourceType: TransactionSourceType.sms,
        upiRef: sharedRef,
      );
      final creditId = await repository.insert(creditTx);
      // MUST NOT be dropped as duplicate! Both must persist!
      expect(creditId, isNotNull);
      expect(await repository.count(), 2);

      final storedDebit = await repository.getById(debitId1!);
      final storedCredit = await repository.getById(creditId!);
      expect(storedDebit!.dedupeHash, 'upi:628233183928:debit');
      expect(storedCredit!.dedupeHash, 'upi:628233183928:credit');

      // 3. Insert a second debit with the same UPI ref (duplicate notification / SMS)
      final debitTx2 = Transaction(
        amount: 2000000,
        direction: TransactionDirection.debit,
        merchant: 'MANVENDRA SINGH',
        timestamp: now.add(const Duration(seconds: 10)),
        rawText: 'Notification: Paid ₹20,000 via UPI 628233183928',
        sourceType: TransactionSourceType.notification,
        upiRef: sharedRef,
      );
      final debitId2 = await repository.insert(debitTx2);
      // Two debits with same ref MUST collapse to one (second is rejected)
      expect(debitId2, isNull);
      expect(await repository.count(), 2);
    });

    test('reparseStoredTransactions merges duplicate HDFC alerts and normalises ATM to Cash', () async {
      final now = DateTime(2026, 10, 17, 1, 37, 22);

      // Row 1: Format B (towards HD Fire Protect Limi)
      await repository.insert(Transaction(
        amount: 1490500,
        direction: TransactionDirection.debit,
        merchant: 'UPI Payment',
        accountHint: '**8910',
        timestamp: now,
        rawText: 'HDFC Bank: Rs 14905.00 debited from A/c **8910 towards HD Fire Protect Limi on 17-10-26. Application No. ICI5dfbab9c647a1da6e0635428e60a7c42, UMN: 5dcfabe1fd7bb8a9e0634bcee10a5083@okhdfcbank.',
        sourceType: TransactionSourceType.sms,
        upiRef: null,
      ));

      // Row 2: Format A (with UPI ref stored at parse time)
      await repository.insert(Transaction(
        amount: 1490500,
        direction: TransactionDirection.debit,
        merchant: 'UPI-110935724378-ICI5dfbab9c647a1da6e0635428e60a7c42-XXXXXXXXXX9924',
        accountHint: 'XX8910',
        timestamp: now.add(const Duration(seconds: 2)),
        rawText: 'UPDATE: INR 14,905.00 debited from HDFC Bank XX8910 on 17-OCT-26. Info: UPI-110935724378-ICI5dfbab9c647a1da6e0635428e60a7c42-XXXXXXXXXX9924. Avl bal:INR 39,419.76',
        sourceType: TransactionSourceType.sms,
        upiRef: '110935724378',
      ));

      // Row 3: ATM withdrawal
      await repository.insert(Transaction(
        amount: 1000000,
        direction: TransactionDirection.debit,
        merchant: 'SBI MOULSARI ARCADE DL',
        accountHint: '6014',
        timestamp: now.add(const Duration(days: 1)),
        rawText: 'Withdrawn Rs.10000 From HDFC Bank Card x6014 At SBI MOULSARI ARCADE DL On 2026-11-03:19:24:15 Bal Rs.5889.1',
        sourceType: TransactionSourceType.sms,
      ));

      expect(await repository.count(), 3);

      await repository.reparseStoredTransactions();

      // Row 1 and Row 2 should be merged into 1 row! Total rows = 2
      expect(await repository.count(), 2);

      final allRemaining = await repository.getAll();
      final hdfcMerged = allRemaining.firstWhere((r) => r.amount == 1490500);
      expect(hdfcMerged.merchant, 'HD Fire Protect Limi');
      expect(hdfcMerged.upiRef, '110935724378');

      final atmTx = allRemaining.firstWhere((r) => r.amount == 1000000);
      expect(atmTx.merchant, 'ATM withdrawal');
      expect(atmTx.category, 'Cash');
    });
  });
}
