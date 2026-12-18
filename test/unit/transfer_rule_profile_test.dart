import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/rules/transfer_rule.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';

void main() {
  group('TransferClassifier profile-aware unit tests', () {
    final now = DateTime(2026, 11, 10, 14, 0);
    const accounts = [
      UserAccount(
        id: 1,
        bankName: 'HDFC Bank',
        suffix: '8910',
        type: UserAccountType.savings,
      ),
      UserAccount(
        id: 2,
        bankName: 'SBI',
        suffix: '1234',
        type: UserAccountType.savings,
      ),
    ];

    test('own-name debit payee is classified as transfer (case-insensitive and whitespace-normalised)', () {
      final exactTx = Transaction(
        amount: 500000,
        direction: TransactionDirection.debit,
        merchant: 'MANVENDRA   SINGH',
        timestamp: now,
        rawText: 'Sent Rs 5000 To MANVENDRA SINGH',
        sourceType: TransactionSourceType.sms,
      );
      expect(
        TransferClassifier.classifySingle(
          exactTx,
          userDisplayName: 'manvendra singh',
          userAccounts: accounts,
        ),
        TransactionKind.transfer,
      );

      final vpaTx = Transaction(
        amount: 200000,
        direction: TransactionDirection.debit,
        merchant: 'manvendra.singh@okhdfcbank',
        timestamp: now,
        rawText: 'Paid via VPA manvendra.singh@okhdfcbank',
        sourceType: TransactionSourceType.sms,
      );
      expect(
        TransferClassifier.classifySingle(
          vpaTx,
          userDisplayName: 'Manvendra Singh',
        ),
        TransactionKind.transfer,
      );
    });

    test('payee containing own bank name and suffix classifies as transfer, while normal spend from own source account remains spend', () {
      final ownAccountPayeeTx = Transaction(
        amount: 1000000,
        direction: TransactionDirection.debit,
        merchant: 'SBI XX1234',
        accountHint: 'XX8910',
        timestamp: now,
        rawText: 'Sent Rs 10000 from HDFC Bank XX8910 to SBI XX1234',
        sourceType: TransactionSourceType.sms,
      );
      expect(
        TransferClassifier.classifySingle(
          ownAccountPayeeTx,
          userDisplayName: 'Manvendra',
          userAccounts: accounts,
        ),
        TransactionKind.transfer,
      );

      final normalSwiggyTx = Transaction(
        amount: 45000,
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        accountHint: 'XX8910',
        timestamp: now,
        rawText: 'HDFC Bank: Rs 450.00 debited from A/c XX8910 to SWIGGY.',
        sourceType: TransactionSourceType.sms,
      );
      expect(
        TransferClassifier.classifySingle(
          normalSwiggyTx,
          userDisplayName: 'Manvendra',
          userAccounts: accounts,
        ),
        TransactionKind.spend,
      );
    });

    test('Unknown payee is unaffected when profile is set', () {
      final unknownTx = Transaction(
        amount: 30000,
        direction: TransactionDirection.debit,
        merchant: 'Unknown payee',
        accountHint: 'XX8910',
        timestamp: now,
        rawText: 'Debited Rs 300 from A/c XX8910',
        sourceType: TransactionSourceType.sms,
      );
      expect(
        TransferClassifier.classifySingle(
          unknownTx,
          userDisplayName: 'Unknown',
          userAccounts: accounts,
        ),
        TransactionKind.spend,
      );
    });

    test('isManual == true is preserved and never overridden', () {
      final manualSpend = Transaction(
        amount: 500000,
        direction: TransactionDirection.debit,
        merchant: 'Manvendra Singh',
        timestamp: now,
        rawText: 'To Manvendra Singh',
        sourceType: TransactionSourceType.sms,
        kind: TransactionKind.spend,
        isManual: true,
      );

      final result = TransferClassifier.classifyAll(
        [manualSpend],
        userDisplayName: 'Manvendra Singh',
        userAccounts: accounts,
      );
      expect(result.single.kind, TransactionKind.spend);
    });

    test('empty profile behaves identically to default classifier', () {
      final tx = Transaction(
        amount: 25000,
        direction: TransactionDirection.debit,
        merchant: 'Manvendra Singh',
        timestamp: now,
        rawText: 'To Manvendra Singh',
        sourceType: TransactionSourceType.sms,
      );

      expect(TransferClassifier.classifySingle(tx), TransactionKind.spend);
      expect(
        TransferClassifier.classifySingle(
          tx,
          userDisplayName: '',
          userAccounts: const [],
        ),
        TransactionKind.spend,
      );
    });

    test('reparseStoredTransactions reclassifies existing rows using saved profile while keeping manual overrides', () async {
      final profileRepo = InMemoryProfileRepository(
        initialProfile: const UserProfile(displayName: 'Manvendra Singh'),
      );
      final txRepo = InMemoryTransactionRepository(profileRepository: profileRepo);

      // Simulate existing rows added before profile name was configured
      final rawRepo = InMemoryTransactionRepository();
      await rawRepo.insert(Transaction(
        amount: 500000,
        direction: TransactionDirection.debit,
        merchant: 'Manvendra Singh',
        timestamp: now,
        rawText: 'Sent Rs 5000 to MANVENDRA SINGH',
        sourceType: TransactionSourceType.sms,
        kind: TransactionKind.spend,
      ));
      await txRepo.insert(Transaction(
        amount: 500000,
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        timestamp: now.add(const Duration(minutes: 5)),
        rawText: 'Paid Rs 5000 to Swiggy',
        sourceType: TransactionSourceType.sms,
      ));

      final idManual = await txRepo.insert(Transaction(
        amount: 100000,
        direction: TransactionDirection.debit,
        merchant: 'Manvendra Singh',
        timestamp: now.add(const Duration(days: 2)),
        rawText: 'Sent Rs 1000 to Manvendra Singh',
        sourceType: TransactionSourceType.sms,
        kind: TransactionKind.spend,
        isManual: true,
      ));

      await txRepo.reparseStoredTransactions();
      final all = await txRepo.getAll();
      final manualRow = all.firstWhere((t) => t.id == idManual);
      final swiggyRow = all.firstWhere((t) => t.merchant == 'Swiggy');

      expect(manualRow.kind, TransactionKind.spend);
      expect(swiggyRow.kind, TransactionKind.spend);

      // Verify rawRepo reparse with explicit profile context
      await rawRepo.reparseStoredTransactions(userDisplayName: 'Manvendra Singh');
      final reparsed = (await rawRepo.getAll()).single;
      expect(reparsed.kind, TransactionKind.transfer);
    });
  });
}
