import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_view.dart';
import 'package:rautrex_test/features/home/presentation/widgets/spend_summary_card.dart';
import 'package:rautrex_test/features/transactions/presentation/screens/transactions_view.dart';

void main() {
  final longNameTx = Transaction(
    id: 1,
    amount: 1490500, // ₹14,905.00
    direction: TransactionDirection.debit,
    merchant: 'THIS IS AN EXTRAORDINARILY LONG MERCHANT NAME OF A LOCAL SUPERMARKET STORE ENTERPRISE PVT LTD',
    accountHint: 'XX8910',
    timestamp: DateTime(2026, 10, 17, 1, 37, 24),
    rawText: 'Withdrawn Rs.14905 From HDFC Bank Card x6014 At SBI MOULSARI ARCADE DL On 2026-11-03:19:24:15',
    sourceType: TransactionSourceType.sms,
    category: 'Groceries',
    upiRef: '110935724378',
  );

  testWidgets('Transaction list row does not overflow at 360dp width with very long merchant name', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = InMemoryTransactionRepository();
    await repo.insert(longNameTx);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransactionsView(
            repository: repo,
            onTransactionChanged: () {},
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(longNameTx.merchant), findsOneWidget);
    expect(find.text('-₹14,905.00'), findsOneWidget);
  });

  testWidgets('HomeView Recent Activity row does not overflow at 360dp width with very long merchant name', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = InMemoryTransactionRepository();
    await repo.insert(longNameTx);
    final analyticsRepo = InMemoryAnalyticsRepository(transactionRepository: repo);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeView(
            repository: repo,
            analyticsRepository: analyticsRepo,
            hasSmsPermission: true,
            onPermissionRequested: () {},
            onBackfillRequested: () {},
            onSeedRequested: () {},
            onDaySelected: (_) {},
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(longNameTx.merchant), findsOneWidget);
    expect(find.text('-₹14,905.00'), findsOneWidget);
  });

  testWidgets('TransactionsView row with transfer badge and category does not overflow at 360dp', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = InMemoryTransactionRepository();
    await repo.insert(Transaction(
      id: 2,
      amount: 5000000,
      direction: TransactionDirection.debit,
      merchant: 'Credit Card Bill Payment to HDFC Bank',
      accountHint: 'XX1234',
      timestamp: DateTime(2026, 10, 20, 11, 45),
      rawText: 'Paid Rs 50,000 to Credit Card',
      sourceType: TransactionSourceType.sms,
      category: 'Entertainment',
      kind: TransactionKind.transfer,
      upiRef: '429811223344',
    ));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransactionsView(
            repository: repo,
            onTransactionChanged: () {},
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('TRANSFER'), findsOneWidget);
  });

  testWidgets('SpendSummaryCard does not overflow at 360dp width with large numbers', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const totals = AnalyticsTotals(
      spent: 98765432100, // ₹98,76,54,321.00
      received: 87654321000, // ₹87,65,43,210.00
      net: -11111111100, // -₹11,11,11,111.00
      txnCount: 99999,
    );

    const comparison = PeriodComparison(
      currentSpent: 98765432100,
      previousSpent: 50000000000,
      delta: 48765432100,
      percentageChange: 97.5,
      isIncrease: true,
      isCovered: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SpendSummaryCard(
            totals: totals,
            comparison: comparison,
            includeTransfers: false,
            onToggleTransfers: (_) {},
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Include self-transfers'), findsOneWidget);
    expect(find.text('99999'), findsOneWidget);
  });
}
