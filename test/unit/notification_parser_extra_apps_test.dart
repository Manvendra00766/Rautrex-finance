import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/diagnostics/notification_diagnostics.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

void main() {
  group('NotificationParser super.money and BHIM unit tests', () {
    final fixedTime = DateTime(2026, 12, 5, 19, 0, 0);

    test('allowlist contains all 5 apps and rejects other packages', () {
      expect(
        NotificationParser.allowedPackages,
        containsAll(<String>[
          NotificationParser.gpayPackage,
          NotificationParser.phonePePackage,
          NotificationParser.paytmPackage,
          NotificationParser.superMoneyPackage,
          NotificationParser.bhimPackage,
        ]),
      );
      expect(NotificationParser.allowedPackages.length, 5);

      final rejected = NotificationParser.parse(
        package: 'com.other.upiapp',
        title: 'Paid ₹500 to Swiggy',
        text: 'Paid ₹500 to Swiggy',
        timestamp: fixedTime,
      );
      expect(rejected, isNull);
    });

    group('super.money (money.super.payments)', () {
      test('parses all assumed sent formats', () {
        final tx1 = NotificationParser.parse(
          package: NotificationParser.superMoneyPackage,
          title: 'super.money',
          text: 'Paid ₹450.50 to SWIGGY',
          timestamp: fixedTime,
        );
        expect(tx1, isNotNull);
        expect(tx1!.amount, 45050);
        expect(tx1.direction, TransactionDirection.debit);
        expect(tx1.merchant, 'Swiggy');
        expect(tx1.sourceType, TransactionSourceType.notification);
        expect(tx1.source, 'notification');

        final tx2 = NotificationParser.parse(
          package: NotificationParser.superMoneyPackage,
          title: 'super.money',
          text: '₹1,299.00 paid to Zepto Marketpla',
          timestamp: fixedTime,
        );
        expect(tx2, isNotNull);
        expect(tx2!.amount, 129900);
        expect(tx2.direction, TransactionDirection.debit);
        expect(tx2.merchant, 'Zepto Marketpla');

        final tx3 = NotificationParser.parse(
          package: NotificationParser.superMoneyPackage,
          title: 'super.money',
          text: 'Payment of ₹2,499 to Flipkart successful',
          timestamp: fixedTime,
        );
        expect(tx3, isNotNull);
        expect(tx3!.amount, 249900);
        expect(tx3.direction, TransactionDirection.debit);
        expect(tx3.merchant, 'Flipkart');
      });

      test('parses received format', () {
        final tx = NotificationParser.parse(
          package: NotificationParser.superMoneyPackage,
          title: 'super.money',
          text: 'Received ₹3,500.25 from Ravi Sharma',
          timestamp: fixedTime,
        );
        expect(tx, isNotNull);
        expect(tx!.amount, 350025);
        expect(tx.direction, TransactionDirection.credit);
        expect(tx.merchant, 'Ravi Sharma');
      });

      test('strictly ignores cashback, rewards, failed, pending, and requests', () {
        const ignored = [
          'Received ₹12 cashback from super.money',
          'Cashback credited ₹25 to your bank account',
          'You earned ₹15.50 on your UPI payment!',
          'You won ₹50 reward on scratch card',
          'Payment of ₹500 to Swiggy failed',
          'Payment of ₹500 to Swiggy is pending',
          'Rahul requested ₹500',
          'Claim your flat ₹100 cashback offer now',
        ];
        for (final msg in ignored) {
          expect(
            NotificationParser.parse(
              package: NotificationParser.superMoneyPackage,
              title: 'super.money',
              text: msg,
              timestamp: fixedTime,
            ),
            isNull,
            reason: 'Must never record ignored/cashback message: $msg',
          );
        }
      });

      test('returns null on garbage or unrecognised input', () {
        expect(
          NotificationParser.parse(
            package: NotificationParser.superMoneyPackage,
            title: 'super.money',
            text: 'Check out superCard FD rates today',
            timestamp: fixedTime,
          ),
          isNull,
        );
        expect(
          NotificationParser.parse(
            package: NotificationParser.superMoneyPackage,
            title: '',
            text: '??? ###',
            timestamp: fixedTime,
          ),
          isNull,
        );
      });
    });

    group('BHIM (in.org.npci.upiapp)', () {
      test('parses assumed sent formats', () {
        final tx1 = NotificationParser.parse(
          package: NotificationParser.bhimPackage,
          title: 'BHIM',
          text: '₹320.00 paid to CHAI POINT',
          timestamp: fixedTime,
        );
        expect(tx1, isNotNull);
        expect(tx1!.amount, 32000);
        expect(tx1.direction, TransactionDirection.debit);
        expect(tx1.merchant, 'Chai Point');
        expect(tx1.sourceType, TransactionSourceType.notification);

        final tx2 = NotificationParser.parse(
          package: NotificationParser.bhimPackage,
          title: 'BHIM',
          text: 'Paid ₹1,500 to Mother Dairy',
          timestamp: fixedTime,
        );
        expect(tx2, isNotNull);
        expect(tx2!.amount, 150000);
        expect(tx2.direction, TransactionDirection.debit);
        expect(tx2.merchant, 'Mother Dairy');
      });

      test('parses received format', () {
        final tx = NotificationParser.parse(
          package: NotificationParser.bhimPackage,
          title: 'BHIM',
          text: '₹2,000.50 received from Priya Verma',
          timestamp: fixedTime,
        );
        expect(tx, isNotNull);
        expect(tx!.amount, 200050);
        expect(tx.direction, TransactionDirection.credit);
        expect(tx.merchant, 'Priya Verma');
      });

      test('ignores failed, cashback, reward, request, and garbage input', () {
        const ignored = [
          '₹450 payment to Zomato failed',
          'Payment of ₹450 is pending approval',
          'Earn ₹25 cashback on BHIM UPI',
          'Reward unlocked on your transaction',
          'Amit requested ₹700 via BHIM',
          'Random unrecognised text 999',
          '',
        ];
        for (final msg in ignored) {
          expect(
            NotificationParser.parse(
              package: NotificationParser.bhimPackage,
              title: 'BHIM',
              text: msg,
              timestamp: fixedTime,
            ),
            isNull,
            reason: 'Should ignore: $msg',
          );
        }
      });
    });

    test('NotificationDiagnostics records super.money and BHIM with package name, masked text, and parsed status', () {
      final diag = NotificationDiagnostics();

      const superMoneyText = 'Paid ₹450.00 to Swiggy Ref 123456789012';
      final parsedSuper = NotificationParser.parse(
        package: NotificationParser.superMoneyPackage,
        title: 'super.money',
        text: superMoneyText,
        timestamp: fixedTime,
      );
      diag.record(
        packageName: NotificationParser.superMoneyPackage,
        title: 'super.money',
        text: superMoneyText,
        timestamp: fixedTime,
        parsed: parsedSuper != null,
        parsedSummary: 'DEBIT ${parsedSuper!.formattedAmount} • ${parsedSuper.merchant}',
      );

      diag.record(
        packageName: NotificationParser.bhimPackage,
        title: 'BHIM A/c 8910',
        text: 'Unparsed BHIM message 9876543210',
        timestamp: fixedTime,
        parsed: false,
      );

      // Non-allowlisted package must be rejected from diagnostics too
      diag.record(
        packageName: 'com.whatsapp',
        title: 'Chat',
        text: 'Secret',
        timestamp: fixedTime,
        parsed: false,
      );

      expect(diag.records.length, 2);

      final bhimRec = diag.records[0];
      expect(bhimRec.packageName, NotificationParser.bhimPackage);
      expect(bhimRec.appLabel, 'BHIM');
      expect(bhimRec.parsed, isFalse);
      expect(bhimRec.copyPayload.contains(NotificationParser.bhimPackage), isTrue);
      expect(bhimRec.maskedText.contains('9876543210'), isFalse);

      final superRec = diag.records[1];
      expect(superRec.packageName, NotificationParser.superMoneyPackage);
      expect(superRec.appLabel, 'super.money');
      expect(superRec.parsed, isTrue);
      expect(superRec.copyPayload.contains(NotificationParser.superMoneyPackage), isTrue);
      expect(superRec.maskedText.contains('₹450.00'), isTrue);
      expect(superRec.maskedText.contains('123456789012'), isFalse);
    });

    test('cross-source dedupe merges super.money / BHIM notification without ref with PNB/HDFC SMS within 120s', () async {
      final repo = InMemoryTransactionRepository();

      final smsTx = Transaction(
        amount: 45050,
        direction: TransactionDirection.debit,
        merchant: 'Unknown payee',
        accountHint: 'XX8910',
        timestamp: fixedTime,
        rawText: 'HDFC Bank: Rs 450.50 debited from A/c XX8910',
        sourceType: TransactionSourceType.sms,
        upiRef: null,
      );
      final superNotif = NotificationParser.parse(
        package: NotificationParser.superMoneyPackage,
        title: 'super.money',
        text: '₹450.50 paid to Swiggy',
        timestamp: fixedTime.add(const Duration(seconds: 80)),
      )!;

      await repo.insert(smsTx);
      await repo.insert(superNotif);

      expect(await repo.count(), 1);
      final merged = (await repo.getAll()).single;
      expect(merged.merchant, 'Swiggy');
      expect(merged.accountHint, 'XX8910');
      expect(merged.source, 'sms');
    });
  });
}
