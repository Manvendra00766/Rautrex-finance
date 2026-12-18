import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/diagnostics/parser_diagnostics.dart';
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

void main() {
  group('CurrencyUtils string-to-paise conversion (pure integer math, no double)', () {
    test('converts standard rupee amounts with decimals to paise', () {
      expect(CurrencyUtils.parseRupeesToPaise('149.50'), 14950);
      expect(CurrencyUtils.parseRupeesToPaise('1299.05'), 129905);
      expect(CurrencyUtils.parseRupeesToPaise('0.75'), 75);
      expect(CurrencyUtils.parseRupeesToPaise('0.05'), 5);
      expect(CurrencyUtils.parseRupeesToPaise('100.5'), 10050); // 1 decimal digit = 50 paise
    });

    test('converts whole numbers without decimal point to paise', () {
      expect(CurrencyUtils.parseRupeesToPaise('500'), 50000);
      expect(CurrencyUtils.parseRupeesToPaise('25000'), 2500000);
      expect(CurrencyUtils.parseRupeesToPaise('0'), 0);
    });

    test('strips commas, currency symbols, and extra spaces cleanly', () {
      expect(CurrencyUtils.parseRupeesToPaise('1,299.50'), 129950);
      expect(CurrencyUtils.parseRupeesToPaise('₹ 25,000.00'), 2500000);
      expect(CurrencyUtils.parseRupeesToPaise('Rs. 450.00'), 45000);
      expect(CurrencyUtils.parseRupeesToPaise('INR 85.00'), 8500);
      expect(CurrencyUtils.parseRupeesToPaise('Rs.1,500'), 150000);
    });

    test('handles invalid numeric inputs gracefully by returning null', () {
      expect(CurrencyUtils.parseRupeesToPaise(''), isNull);
      expect(CurrencyUtils.parseRupeesToPaise('abc'), isNull);
      expect(CurrencyUtils.parseRupeesToPaise('12.34.56'), isNull);
    });
  });

  group('SmsParser sender ID validation', () {
    test('accepts valid Indian bank sender IDs', () {
      expect(SmsParser.isBankSender('VM-HDFCBK'), isTrue);
      expect(SmsParser.isBankSender('AX-SBIUPI'), isTrue);
      expect(SmsParser.isBankSender('VK-ICICIB'), isTrue);
      expect(SmsParser.isBankSender('VM-AXISBK'), isTrue);
      expect(SmsParser.isBankSender('AD-KOTAKB'), isTrue);
      expect(SmsParser.isBankSender('PAYTMB'), isTrue);
      expect(SmsParser.isBankSender('VK-PNBSMS'), isTrue);
    });

    test('rejects non-bank sender IDs and personal phone numbers', () {
      expect(SmsParser.isBankSender('VM-SWIGGY'), isFalse);
      expect(SmsParser.isBankSender('AD-ZOMATO'), isFalse);
      expect(SmsParser.isBankSender('VK-AMAZON'), isFalse);
      expect(SmsParser.isBankSender('DOMINOS'), isFalse);
      expect(SmsParser.isBankSender('+919876543210'), isFalse);
      expect(SmsParser.isBankSender('9876543210'), isFalse);
      expect(SmsParser.isBankSender('AIRTEL'), isFalse);
    });
  });

  group('SmsParser realistic anonymised Indian bank SMS parsing', () {
    final fixedTime = DateTime(2026, 10, 25, 14, 0);

    // 1. HDFC Debit UPI
    test('1. Parses HDFC Bank debit UPI SMS', () {
      const sms = 'HDFC Bank: Rs 450.00 debited from A/c XX4589 to SWIGGY UPI:429811223344 on 25-OCT-26. Avl bal: Rs 15200.00.';
      final tx = SmsParser.parse(body: sms, sender: 'VM-HDFCBK', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 45000); // ₹450.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'Swiggy');
      expect(tx.accountHint, 'XX4589');
      expect(tx.upiRef, '429811223344');
      expect(tx.dedupeHash, 'upi:429811223344:debit');
      expect(tx.sourceType, TransactionSourceType.sms);
    });

    // 2. HDFC Credit UPI
    test('2. Parses HDFC Bank credit UPI SMS', () {
      const sms = 'HDFC Bank: Rs 1500.00 credited to A/c XX4589 by VPA friend@upi UPI Ref 429811223345. Avl Bal: Rs 16700.00.';
      final tx = SmsParser.parse(body: sms, sender: 'VK-HDFCBK', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 150000); // ₹1,500.00
      expect(tx.direction, TransactionDirection.credit);
      expect(tx.merchant, 'friend@upi');
      expect(tx.accountHint, 'XX4589');
      expect(tx.upiRef, '429811223345');
      expect(tx.dedupeHash, 'upi:429811223345:credit');
    });

    // 3. HDFC Card Debit
    test('3. Parses HDFC Bank credit card spend SMS', () {
      const sms = 'Alert: INR 2,499.00 spent on HDFC Bank Card ending 6789 at FLIPKART on 24-OCT-26. Avl lmt: INR 85000.00.';
      final tx = SmsParser.parse(body: sms, sender: 'AD-HDFCBK', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 249900); // ₹2,499.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'Flipkart');
      expect(tx.accountHint, '6789');
      expect(tx.upiRef, isNull);
      expect(tx.dedupeHash.startsWith('fallback:'), isTrue);
    });

    // 4. SBI Debit UPI
    test('4. Parses SBI UPI debit alert SMS', () {
      const sms = 'Dear UPI user A/C XX1234 debited by 320.0 on date 25Oct26 trf to CHAI POINT Refno 429855667781. Avl Bal Rs 5200.0.';
      final tx = SmsParser.parse(body: sms, sender: 'AX-SBIUPI', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 32000); // ₹320.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'Chai Point');
      expect(tx.accountHint, 'XX1234');
      expect(tx.upiRef, '429855667781');
      expect(tx.dedupeHash, 'upi:429855667781:debit');
    });

    // 5. SBI Credit Transfer
    test('5. Parses SBI account credited SMS', () {
      const sms = 'Your A/C XX1234 has been credited by Rs. 25,000.00 on 25-10-26 by transfer from ACME CORP. Ref No 429855667788.';
      final tx = SmsParser.parse(body: sms, sender: 'BZ-SBIINB', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 2500000); // ₹25,000.00
      expect(tx.direction, TransactionDirection.credit);
      expect(tx.merchant, 'Acme Corp');
      expect(tx.accountHint, 'XX1234');
      expect(tx.upiRef, '429855667788');
    });

    // 6. SBI ATM Cash Withdrawal
    test('6. Parses SBI ATM withdrawal SMS without UPI ref', () {
      const sms = 'Dear SBI User, your A/c XX1234 debited by Rs 2000.00 on 24Oct26 at ATM. Avl Bal: Rs 15000.00.';
      final tx = SmsParser.parse(body: sms, sender: 'AX-SBIINB', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 200000); // ₹2,000.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.accountHint, 'XX1234');
      expect(tx.upiRef, isNull);
      expect(tx.dedupeHash.startsWith('fallback:'), isTrue);
    });

    // 7. ICICI Debit UPI
    test('7. Parses ICICI Bank UPI debit SMS', () {
      const sms = 'Dear Customer, your A/c XX7711 is debited for INR 1,299.00 on 25-Oct-26. Info: Amazon. UPI Ref: 429899001122. Avl Bal: INR 12000.';
      final tx = SmsParser.parse(body: sms, sender: 'VM-ICICIB', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 129900); // ₹1,299.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'Amazon');
      expect(tx.accountHint, 'XX7711');
      expect(tx.upiRef, '429899001122');
    });

    // 8. ICICI Credit
    test('8. Parses ICICI Bank account credited SMS', () {
      const sms = 'Dear Customer, your A/c XX7711 has been credited with INR 3,500.00 on 24-Oct-26 from Jane Doe. UPI RRN 429899001123.';
      final tx = SmsParser.parse(body: sms, sender: 'VK-ICICIT', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 350000); // ₹3,500.00
      expect(tx.direction, TransactionDirection.credit);
      expect(tx.merchant, 'Jane Doe');
      expect(tx.accountHint, 'XX7711');
      expect(tx.upiRef, '429899001123');
    });

    // 9. Axis Bank Debit UPI
    test('9. Parses Axis Bank UPI debit SMS', () {
      const sms = 'Axis Bank: INR 85.00 debited from A/c XX9002 for UPI payment to Zepto. UPI Ref 429800112233. Balance INR 4500.00.';
      final tx = SmsParser.parse(body: sms, sender: 'VM-AXISBK', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 8500); // ₹85.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'Zepto');
      expect(tx.accountHint, 'XX9002');
      expect(tx.upiRef, '429800112233');
    });

    // 10. Axis Bank Credit
    test('10. Parses Axis Bank credit SMS', () {
      const sms = 'Axis Bank: INR 10,000.00 credited to A/c XX9002 on 25-10-26 by transfer from Global Corp. UPI Ref 429800112234.';
      final tx = SmsParser.parse(body: sms, sender: 'VK-AXISBK', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 1000000); // ₹10,000.00
      expect(tx.direction, TransactionDirection.credit);
      expect(tx.merchant, 'Global Corp');
      expect(tx.accountHint, 'XX9002');
      expect(tx.upiRef, '429800112234');
    });

    // 11. Axis Bank ATM Cash
    test('11. Parses Axis Bank ATM cash withdrawal SMS', () {
      const sms = 'Axis Bank: Rs. 500.00 withdrawn from ATM A/c XX9002 on 23-OCT-26. Avl Bal Rs 4000.00.';
      final tx = SmsParser.parse(body: sms, sender: 'AXISBK', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 50000); // ₹500.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'ATM withdrawal');
      expect(tx.category, 'Cash');
      expect(tx.accountHint, 'XX9002');
      expect(tx.upiRef, isNull);
    });

    // 12. Kotak Bank Debit UPI
    test('12. Parses Kotak Mahindra Bank debit UPI SMS', () {
      const sms = 'Sent Rs. 650.00 from Kotak Bank A/c XX3456 to uber@axis on 25-Oct-26. UPI Ref 429833445566.';
      final tx = SmsParser.parse(body: sms, sender: 'VM-KOTAKB', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 65000); // ₹650.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'uber@axis');
      expect(tx.accountHint, 'XX3456');
      expect(tx.upiRef, '429833445566');
    });

    // 13. Kotak Bank Credit
    test('13. Parses Kotak Mahindra Bank credit SMS', () {
      const sms = 'Received Rs. 1,200.00 in Kotak Bank A/c XX3456 from client@okicici. UPI Ref 429833445567. Avl Bal Rs 8900.00.';
      final tx = SmsParser.parse(body: sms, sender: 'VK-KOTAKB', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 120000); // ₹1,200.00
      expect(tx.direction, TransactionDirection.credit);
      expect(tx.merchant, 'client@okicici');
      expect(tx.accountHint, 'XX3456');
      expect(tx.upiRef, '429833445567');
    });

    // 14. Paytm Payments Bank Debit
    test('14. Parses Paytm Payments Bank debit SMS', () {
      const sms = 'Paid Rs. 150.00 from Paytm Payments Bank A/c XX8899 to Mother Dairy. UPI Ref 429877889900.';
      final tx = SmsParser.parse(body: sms, sender: 'VM-PAYTMB', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 15000); // ₹150.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'Mother Dairy');
      expect(tx.accountHint, 'XX8899');
      expect(tx.upiRef, '429877889900');
    });

    // 15. Paytm Payments Bank Credit
    test('15. Parses Paytm Payments Bank credit SMS', () {
      const sms = 'Received Rs. 500.00 in your Paytm Payments Bank A/c XX8899 from Rohan. UPI Ref 429877889901.';
      final tx = SmsParser.parse(body: sms, sender: 'PAYTMB', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 50000); // ₹500.00
      expect(tx.direction, TransactionDirection.credit);
      expect(tx.merchant, 'Rohan');
      expect(tx.accountHint, 'XX8899');
      expect(tx.upiRef, '429877889901');
    });

    // 16. Punjab National Bank Debit
    test('16. Parses PNB debit alert SMS', () {
      const sms = 'Dear Customer, A/c XX2233 debited by Rs. 420.00 on 25-Oct-26 via UPI to Zomato UPI Ref 429866778899.';
      final tx = SmsParser.parse(body: sms, sender: 'VK-PNBSMS', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 42000); // ₹420.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'Zomato');
      expect(tx.accountHint, 'XX2233');
      expect(tx.upiRef, '429866778899');
    });

    // 17. Bank of Baroda Credit
    test('17. Parses Bank of Baroda credit SMS', () {
      const sms = 'Your A/C XX5544 is credited with Rs 4,000.00 on 25-10-26 by UPI Ref 429844556677. Avl Bal Rs 14000.00.';
      final tx = SmsParser.parse(body: sms, sender: 'AD-BOBTXN', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 400000); // ₹4,000.00
      expect(tx.direction, TransactionDirection.credit);
      expect(tx.accountHint, 'XX5544');
      expect(tx.upiRef, '429844556677');
    });

    // 18. Canara Bank Debit
    test('18. Parses Canara Bank debit SMS', () {
      const sms = 'Canara Bank: Rs 250.00 debited from A/c XX6677 to BookMyShow. UPI Ref 429822334455. Avl Bal Rs 8250.00.';
      final tx = SmsParser.parse(body: sms, sender: 'VM-CANBNK', timestamp: fixedTime);

      expect(tx, isNotNull);
      expect(tx!.amount, 25000); // ₹250.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'BookMyShow');
      expect(tx.accountHint, 'XX6677');
      expect(tx.upiRef, '429822334455');
    });

    // 19. Discard non-bank senders (e.g. food delivery app or personal number)
    test('19. Ignores messages from non-bank senders', () {
      const sms = 'Your order of Rs 450.00 at Swiggy has been delivered!';
      final tx = SmsParser.parse(body: sms, sender: 'VM-SWIGGY', timestamp: fixedTime);
      expect(tx, isNull);

      final txPersonal = SmsParser.parse(body: sms, sender: '+919876543210', timestamp: fixedTime);
      expect(txPersonal, isNull);
    });

    // 20. Discard OTP messages
    test('20. Ignores OTP and verification code messages from banks', () {
      const otpSms = 'Your OTP for transaction of Rs 500.00 on HDFC Bank Card XX1234 is 482910. Valid for 10 mins. Do not share OTP with anyone.';
      final tx = SmsParser.parse(body: otpSms, sender: 'VK-HDFCBK', timestamp: fixedTime);
      expect(tx, isNull);
    });

    // 21. Discard Failed/Declined transaction messages
    test('21. Ignores failed or declined transaction alerts', () {
      const failedSms = 'Your transaction of Rs 250.00 to Swiggy on SBI A/c XX1234 has failed due to bank technical issue. Amount has not been debited.';
      final tx = SmsParser.parse(body: failedSms, sender: 'AX-SBIUPI', timestamp: fixedTime);
      expect(tx, isNull);

      const declinedSms = 'Alert: Transaction of INR 1,200.00 on ICICI Card XX7711 was declined due to insufficient funds.';
      final tx2 = SmsParser.parse(body: declinedSms, sender: 'VM-ICICIB', timestamp: fixedTime);
      expect(tx2, isNull);
    });

    // 22. Discard balance-only alerts
    test('22. Ignores balance-only inquiry alerts without transaction action', () {
      const balSms = 'Dear Customer, Avl Bal in your ICICI Bank A/c XX7711 as of 25-Oct-26 is INR 18,450.00. Thank you for banking with us.';
      final tx = SmsParser.parse(body: balSms, sender: 'VM-ICICIB', timestamp: fixedTime);
      expect(tx, isNull);
    });

    // 23. Discard promotional and loan offers
    test('23. Ignores promotional, cashback, and pre-approved loan SMS', () {
      const promoSms = 'Congratulations! You are eligible for a pre-approved personal loan of Rs 5,00,000 at low EMI. Apply now at axisbank.com/loan.';
      final tx = SmsParser.parse(body: promoSms, sender: 'VK-AXISBK', timestamp: fixedTime);
      expect(tx, isNull);
    });

    // 24. Discard mandate/autopay registrations
    test('24. Ignores scheduled auto-pay or mandate registration messages', () {
      const mandateSms = 'Dear Customer, E-Mandate for Rs 999.00 created successfully on your HDFC Bank A/c XX4589 for Netflix. Next debit on 10-Nov-26.';
      final tx = SmsParser.parse(body: mandateSms, sender: 'VM-HDFCBK', timestamp: fixedTime);
      expect(tx, isNull);
    });

    // 25. HDFC Multiline Bare "Ref <12 digits>" UPI Debit
    test('25. Parses HDFC multiline SMS with bare Ref and ignores helpline numbers', () {
      const sms = '''
Sent Rs.32.00
From HDFC Bank A/C *1234
To RAVI SHARMA
On 25/10/26
Ref 123456789012
Not You?
Call 18002586161/SMS BLOCK UPI to 7308080808''';

      final tx = SmsParser.parse(body: sms, sender: 'VM-HDFCBK-T', timestamp: fixedTime);
      expect(tx, isNotNull);
      expect(tx!.amount, 3200); // Rs. 32.00 = 3200 paise
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'Ravi Sharma');
      expect(tx.accountHint, '1234');
      expect(tx.upiRef, '123456789012');
      expect(tx.dedupeHash, 'upi:123456789012:debit');
    });

    // 26. HDFC Multiline with Store Code in Payee Name
    test('26. Parses HDFC multiline SMS with store code in merchant name', () {
      const sms = '''
Sent Rs.149.00
From HDFC Bank A/C *1234
To RELIANCE FRESH STORE 402
On 25/10/26
Ref 123456789013
Not You?
Call 18002586161/SMS BLOCK UPI to 7308080808''';

      final tx = SmsParser.parse(body: sms, sender: 'VM-HDFCBK-T', timestamp: fixedTime);
      expect(tx, isNotNull);
      expect(tx!.amount, 14900); // Rs. 149.00
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'Reliance Fresh Store 402');
      expect(tx.accountHint, '1234');
      expect(tx.upiRef, '123456789013');
      expect(tx.dedupeHash, 'upi:123456789013:debit');
    });

    // 27. HDFC Multiline Credit Variant
    test('27. Parses HDFC multiline credit alert with bare Ref', () {
      const sms = '''
Received Rs.1,500.00
In HDFC Bank A/C *1234
From JOHN DOE
On 25/10/26
Ref 987654321098
Avl Bal: Rs 16,700.00''';

      final tx = SmsParser.parse(body: sms, sender: 'VM-HDFCBK-T', timestamp: fixedTime);
      expect(tx, isNotNull);
      expect(tx!.amount, 150000); // Rs. 1,500.00
      expect(tx.direction, TransactionDirection.credit);
      expect(tx.merchant, 'John Doe');
      expect(tx.accountHint, '1234');
      expect(tx.upiRef, '987654321098');
      expect(tx.dedupeHash, 'upi:987654321098:credit');
    });

    // 28. HDFC Dual Alert Format A
    test('28. Parses HDFC Format A with Info: UPI-<12-digits>', () {
      const sms = 'UPDATE: INR 14,905.00 debited from HDFC Bank XX8910 on 17-OCT-26. Info: UPI-110935724378-ICI5dfbab9c647a1da6e0635428e60a7c42-XXXXXXXXXX9924. Avl bal:INR 39,419.76';
      final tx = SmsParser.parse(body: sms, sender: 'VM-HDFCBK', timestamp: fixedTime);
      expect(tx, isNotNull);
      expect(tx!.amount, 1490500);
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.upiRef, '110935724378');
      expect(tx.dedupeHash, 'upi:110935724378:debit');
      expect(tx.merchant, 'Unknown payee');
      expect(tx.accountHint, 'XX8910');
    });

    // 29. HDFC Dual Alert Format B
    test('29. Parses HDFC Format B with towards <NAME> on and Application No.', () {
      const sms = 'HDFC Bank: Rs 14905.00 debited from A/c **8910 towards HD Fire Protect Limi on 17-10-26. Application No. ICI5dfbab9c647a1da6e0635428e60a7c42, UMN: 5dcfabe1fd7bb8a9e0634bcee10a5083@okhdfcbank.';
      final tx = SmsParser.parse(body: sms, sender: 'VM-HDFCBK', timestamp: fixedTime);
      expect(tx, isNotNull);
      expect(tx!.amount, 1490500);
      expect(tx.direction, TransactionDirection.debit);
      expect(tx.merchant, 'HD Fire Protect Limi');
      expect(tx.accountHint, '8910');
    });
  });

  group('SmsParser bank-agnostic TRAI headers, Bank of India, and skip diagnostics', () {
    final fixedTime = DateTime(2026, 12, 9, 10, 0);

    test('parses BOI debit SMS with Delhi Metro, collapsed double spaces, and helpline ignored', () {
      const sms1 =
          'Rs.32.00 debited A/cXX5873 and credited to Delhi Metro via UPI Ref No 222387256713 on 08Dec26. Call 18001031906, if not done by you. -BOI';
      final res1 = SmsParser.parseDetailed(
        body: sms1,
        sender: 'JD-BOIIND-S',
        timestamp: fixedTime,
      );
      expect(res1.bankLabel, 'Bank of India');
      expect(res1.accountSuffix, '5873');
      final tx1 = res1.transaction;
      expect(tx1, isNotNull);
      expect(tx1!.amount, 3200);
      expect(tx1.direction, TransactionDirection.debit);
      expect(tx1.upiRef, '222387256713');
      expect(tx1.merchant, 'Delhi Metro');
      expect(tx1.accountSuffix, '5873');
      expect(tx1.dedupeHash, 'upi:222387256713:debit');

      const sms2 =
          'Rs.75.00 debited A/cXX5873 and credited to RAMESH  KUMAR via UPI Ref No 222389740267 on 08Dec26. Call 18001031906, if not done by you. -BOI';
      final tx2 = SmsParser.parse(
        body: sms2,
        sender: 'JM-BOIIND-S',
        timestamp: fixedTime,
      );
      expect(tx2, isNotNull);
      expect(tx2!.amount, 7500);
      expect(tx2.direction, TransactionDirection.debit);
      expect(tx2.merchant, 'RAMESH KUMAR');
      expect(tx2.upiRef, '222389740267');
      expect(tx2.accountSuffix, '5873');

      const sms3 =
          'Rs.253.00 debited A/cXX5873 and credited to Zepto via UPI Ref No 618981578314 on 26Nov26. Call 18001031906, if not done by you. -BOI';
      final tx3 = SmsParser.parse(
        body: sms3,
        sender: 'JK-BOIIND-S',
        timestamp: fixedTime,
      );
      expect(tx3, isNotNull);
      expect(tx3!.amount, 25300);
      expect(tx3.direction, TransactionDirection.debit);
      expect(tx3.merchant, 'Zepto');
      expect(tx3.upiRef, '618981578314');
      expect(tx3.accountSuffix, '5873');
    });

    test('parses BOI credit SMS stopping ref before .Avl Bal and naming payee UPI credit', () {
      const sms4 =
          'BOI -  Rs.700.00 Credited to your Ac XX5873 on 09-12-26 by UPI ref No.634310574857.Avl Bal 2157.49';
      final tx4 = SmsParser.parse(
        body: sms4,
        sender: 'JM-BOIIND-S',
        timestamp: fixedTime,
      );
      expect(tx4, isNotNull);
      expect(tx4!.amount, 70000);
      expect(tx4.direction, TransactionDirection.credit);
      expect(tx4.upiRef, '634310574857');
      expect(tx4.accountSuffix, '5873');
      expect(tx4.merchant, 'UPI credit');
      expect(tx4.dedupeHash, 'upi:634310574857:credit');

      const sms5 =
          'BOI -  Rs.1.00 Credited to your Ac XX5873 on 08-12-26 by UPI ref No.634269881683.Avl Bal 2493.49';
      final tx5 = SmsParser.parse(
        body: sms5,
        sender: 'JK-BOIIND-S',
        timestamp: fixedTime,
      );
      expect(tx5, isNotNull);
      expect(tx5!.amount, 100);
      expect(tx5.direction, TransactionDirection.credit);
      expect(tx5.upiRef, '634269881683');
      expect(tx5.accountSuffix, '5873');
    });

    test('accepts JM-, JD-, JK-, JX- TRAI headers and unknown bank tokens without allowlist', () {
      for (final prefix in ['JM', 'JD', 'JK', 'JX']) {
        expect(SmsParser.isBankSender('$prefix-BOIIND-S'), isTrue);
        expect(SmsParser.isBankSender('$prefix-KVBBNK-T'), isTrue);
      }
      expect(SmsParser.extractBankLabel('JD-BOIIND-S'), 'Bank of India');
      expect(SmsParser.extractBankLabel('JX-KVBBNK-T'), 'KVBBNK');

      final unknownBankTx = SmsParser.parse(
        body: 'Rs.199.00 debited from A/cXX1122 on 08Dec26.',
        sender: 'JX-NEWBNK-S',
        timestamp: fixedTime,
      );
      expect(unknownBankTx, isNotNull);
      expect(unknownBankTx!.amount, 19900);
      expect(unknownBankTx.merchant, 'Unknown payee');
      expect(unknownBankTx.accountSuffix, '1122');
      expect(unknownBankTx.upiRef, isNull);
    });

    test('rejects Delhivery OTP, -P promo, -G govt/DND, and never treats helpline 18001031906 as amount or ref', () {
      final otp = SmsParser.parseDetailed(
        body: '810877 is your OTP to log on to Delhivery',
        sender: 'JD-DLHVRY-S',
        timestamp: fixedTime,
      );
      expect(otp.transaction, isNull);
      expect(otp.skipReason, SmsSkipReason.rejectedKeyword);

      final promo = SmsParser.parseDetailed(
        body: '45% Offer on Shein Get flat 25% off',
        sender: 'JX-SHEINI-P',
        timestamp: fixedTime,
      );
      expect(promo.transaction, isNull);
      expect(promo.skipReason, SmsSkipReason.badSender);

      final govt = SmsParser.parseDetailed(
        body: 'Register DND at 1909 to stop promo SMS. Rs.0',
        sender: 'JE-TRAIND-G',
        timestamp: fixedTime,
      );
      expect(govt.transaction, isNull);
      expect(govt.skipReason, SmsSkipReason.badSender);

      final noAmt = SmsParser.parseDetailed(
        body: 'Your A/c XX5873 was debited today. Call 18001031906 if not done by you.',
        sender: 'JD-BOIIND-S',
        timestamp: fixedTime,
      );
      expect(noAmt.transaction, isNull);
      expect(noAmt.skipReason, SmsSkipReason.noAmount);

      final noRefHelpline = SmsParser.parse(
        body: 'Rs.50.00 debited A/cXX5873 on 08Dec26. Call 18001031906, if not done by you. -BOI',
        sender: 'JD-BOIIND-S',
        timestamp: fixedTime,
      );
      expect(noRefHelpline, isNotNull);
      expect(noRefHelpline!.amount, 5000);
      expect(noRefHelpline.upiRef, isNull);
      expect(noRefHelpline.merchant, 'Unknown payee');
    });

    test('parses in-text ddMMMyy and dd-MM-yy dates and masks 6+ digit runs except last 4', () {
      expect(SmsParser.extractInTextDate('paid on 08Dec26'), DateTime(2026, 12, 8));
      expect(SmsParser.extractInTextDate('credited on 09-12-26'), DateTime(2026, 12, 9));

      const raw = 'UPI Ref No 222387256713. Call 18001031906.';
      final masked = ParserDiagnostics.maskDiagnosticLongRuns(raw);
      expect(masked, 'UPI Ref No XXXXXXXX6713. Call XXXXXXX1906.');
    });
  });
}
