import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/insights/presentation/screens/insights_view.dart';

void main() {
  testWidgets(
      'InsightsView does not overflow at 360dp with long merchant, long category, and large amounts across all cards',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime.now();
    final txRepo = InMemoryTransactionRepository();
    final analyticsRepo = InMemoryAnalyticsRepository(transactionRepository: txRepo);

    await txRepo.insert(Transaction(
      amount: 123456789, // ₹12,34,567.89
      direction: TransactionDirection.debit,
      merchant:
          'EXTRAORDINARILY LONG ENTERPRISE MERCHANT STORE PRIVATE LIMITED INDIA',
      accountHint: 'XX8910',
      timestamp: now.subtract(const Duration(days: 1)),
      rawText: 'Debited Rs 1234567.89 to Long Merchant',
      sourceType: TransactionSourceType.sms,
      category: 'Extraordinarily Long Category Name Testing Overflow',
      upiRef: '111122223333',
    ));

    await txRepo.insert(Transaction(
      amount: 987654321, // ₹98,76,543.21
      direction: TransactionDirection.credit,
      merchant: 'LARGE INCOMING SALARY AND DIVIDEND PAYMENT',
      accountHint: 'XX8910',
      timestamp: now.subtract(const Duration(days: 2)),
      rawText: 'Credited Rs 9876543.21',
      sourceType: TransactionSourceType.sms,
      category: 'Income',
      upiRef: '444455556666',
    ));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InsightsView(
            analyticsRepository: analyticsRepo,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Category Breakdown'), findsOneWidget);
    expect(find.text('Monthly Trend (Last 6 Months)'), findsOneWidget);

    // Scroll down to ensure Largest Transactions and Weekday Spend Pattern cards lay out cleanly
    await tester.scrollUntilVisible(
      find.text('Weekday Spend Pattern'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Largest Transactions'), findsOneWidget);
    expect(find.text('Weekday Spend Pattern'), findsOneWidget);
  });
}
