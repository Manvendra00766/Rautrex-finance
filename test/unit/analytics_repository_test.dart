import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

void main() {
  group('AnalyticsRepository queries unit tests', () {
    late TransactionRepository txRepo;
    late AnalyticsRepository analyticsRepo;

    setUp(() {
      txRepo = InMemoryTransactionRepository();
      analyticsRepo = InMemoryAnalyticsRepository(transactionRepository: txRepo);
    });

    test('handles empty database and empty ranges gracefully without errors', () async {
      final start = DateTime(2026, 10, 1);
      final end = DateTime(2026, 10, 31);

      final totals = await analyticsRepo.totalsForRange(start, end);
      expect(totals.spent, 0);
      expect(totals.received, 0);
      expect(totals.net, 0);
      expect(totals.txnCount, 0);

      expect(await analyticsRepo.dailyTotals(start, end), isEmpty);
      expect(await analyticsRepo.weeklyTotals(start, end), isEmpty);
      expect(await analyticsRepo.monthlyTotals(start, end), isEmpty);
      expect(await analyticsRepo.topMerchants(start, end), isEmpty);
      expect(await analyticsRepo.categoryTotals(start, end), isEmpty);
      expect(await analyticsRepo.largestTransactions(start, end), isEmpty);

      final comp = await analyticsRepo.comparison(start, end);
      expect(comp.currentSpent, 0);
      expect(comp.previousSpent, 0);
      expect(comp.delta, 0);
      expect(comp.percentageChange, 0.0);
    });

    test('handles inverted or zero-duration ranges without exceptions', () async {
      final start = DateTime(2026, 10, 31);
      final end = DateTime(2026, 10, 1); // inverted!

      final totals = await analyticsRepo.totalsForRange(start, end);
      expect(totals.spent, 0);
      expect(totals.txnCount, 0);

      final sameMoment = DateTime(2026, 10, 15);
      final sameTotals = await analyticsRepo.totalsForRange(sameMoment, sameMoment);
      expect(sameTotals.spent, 0);
      expect(sameTotals.txnCount, 0);
    });

    test('excludes category seed and kind transfer by default', () async {
      final now = DateTime(2026, 10, 15, 12, 0);

      // 1. Regular spend
      await txRepo.insert(Transaction(
        amount: 50000, // ₹500
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        timestamp: now,
        rawText: 'Swiggy',
        sourceType: TransactionSourceType.sms,
        category: 'Food',
        kind: TransactionKind.spend,
      ));

      // 2. Regular income
      await txRepo.insert(Transaction(
        amount: 2500000, // ₹25,000
        direction: TransactionDirection.credit,
        merchant: 'Salary',
        timestamp: now,
        rawText: 'Salary',
        sourceType: TransactionSourceType.sms,
        category: 'Other',
        kind: TransactionKind.income,
      ));

      // 3. Seed transaction (must ALWAYS be excluded)
      await txRepo.insert(Transaction(
        amount: 999900,
        direction: TransactionDirection.debit,
        merchant: 'Fake Seed Store',
        timestamp: now,
        rawText: 'Seed',
        sourceType: TransactionSourceType.sms,
        category: 'seed',
        kind: TransactionKind.spend,
      ));

      // 4. Transfer transaction (excluded by default)
      await txRepo.insert(Transaction(
        amount: 1000000, // ₹10,000
        direction: TransactionDirection.debit,
        merchant: 'Self Transfer to PNB',
        timestamp: now,
        rawText: 'Self',
        sourceType: TransactionSourceType.sms,
        category: 'Transfers',
        kind: TransactionKind.transfer,
      ));

      final start = DateTime(2026, 10, 1);
      final end = DateTime(2026, 10, 30);

      // Default: includeTransfers = false
      final defaultTotals = await analyticsRepo.totalsForRange(start, end, includeTransfers: false);
      expect(defaultTotals.spent, 50000); // Only Swiggy
      expect(defaultTotals.received, 2500000); // Only Salary
      expect(defaultTotals.net, 2450000);
      expect(defaultTotals.txnCount, 2);

      // Toggle: includeTransfers = true (includes transfer, but STILL excludes seed)
      final withTransfers = await analyticsRepo.totalsForRange(start, end, includeTransfers: true);
      expect(withTransfers.spent, 1050000); // Swiggy + Transfer (50,000 + 1,000,000)
      expect(withTransfers.received, 2500000);
      expect(withTransfers.txnCount, 3);
    });

    test('dailyTotals computes accurately and respects midnight boundary in local timezone', () async {
      // Day 1: 14 Oct 23:59:59 (just before midnight)
      final d1Night = DateTime(2026, 10, 14, 23, 59, 59);
      // Day 2: 15 Oct 00:00:01 (just after midnight)
      final d2Morning = DateTime(2026, 10, 15, 0, 0, 1);

      await txRepo.insert(Transaction(
        amount: 10000,
        direction: TransactionDirection.debit,
        merchant: 'Night Snack',
        timestamp: d1Night,
        rawText: 'Snack',
        sourceType: TransactionSourceType.sms,
        category: 'Food',
      ));

      await txRepo.insert(Transaction(
        amount: 20000,
        direction: TransactionDirection.debit,
        merchant: 'Morning Coffee',
        timestamp: d2Morning,
        rawText: 'Coffee',
        sourceType: TransactionSourceType.sms,
        category: 'Food',
      ));

      final start = DateTime(2026, 10, 14, 0, 0, 0);
      final end = DateTime(2026, 10, 16, 0, 0, 0);

      final dailies = await analyticsRepo.dailyTotals(start, end);
      expect(dailies.length, 2);

      expect(dailies[0].date, DateTime(2026, 10, 14));
      expect(dailies[0].spent, 10000);

      expect(dailies[1].date, DateTime(2026, 10, 15));
      expect(dailies[1].spent, 20000);
    });

    test('weeklyTotals groups by Monday as start of week', () async {
      // 2026-10-19 is a Monday
      final monday = DateTime(2026, 10, 19, 10, 0);
      // 2026-10-21 is a Wednesday (same week)
      final wednesday = DateTime(2026, 10, 21, 14, 0);
      // 2026-10-25 is a Sunday (same week)
      final sunday = DateTime(2026, 10, 25, 20, 0);
      // 2026-10-26 is the next Monday (next week)
      final nextMonday = DateTime(2026, 10, 26, 9, 0);

      await txRepo.insert(Transaction(
        amount: 10000,
        direction: TransactionDirection.debit,
        merchant: 'Mon Item',
        timestamp: monday,
        rawText: 'Mon',
        sourceType: TransactionSourceType.sms,
      ));
      await txRepo.insert(Transaction(
        amount: 20000,
        direction: TransactionDirection.debit,
        merchant: 'Wed Item',
        timestamp: wednesday,
        rawText: 'Wed',
        sourceType: TransactionSourceType.sms,
      ));
      await txRepo.insert(Transaction(
        amount: 30000,
        direction: TransactionDirection.debit,
        merchant: 'Sun Item',
        timestamp: sunday,
        rawText: 'Sun',
        sourceType: TransactionSourceType.sms,
      ));
      await txRepo.insert(Transaction(
        amount: 40000,
        direction: TransactionDirection.debit,
        merchant: 'Next Mon Item',
        timestamp: nextMonday,
        rawText: 'Next',
        sourceType: TransactionSourceType.sms,
      ));

      final start = DateTime(2026, 10, 1);
      final end = DateTime(2026, 10, 31);

      final weeks = await analyticsRepo.weeklyTotals(start, end);
      expect(weeks.length, 2);

      // Week 1: Mon 19 Oct to Sun 25 Oct
      expect(weeks[0].weekStart, DateTime(2026, 10, 19));
      expect(weeks[0].spent, 60000); // 10000 + 20000 + 30000
      expect(weeks[0].txnCount, 3);

      // Week 2: Mon 26 Oct
      expect(weeks[1].weekStart, DateTime(2026, 10, 26));
      expect(weeks[1].spent, 40000);
      expect(weeks[1].txnCount, 1);
    });

    test('monthlyTotals respects month boundary across months', () async {
      final oct31 = DateTime(2026, 10, 31, 23, 0);
      final nov1 = DateTime(2026, 11, 1, 1, 0);

      await txRepo.insert(Transaction(
        amount: 50000,
        direction: TransactionDirection.debit,
        merchant: 'Oct Tx',
        timestamp: oct31,
        rawText: 'Oct',
        sourceType: TransactionSourceType.sms,
      ));
      await txRepo.insert(Transaction(
        amount: 70000,
        direction: TransactionDirection.debit,
        merchant: 'Nov Tx',
        timestamp: nov1,
        rawText: 'Nov',
        sourceType: TransactionSourceType.sms,
      ));

      final start = DateTime(2026, 10, 1);
      final end = DateTime(2026, 11, 30);

      final months = await analyticsRepo.monthlyTotals(start, end);
      expect(months.length, 2);

      expect(months[0].monthStart, DateTime(2026, 10, 1));
      expect(months[0].spent, 50000);

      expect(months[1].monthStart, DateTime(2026, 11, 1));
      expect(months[1].spent, 70000);
    });

    test('topMerchants, categoryTotals, and largestTransactions compute accurately', () async {
      final now = DateTime(2026, 10, 20);

      await txRepo.insert(Transaction(
        amount: 50000, // ₹500
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        timestamp: now,
        rawText: 'Swiggy 1',
        sourceType: TransactionSourceType.sms,
        category: 'Food',
      ));
      await txRepo.insert(Transaction(
        amount: 30000, // ₹300
        direction: TransactionDirection.debit,
        merchant: 'Swiggy',
        timestamp: now,
        rawText: 'Swiggy 2',
        sourceType: TransactionSourceType.sms,
        category: 'Food',
      ));
      await txRepo.insert(Transaction(
        amount: 20000, // ₹200
        direction: TransactionDirection.debit,
        merchant: 'Uber',
        timestamp: now,
        rawText: 'Uber 1',
        sourceType: TransactionSourceType.sms,
        category: 'Transport',
      ));

      final start = DateTime(2026, 10, 1);
      final end = DateTime(2026, 10, 31);

      // Top Merchants
      final merchants = await analyticsRepo.topMerchants(start, end, limit: 5);
      expect(merchants.length, 2);
      expect(merchants[0].merchant, 'Swiggy');
      expect(merchants[0].total, 80000); // 50000 + 30000
      expect(merchants[0].count, 2);
      expect(merchants[1].merchant, 'Uber');
      expect(merchants[1].total, 20000);

      // Category Totals
      final categories = await analyticsRepo.categoryTotals(start, end);
      expect(categories.length, 2);
      expect(categories[0].category, 'Food');
      expect(categories[0].total, 80000);
      expect(categories[0].percentage, 80.0);
      expect(categories[1].category, 'Transport');
      expect(categories[1].total, 20000);
      expect(categories[1].percentage, 20.0);

      // Largest Transactions
      final largest = await analyticsRepo.largestTransactions(start, end, limit: 2);
      expect(largest.length, 2);
      expect(largest[0].amount, 50000);
      expect(largest[1].amount, 30000);
    });

    test('comparison computes delta and percentage vs previous equivalent period', () async {
      // Previous range: 2 Oct to 11 Oct (9 days)
      final earliestDate = DateTime(2026, 10, 1); // covers previous period
      final prevDate = DateTime(2026, 10, 5);
      final currDate = DateTime(2026, 10, 15);

      await txRepo.insert(Transaction(
        amount: 5000,
        direction: TransactionDirection.debit,
        merchant: 'Early Tx',
        timestamp: earliestDate,
        rawText: 'Early',
        sourceType: TransactionSourceType.sms,
      ));

      await txRepo.insert(Transaction(
        amount: 100000, // ₹1,000 in previous period
        direction: TransactionDirection.debit,
        merchant: 'Prev Merchant',
        timestamp: prevDate,
        rawText: 'Prev',
        sourceType: TransactionSourceType.sms,
      ));

      await txRepo.insert(Transaction(
        amount: 150000, // ₹1,500 in current period
        direction: TransactionDirection.debit,
        merchant: 'Curr Merchant',
        timestamp: currDate,
        rawText: 'Curr',
        sourceType: TransactionSourceType.sms,
      ));

      final start = DateTime(2026, 10, 11);
      final end = DateTime(2026, 10, 20);

      final comp = await analyticsRepo.comparison(start, end);
      expect(comp.isCovered, isTrue);
      expect(comp.currentSpent, 150000);
      expect(comp.previousSpent, 100000);
      expect(comp.delta, 50000);
      expect(comp.percentageChange, 50.0);
      expect(comp.isIncrease, isTrue);
    });

    test('comparison isCovered is false when previous period start is before earliest transaction in DB', () async {
      // Only insert current period transaction on 15 Oct
      await txRepo.insert(Transaction(
        amount: 150000,
        direction: TransactionDirection.debit,
        merchant: 'Curr Merchant',
        timestamp: DateTime(2026, 10, 15),
        rawText: 'Curr',
        sourceType: TransactionSourceType.sms,
      ));

      // Range: 11 Oct to 20 Oct (9 days), prevStart = 2 Oct
      // Earliest tx is 15 Oct > 2 Oct -> uncovered!
      final start = DateTime(2026, 10, 11);
      final end = DateTime(2026, 10, 20);

      final comp = await analyticsRepo.comparison(start, end);
      expect(comp.isCovered, isFalse);
    });
  });
}
