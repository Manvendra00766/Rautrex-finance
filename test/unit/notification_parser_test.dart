import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

void main() {
  group('NotificationParser unit tests (GPay, PhonePe, Paytm)', () {
    final fixedTime = DateTime(2026, 12, 1, 14, 30);

    test('ignores non-allowlisted packages immediately', () {
      final tx = NotificationParser.parse(
        package: 'com.whatsapp',
        title: 'Friend',
        text: 'Paid ₹500 to Swiggy',
        timestamp: fixedTime,
      );
      expect(tx, isNull);
    });

    test('returns null on empty or garbage input without throwing', () {
      expect(
        NotificationParser.parse(
          package: NotificationParser.gpayPackage,
          title: '',
          text: '',
          timestamp: fixedTime,
        ),
        isNull,
      );
      expect(
        NotificationParser.parse(
          package: NotificationParser.phonePePackage,
          title: 'Random alert',
          text: 'Hello there 12345 ???',
          timestamp: fixedTime,
        ),
        isNull,
      );
      expect(
        NotificationParser.parse(
          package: NotificationParser.paytmPackage,
          title: 'Update available',
          text: 'Version 10.2 is ready',
          timestamp: fixedTime,
        ),
        isNull,
      );
    });

    group('Google Pay (com.google.android.apps.nbu.paisa.user)', () {
      test('parses payment sent with commas and decimals', () {
        final tx = NotificationParser.parse(
          package: NotificationParser.gpayPackage,
          title: 'Google Pay',
          text: 'Paid ₹1,299.50 to ZEPTO MARKETPLA',
          timestamp: fixedTime,
        );

        expect(tx, isNotNull);
        expect(tx!.amount, 129950);
        expect(tx.direction, TransactionDirection.debit);
        expect(tx.merchant, 'Zepto Marketpla');
        expect(tx.sourceType, TransactionSourceType.notification);
        expect(tx.source, 'notification');
      });

      test('parses payment received with optional UPI ref', () {
        final tx = NotificationParser.parse(
          package: NotificationParser.gpayPackage,
          title: 'Google Pay',
          text: 'You received ₹2,500.00 from Ravi Sharma. UPI Ref: 123456789012',
          timestamp: fixedTime,
        );

        expect(tx, isNotNull);
        expect(tx!.amount, 250000);
        expect(tx.direction, TransactionDirection.credit);
        expect(tx.merchant, 'Ravi Sharma');
        expect(tx.upiRef, '123456789012');
        expect(tx.dedupeHash, 'upi:123456789012:credit');
      });

      test('ignores failed, pending, promo, and money request notifications', () {
        const ignoredTexts = [
          'Payment of ₹450 to Swiggy failed due to bank error',
          'Payment of ₹450 to Swiggy is pending',
          'You won a scratch card! Earn ₹50 cashback',
          'Aman requested ₹500 on Google Pay',
          'Unrecognised message without amount',
        ];
        for (final msg in ignoredTexts) {
          expect(
            NotificationParser.parse(
              package: NotificationParser.gpayPackage,
              title: 'Google Pay',
              text: msg,
              timestamp: fixedTime,
            ),
            isNull,
            reason: 'Should ignore: $msg',
          );
        }
      });
    });

    group('PhonePe (com.phonepe.app)', () {
      test('parses payment sent', () {
        final tx = NotificationParser.parse(
          package: NotificationParser.phonePePackage,
          title: 'PhonePe',
          text: 'Payment of ₹14,905.75 to HD Fire Protect Limi is successful',
          timestamp: fixedTime,
        );

        expect(tx, isNotNull);
        expect(tx!.amount, 1490575);
        expect(tx.direction, TransactionDirection.debit);
        expect(tx.merchant, 'HD Fire Protect Limi');
        expect(tx.sourceType, TransactionSourceType.notification);
      });

      test('parses payment received', () {
        final tx = NotificationParser.parse(
          package: NotificationParser.phonePePackage,
          title: 'PhonePe',
          text: 'Money received ₹3,500 from Priya Verma',
          timestamp: fixedTime,
        );

        expect(tx, isNotNull);
        expect(tx!.amount, 350000);
        expect(tx.direction, TransactionDirection.credit);
        expect(tx.merchant, 'Priya Verma');
      });

      test('ignores failed, reward, reminder, and unrecognised notifications', () {
        const ignoredTexts = [
          'Payment of ₹500 to Swiggy failed',
          'Payment of ₹500 is processing',
          'Exciting cashback reward unlocked!',
          'Electricity bill due on 10 Dec reminder',
          'Welcome to PhonePe',
        ];
        for (final msg in ignoredTexts) {
          expect(
            NotificationParser.parse(
              package: NotificationParser.phonePePackage,
              title: 'PhonePe',
              text: msg,
              timestamp: fixedTime,
            ),
            isNull,
            reason: 'Should ignore: $msg',
          );
        }
      });
    });

    group('Paytm (net.one97.paytm)', () {
      test('parses payment sent', () {
        final tx = NotificationParser.parse(
          package: NotificationParser.paytmPackage,
          title: 'Paytm',
          text: 'Paid Rs. 320.50 to CHAI POINT',
          timestamp: fixedTime,
        );

        expect(tx, isNotNull);
        expect(tx!.amount, 32050);
        expect(tx.direction, TransactionDirection.debit);
        expect(tx.merchant, 'Chai Point');
        expect(tx.sourceType, TransactionSourceType.notification);
      });

      test('parses payment received', () {
        final tx = NotificationParser.parse(
          package: NotificationParser.paytmPackage,
          title: 'Paytm',
          text: 'Received Rs. 1,200.00 from Acme Corp',
          timestamp: fixedTime,
        );

        expect(tx, isNotNull);
        expect(tx!.amount, 120000);
        expect(tx.direction, TransactionDirection.credit);
        expect(tx.merchant, 'Acme Corp');
      });

      test('ignores failed, pending, cashback, and unrecognised notifications', () {
        const ignoredTexts = [
          'Payment of Rs. 250 to Uber declined',
          'Payment of Rs. 250 is awaiting confirmation',
          'Flat ₹100 cashback voucher waiting for you',
          'Refer a friend and earn ₹150',
          'Paytm Wallet security tip',
        ];
        for (final msg in ignoredTexts) {
          expect(
            NotificationParser.parse(
              package: NotificationParser.paytmPackage,
              title: 'Paytm',
              text: msg,
              timestamp: fixedTime,
            ),
            isNull,
            reason: 'Should ignore: $msg',
          );
        }
      });
    });
  });
}
