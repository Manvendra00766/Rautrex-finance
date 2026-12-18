import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/rules/duplicate_rule.dart';
import 'package:rautrex_test/core/rules/transfer_rule.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';

void main() {
  group('Cross-source deduplication & profile transfer tests', () {
    final baseTime = DateTime(2026, 12, 1, 18, 0, 0);

    test('SMS + notification with same UPI ref collapse to 1 row keeping richer payee, SMS accountHint and ref', () async {
      final repo = InMemoryTransactionRepository();

      // 1. Notification arrives FIRST (has payee "HD Fire Protect", no accountHint)
      final notifTx = Transaction(
        amount: 1490500,
        direction: TransactionDirection.debit,
        merchant: 'HD Fire Protect Limi',
        accountHint: null,
        timestamp: baseTime,
        rawText: 'Paid ₹14,905.00 to HD Fire Protect Limi UPI Ref 110935724378',
        sourceType: TransactionSourceType.notification,
        upiRef: '110935724378',
      );
      final id1 = await repo.insert(notifTx);
      expect(id1, 1);

      // 2. Bank SMS arrives 3 seconds later (Unknown payee, but has XX8910 and ref)
      final smsTx = Transaction(
        amount: 1490500,
        direction: TransactionDirection.debit,
        merchant: 'Unknown payee',
        accountHint: 'XX8910',
        timestamp: baseTime.add(const Duration(seconds: 3)),
        rawText:
            'UPDATE: INR 14,905.00 debited from HDFC Bank XX8910. Info: UPI-110935724378-ICI5df...',
        sourceType: TransactionSourceType.sms,
        upiRef: '110935724378',
      );
      final id2 = await repo.insert(smsTx);
      expect(id2, isNull);

      expect(await repo.count(), 1);
      final stored = (await repo.getAll()).single;
      expect(stored.merchant, 'HD Fire Protect Limi');
      expect(stored.accountHint, 'XX8910');
      expect(stored.upiRef, '110935724378');
      expect(stored.sourceType, TransactionSourceType.sms);
    });

    test('SMS + notification without UPI ref within 120s collapse to 1 row', () async {
      final repo = InMemoryTransactionRepository();

      final smsTx = Transaction(
        amount: 45000,
        direction: TransactionDirection.debit,
        merchant: 'Unknown payee',
        accountHint: 'XX8910',
        timestamp: baseTime,
        rawText: 'HDFC Bank: INR 450.00 debited from A/c XX8910.',
        sourceType: TransactionSourceType.sms,
        upiRef: null,
      );
      final notifTx = Transaction(
        amount: 45000,
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        accountHint: null,
        timestamp: baseTime.add(const Duration(seconds: 95)), // within 120s!
        rawText: 'Paid ₹450 to Swiggy',
        sourceType: TransactionSourceType.notification,
        upiRef: null,
      );

      await repo.insert(smsTx);
      await repo.insert(notifTx);

      expect(await repo.count(), 1);
      final merged = (await repo.getAll()).single;
      expect(merged.merchant, 'Swiggy');
      expect(merged.accountHint, 'XX8910');
    });

    test('DuplicateMergeRule merges cross-source rows within 120s and keeps SMS accountHint/ref', () {
      final smsTx = Transaction(
        id: 10,
        amount: 65000,
        direction: TransactionDirection.debit,
        merchant: 'Unknown payee',
        accountHint: 'XX8910',
        timestamp: baseTime.add(const Duration(seconds: 100)),
        rawText: 'HDFC Bank: Rs 650.00 debited from A/c XX8910 Ref 998877665544',
        sourceType: TransactionSourceType.sms,
        upiRef: '998877665544',
      );
      final notifTx = Transaction(
        id: 11,
        amount: 65000,
        direction: TransactionDirection.debit,
        merchant: 'Uber Rides',
        accountHint: null,
        timestamp: baseTime,
        rawText: 'Paid ₹650 to Uber Rides',
        sourceType: TransactionSourceType.notification,
        upiRef: null,
      );

      final result = DuplicateMergeRule.mergeDuplicates([notifTx, smsTx]);
      expect(result.mergedTransactions.length, 1);
      expect(result.mergedCount, 1);

      final merged = result.mergedTransactions.single;
      expect(merged.merchant, 'Uber Rides');
      expect(merged.accountHint, 'XX8910');
      expect(merged.upiRef, '998877665544');
      expect(merged.sourceType, TransactionSourceType.sms);
    });

    test('same amount different payee 5 minutes apart remain 2 rows', () async {
      final repo = InMemoryTransactionRepository();

      final smsTx = Transaction(
        amount: 20000,
        direction: TransactionDirection.debit,
        merchant: 'Zomato',
        accountHint: 'XX8910',
        timestamp: baseTime,
        rawText: 'HDFC Bank: Rs 200 debited to Zomato',
        sourceType: TransactionSourceType.sms,
      );
      final notifTx = Transaction(
        amount: 20000,
        direction: TransactionDirection.debit,
        merchant: 'Chai Point',
        accountHint: null,
        timestamp: baseTime.add(const Duration(minutes: 5)), // 300s > 120s
        rawText: 'Paid ₹200 to Chai Point',
        sourceType: TransactionSourceType.notification,
      );

      await repo.insert(smsTx);
      await repo.insert(notifTx);

      expect(await repo.count(), 2);
    });

    test('debit and credit sharing the same UPI ref both persist', () async {
      final repo = InMemoryTransactionRepository();

      final debitNotif = Transaction(
        amount: 100000,
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        timestamp: baseTime,
        rawText: 'Paid ₹1,000 to Swiggy Ref 556677889900',
        sourceType: TransactionSourceType.notification,
        upiRef: '556677889900',
      );
      final creditSms = Transaction(
        amount: 100000,
        direction: TransactionDirection.credit,
        merchant: 'Swiggy Refund',
        accountHint: 'XX8910',
        timestamp: baseTime.add(const Duration(minutes: 2)),
        rawText: 'Credited Rs 1000.00 UPI Ref 556677889900',
        sourceType: TransactionSourceType.sms,
        upiRef: '556677889900',
      );

      expect(await repo.insert(debitNotif), isNotNull);
      expect(await repo.insert(creditSms), isNotNull);
      expect(await repo.count(), 2);
    });

    test('notification rows run profile-aware TransferClassifier and preserve isManual', () async {
      final profileRepo = InMemoryProfileRepository(
        initialProfile: const UserProfile(displayName: 'Manvendra Singh'),
      );
      final txRepo = InMemoryTransactionRepository(profileRepository: profileRepo);

      final ownNameNotif = Transaction(
        amount: 500000,
        direction: TransactionDirection.debit,
        merchant: 'Manvendra Singh',
        timestamp: baseTime,
        rawText: 'Paid ₹5,000 to Manvendra Singh',
        sourceType: TransactionSourceType.notification,
      );
      final id1 = await txRepo.insert(ownNameNotif);
      final stored1 = await txRepo.getById(id1!);
      expect(stored1!.kind, TransactionKind.transfer);

      // Manual spend override must never be overridden
      final manualNotif = Transaction(
        amount: 50000,
        direction: TransactionDirection.debit,
        merchant: 'Manvendra Singh',
        timestamp: baseTime.add(const Duration(days: 2)),
        rawText: 'Paid ₹500 to Manvendra Singh',
        sourceType: TransactionSourceType.notification,
        kind: TransactionKind.spend,
        isManual: true,
      );
      final id2 = await txRepo.insert(manualNotif);
      await txRepo.reparseStoredTransactions();
      final stored2 = await txRepo.getById(id2!);
      expect(stored2!.kind, TransactionKind.spend);

      // Verify direct TransferClassifier call on notification tx
      expect(
        TransferClassifier.classifySingle(
          ownNameNotif,
          userDisplayName: 'Manvendra Singh',
        ),
        TransactionKind.transfer,
      );
    });

    test('Cross-source merge preserves captureSource priority: receiver > backfill > null', () async {
      Transaction makeTx({
        required TransactionSourceType sourceType,
        TransactionCaptureSource? captureSource,
        int offsetSec = 0,
        String? upiRef,
      }) {
        return Transaction(
          amount: 55000,
          direction: TransactionDirection.debit,
          merchant: sourceType == TransactionSourceType.notification
              ? 'Cafe Latte'
              : 'Unknown payee',
          accountHint: sourceType == TransactionSourceType.sms ? 'XX8910' : null,
          timestamp: baseTime.add(Duration(seconds: offsetSec)),
          rawText: sourceType == TransactionSourceType.sms
              ? 'HDFC Bank: Rs 550.00 debited from A/c XX8910'
              : 'Paid ₹550 to Cafe Latte',
          sourceType: sourceType,
          captureSource: captureSource,
          upiRef: upiRef,
        );
      }

      // 1. receiver SMS + notification (without captureSource) -> receiver
      final merged1 = DuplicateMergeRule.mergePair(
        makeTx(
          sourceType: TransactionSourceType.sms,
          captureSource: TransactionCaptureSource.receiver,
        ),
        makeTx(
          sourceType: TransactionSourceType.notification,
          offsetSec: 10,
        ),
      );
      expect(merged1.captureSource, TransactionCaptureSource.receiver);
      expect(merged1.toMap()['source'], 'receiver');
      expect(merged1.toMap()['source_type'], 'sms');

      // Also verify InMemoryTransactionRepository keeps receiver across insert merge
      final repo = InMemoryTransactionRepository();
      await repo.insert(
        makeTx(
          sourceType: TransactionSourceType.sms,
          captureSource: TransactionCaptureSource.backfill,
          upiRef: '777766665555',
        ),
      );
      await repo.insert(
        makeTx(
          sourceType: TransactionSourceType.notification,
          captureSource: TransactionCaptureSource.receiver,
          offsetSec: 15,
          upiRef: '777766665555',
        ),
      );
      final stored = (await repo.getAll()).single;
      expect(stored.captureSource, TransactionCaptureSource.receiver);
      expect(stored.toMap()['source'], 'receiver');
      expect(stored.toMap()['source_type'], 'sms');

      // 2. backfill + backfill -> backfill
      final mergedBackfill = DuplicateMergeRule.mergePair(
        makeTx(
          sourceType: TransactionSourceType.sms,
          captureSource: TransactionCaptureSource.backfill,
        ),
        makeTx(
          sourceType: TransactionSourceType.notification,
          captureSource: TransactionCaptureSource.backfill,
          offsetSec: 10,
        ),
      );
      expect(mergedBackfill.captureSource, TransactionCaptureSource.backfill);
      expect(mergedBackfill.toMap()['source'], 'backfill');

      // 3. no captureSource -> null, source falls back to sms / notification
      final mergedLegacy = DuplicateMergeRule.mergePair(
        makeTx(sourceType: TransactionSourceType.sms),
        makeTx(sourceType: TransactionSourceType.notification, offsetSec: 10),
      );
      expect(mergedLegacy.captureSource, isNull);
      expect(mergedLegacy.toMap()['source'], 'sms');

      final mergedLegacyNotif = DuplicateMergeRule.mergePair(
        makeTx(sourceType: TransactionSourceType.notification),
        makeTx(sourceType: TransactionSourceType.notification, offsetSec: 5),
      );
      expect(mergedLegacyNotif.captureSource, isNull);
      expect(mergedLegacyNotif.toMap()['source'], 'notification');
    });
  });
}
