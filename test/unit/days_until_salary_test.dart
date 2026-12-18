import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/utils/period_utils.dart';

void main() {
  group('daysUntilSalary unit tests', () {
    test('salary day 31 clamps to 30 in a 30-day month (April)', () {
      expect(daysUntilSalary(DateTime(2026, 4, 15, 10, 0), 31), 15);
      expect(daysUntilSalary(DateTime(2026, 4, 30, 18, 0), 31), 0);
    });

    test('salary day 31 clamps to Feb 28 in non-leap year and Feb 29 in leap year', () {
      // 2026 is not a leap year (28 days in Feb)
      expect(daysUntilSalary(DateTime(2026, 2, 1), 31), 27);
      expect(daysUntilSalary(DateTime(2026, 2, 15), 31), 13);
      expect(daysUntilSalary(DateTime(2026, 2, 28), 31), 0);

      // 2024 is a leap year (29 days in Feb)
      expect(daysUntilSalary(DateTime(2024, 2, 15), 31), 14);
      expect(daysUntilSalary(DateTime(2024, 2, 29), 31), 0);
    });

    test('rolls over to next month when salary day already passed', () {
      // Today Dec 20, salary day 5 -> Jan 5 next year = 16 days
      expect(daysUntilSalary(DateTime(2026, 12, 20), 5), 16);

      // Today Jan 20, salary day 1 -> Feb 1 = 12 days
      expect(daysUntilSalary(DateTime(2026, 1, 20), 1), 12);

      // Today same as salary day -> 0 days
      expect(daysUntilSalary(DateTime(2026, 5, 1, 22, 0), 1), 0);
    });
  });
}
