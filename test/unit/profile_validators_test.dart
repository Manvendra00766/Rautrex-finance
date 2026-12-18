import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/features/profile/domain/profile_validators.dart';

void main() {
  group('ProfileValidators unit tests', () {
    test('name validation trims whitespace, allows empty, and enforces max 40 chars', () {
      expect(ProfileValidators.validateName(null), isNull);
      expect(ProfileValidators.validateName('   '), isNull);
      expect(ProfileValidators.normalizeName('  Manvendra  '), 'Manvendra');
      expect(ProfileValidators.normalizeName('   '), isNull);

      final exactly40 = 'A' * 40;
      expect(ProfileValidators.validateName(' $exactly40 '), isNull);

      final fortyOne = 'A' * 41;
      expect(ProfileValidators.validateName(fortyOne), isNotNull);
    });

    test('suffix validation requires exactly 4 digits', () {
      expect(ProfileValidators.validateSuffix('8910'), isNull);
      expect(ProfileValidators.validateSuffix('0001'), isNull);
      expect(ProfileValidators.validateSuffix('123'), isNotNull);
      expect(ProfileValidators.validateSuffix('12345'), isNotNull);
      expect(ProfileValidators.validateSuffix('89ab'), isNotNull);
      expect(ProfileValidators.validateSuffix(''), isNotNull);
    });

    test('salary_day validation accepts 1-31 and rejects out-of-range', () {
      expect(ProfileValidators.validateSalaryDay(null), isNull);
      expect(ProfileValidators.validateSalaryDay(1), isNull);
      expect(ProfileValidators.validateSalaryDay(31), isNull);
      expect(ProfileValidators.validateSalaryDay(0), isNotNull);
      expect(ProfileValidators.validateSalaryDay(32), isNotNull);

      expect(ProfileValidators.validateSalaryDayText(''), isNull);
      expect(ProfileValidators.validateSalaryDayText('15'), isNull);
      expect(ProfileValidators.validateSalaryDayText('0'), isNotNull);
      expect(ProfileValidators.validateSalaryDayText('32'), isNotNull);
      expect(ProfileValidators.validateSalaryDayText('abc'), isNotNull);
    });

    test('month_start_day validation accepts 1-28 only', () {
      expect(ProfileValidators.validateMonthStartDay(1), isNull);
      expect(ProfileValidators.validateMonthStartDay(28), isNull);
      expect(ProfileValidators.validateMonthStartDay(0), isNotNull);
      expect(ProfileValidators.validateMonthStartDay(29), isNotNull);
      expect(ProfileValidators.validateMonthStartDay(null), isNotNull);
    });

    test('income converts whole rupees to integer paise using CurrencyUtils', () {
      expect(ProfileValidators.validateIncomeText(''), isNull);
      expect(ProfileValidators.parseIncomeToPaise('  '), isNull);

      expect(ProfileValidators.validateIncomeText('75000'), isNull);
      expect(ProfileValidators.parseIncomeToPaise('75000'), 7500000);
      expect(ProfileValidators.parseIncomeToPaise('₹ 1,25,000'), 12500000);

      expect(ProfileValidators.validateIncomeText('75000.50'), isNotNull);
      expect(ProfileValidators.validateIncomeText('0'), isNotNull);
      expect(ProfileValidators.validateIncomeText('-500'), isNotNull);
      expect(ProfileValidators.validateIncomeText('abc'), isNotNull);
    });
  });
}
