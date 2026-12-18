import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';

void main() {
  group('CurrencyUtils formatPaiseToRupees Indian digit grouping', () {
    test('formats zero paise correctly', () {
      expect(CurrencyUtils.formatPaiseToRupees(0), '₹0.00');
    });

    test('formats amounts under 100 paise (fractional rupees)', () {
      expect(CurrencyUtils.formatPaiseToRupees(5), '₹0.05');
      expect(CurrencyUtils.formatPaiseToRupees(50), '₹0.50');
      expect(CurrencyUtils.formatPaiseToRupees(99), '₹0.99');
    });

    test('formats whole rupee amounts', () {
      expect(CurrencyUtils.formatPaiseToRupees(100), '₹1.00');
      expect(CurrencyUtils.formatPaiseToRupees(50000), '₹500.00');
      expect(CurrencyUtils.formatPaiseToRupees(99900), '₹999.00');
    });

    test('formats thousands with 3-digit grouping', () {
      expect(CurrencyUtils.formatPaiseToRupees(100000), '₹1,000.00');
      expect(CurrencyUtils.formatPaiseToRupees(125050), '₹1,250.50');
      expect(CurrencyUtils.formatPaiseToRupees(2000000), '₹20,000.00');
      expect(CurrencyUtils.formatPaiseToRupees(9999900), '₹99,999.00');
    });

    test('formats lakhs with Indian 2-digit grouping after first 3 digits', () {
      expect(CurrencyUtils.formatPaiseToRupees(10000000), '₹1,00,000.00');
      expect(CurrencyUtils.formatPaiseToRupees(12345678), '₹1,23,456.78');
      expect(CurrencyUtils.formatPaiseToRupees(25000000), '₹2,50,000.00');
    });

    test('formats crores with repeated 2-digit grouping', () {
      expect(CurrencyUtils.formatPaiseToRupees(1000000000), '₹1,00,00,000.00');
      expect(CurrencyUtils.formatPaiseToRupees(9876543210), '₹9,87,65,432.10');
    });

    test('formats negative amounts correctly', () {
      expect(CurrencyUtils.formatPaiseToRupees(-12345678), '-₹1,23,456.78');
      expect(CurrencyUtils.formatPaiseToRupees(-45000), '-₹450.00');
    });

    test('supports optional positive sign and omitting symbol', () {
      expect(
        CurrencyUtils.formatPaiseToRupees(12345678, showPositiveSign: true),
        '+₹1,23,456.78',
      );
      expect(
        CurrencyUtils.formatPaiseToRupees(12345678, includeSymbol: false),
        '1,23,456.78',
      );
    });
  });
}
