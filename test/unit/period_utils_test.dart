import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/utils/period_utils.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

void main() {
  group('PeriodUtils unit tests', () {
    test('start day 1 matches calendar month with half-open range in local midnight', () {
      final date = DateTime(2026, 10, 15, 23, 59, 59);
      final start = periodStartFor(date, 1);
      final end = periodEndFor(date, 1);

      expect(start, DateTime(2026, 10, 1));
      expect(end, DateTime(2026, 11, 1));
      expect(start.isUtc, isFalse);
      expect(end.isUtc, isFalse);
      expect(start.hour, 0);
      expect(start.minute, 0);
      expect(start.second, 0);
    });

    test('start day 25 spans Dec -> Jan year boundary accurately', () {
      // Jan 10 belongs to [Dec 25 prev year, Jan 25 current year)
      final jan10 = DateTime(2026, 1, 10, 14, 30);
      expect(periodStartFor(jan10, 25), DateTime(2025, 12, 25));
      expect(periodEndFor(jan10, 25), DateTime(2026, 1, 25));

      // Dec 26 belongs to [Dec 25 current year, Jan 25 next year)
      final dec26 = DateTime(2025, 12, 26, 9, 0);
      expect(periodStartFor(dec26, 25), DateTime(2025, 12, 25));
      expect(periodEndFor(dec26, 25), DateTime(2026, 1, 25));

      // Exactly on boundary 25th 00:00:00 starts the new period (half-open)
      final jan25Midnight = DateTime(2026, 1, 25, 0, 0);
      expect(periodStartFor(jan25Midnight, 25), DateTime(2026, 1, 25));
      expect(periodEndFor(jan25Midnight, 25), DateTime(2026, 2, 25));

      // 1 millisecond before nextStart belongs to previous period
      final jan24LastMs = DateTime(2026, 1, 24, 23, 59, 59, 999);
      expect(periodStartFor(jan24LastMs, 25), DateTime(2025, 12, 25));
    });

    test('February with month start day 28 handles boundary cleanly', () {
      final feb27 = DateTime(2026, 2, 27, 20, 0);
      expect(periodStartFor(feb27, 28), DateTime(2026, 1, 28));
      expect(periodEndFor(feb27, 28), DateTime(2026, 2, 28));

      final feb28 = DateTime(2026, 2, 28, 0, 0);
      expect(periodStartFor(feb28, 28), DateTime(2026, 2, 28));
      expect(periodEndFor(feb28, 28), DateTime(2026, 3, 28));
    });

    test('AnalyticsRepository.monthlyTotals preserves default=1 and supports custom monthStartDay', () async {
      final txRepo = InMemoryTransactionRepository();
      final analyticsRepo = InMemoryAnalyticsRepository(transactionRepository: txRepo);

      await txRepo.insert(Transaction(
        amount: 10000,
        direction: TransactionDirection.debit,
        merchant: 'Dec Late',
        timestamp: DateTime(2025, 12, 28, 12, 0),
        rawText: 'tx1',
        sourceType: TransactionSourceType.sms,
        upiRef: 'REF1',
      ));
      await txRepo.insert(Transaction(
        amount: 20000,
        direction: TransactionDirection.debit,
        merchant: 'Jan Early',
        timestamp: DateTime(2026, 1, 10, 12, 0),
        rawText: 'tx2',
        sourceType: TransactionSourceType.sms,
        upiRef: 'REF2',
      ));

      final defaultMonthly = await analyticsRepo.monthlyTotals(
        DateTime(2025, 12, 1),
        DateTime(2026, 2, 1),
      );
      expect(defaultMonthly.length, 2);
      expect(defaultMonthly[0].monthStart, DateTime(2025, 12, 1));
      expect(defaultMonthly[1].monthStart, DateTime(2026, 1, 1));

      final customMonthly = await analyticsRepo.monthlyTotals(
        DateTime(2025, 12, 25),
        DateTime(2026, 1, 25),
        monthStartDay: 25,
      );
      expect(customMonthly.length, 1);
      expect(customMonthly.single.monthStart, DateTime(2025, 12, 25));
      expect(customMonthly.single.spent, 30000);
    });
  });
}
