import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';

void main() {
  group('MerchantNormaliser unit tests', () {
    test('normalises "ZEPTO MARKETPLA thru" to "Zepto Marketpla"', () {
      expect(
        MerchantNormaliser.normalise('ZEPTO MARKETPLA thru'),
        equals('Zepto Marketpla'),
      );
    });

    test('normalises "SWIGGY thru" to "Swiggy"', () {
      expect(
        MerchantNormaliser.normalise('SWIGGY thru'),
        equals('Swiggy'),
      );
    });

    test('normalises "Bemisaal  The Food Court" to "Bemisaal The Food Court" without altering mixed case', () {
      expect(
        MerchantNormaliser.normalise('Bemisaal  The Food Court'),
        equals('Bemisaal The Food Court'),
      );
    });

    test('normalises "Uttara  Rautela" to "Uttara Rautela"', () {
      expect(
        MerchantNormaliser.normalise('Uttara  Rautela'),
        equals('Uttara Rautela'),
      );
    });

    test('normalises "UPI Payment" to "Unknown payee"', () {
      expect(
        MerchantNormaliser.normalise('UPI Payment'),
        equals('Unknown payee'),
      );
    });

    test('normalises "UPI-110935724378-ICI5dfbab9c647a1da6e0635428e60a7c42-XXXXXXXXXX9924" to "Unknown payee"', () {
      expect(
        MerchantNormaliser.normalise('UPI-110935724378-ICI5dfbab9c647a1da6e0635428e60a7c42-XXXXXXXXXX9924'),
        equals('Unknown payee'),
      );
    });

    test('normalises "ICI5dfbab9c647a1da6e0635428e60a7c42-XXXXXXXXXX9924" to "Unknown payee"', () {
      expect(
        MerchantNormaliser.normalise('ICI5dfbab9c647a1da6e0635428e60a7c42-XXXXXXXXXX9924'),
        equals('Unknown payee'),
      );
    });

    test('normalises junk payee strings with XXXX and bare refs to "Unknown payee"', () {
      expect(MerchantNormaliser.normalise('HDFC Bank XX8910'), equals('Unknown payee'));
      expect(MerchantNormaliser.normalise('110935724378'), equals('Unknown payee'));
      expect(MerchantNormaliser.normalise('Ref: 110935724378'), equals('Unknown payee'));
    });

    test('preserves short acronyms 4 characters or fewer e.g. "PVR", "HDFC"', () {
      expect(MerchantNormaliser.normalise('PVR'), equals('PVR'));
      expect(MerchantNormaliser.normalise('HDFC'), equals('HDFC'));
    });

    test('strips trailing " via" and "thru UPI"', () {
      expect(MerchantNormaliser.normalise('AMAZON PAY via'), equals('Amazon Pay'));
      expect(MerchantNormaliser.normalise('FLIPKART thru UPI'), equals('Flipkart'));
    });

    test('trims punctuation from ends', () {
      expect(MerchantNormaliser.normalise('...Swiggy Store, '), equals('Swiggy Store'));
      expect(MerchantNormaliser.normalise('- ZOMATO -'), equals('Zomato'));
    });

    test('truncates nothing', () {
      const veryLong = 'THIS IS AN EXTRAORDINARILY LONG MERCHANT NAME OF A LOCAL SUPERMARKET STORE ENTERPRISE';
      final normalised = MerchantNormaliser.normalise(veryLong);
      expect(normalised.toLowerCase(), equals(veryLong.toLowerCase()));
      expect(normalised.length, equals(veryLong.length));
    });
  });
}
