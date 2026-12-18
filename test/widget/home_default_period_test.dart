import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/theme/app_theme.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_view.dart';

void main() {
  testWidgets(
    'HomeView defaults to Today on every launch, loads today range, and does not persist selection',
    (WidgetTester tester) async {
      final repo = InMemoryTransactionRepository();
      final analytics = InMemoryAnalyticsRepository(transactionRepository: repo);

      final now = DateTime.now();
      final todayNoon = DateTime(now.year, now.month, now.day, 12, 0);
      final fiveDaysAgo = todayNoon.subtract(const Duration(days: 5));

      await repo.insert(
        Transaction(
          amount: 15000, // ₹150.00 today
          direction: TransactionDirection.debit,
          merchant: 'Coffee Shop',
          timestamp: todayNoon,
          rawText: 'Debited Rs 150 to Coffee Shop Ref 634011112222',
          sourceType: TransactionSourceType.sms,
          category: 'Food',
          upiRef: '634011112222',
        ),
      );
      await repo.insert(
        Transaction(
          amount: 90000, // ₹900.00 5 days ago
          direction: TransactionDirection.debit,
          merchant: 'Grocery Mart',
          timestamp: fiveDaysAgo,
          rawText: 'Debited Rs 900 to Grocery Mart Ref 634033334444',
          sourceType: TransactionSourceType.sms,
          category: 'Groceries',
          upiRef: '634033334444',
        ),
      );

      Widget buildHome() {
        return MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: HomeView(
              repository: repo,
              analyticsRepository: analytics,
              hasSmsPermission: true,
              onDaySelected: (_) {},
              onSeedRequested: () {},
              onBackfillRequested: () {},
              onPermissionRequested: () {},
            ),
          ),
        );
      }

      // 1. Initial launch defaults to Today
      await tester.pumpWidget(buildHome());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      FilterChip chipFor(String label) {
        return tester.widget<FilterChip>(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(FilterChip),
          ),
        );
      }

      expect(chipFor('Today').selected, isTrue);
      expect(chipFor('7D').selected, isFalse);
      expect(chipFor('30D').selected, isFalse);
      expect(chipFor('This month').selected, isFalse);
      expect(chipFor('Custom').selected, isFalse);
      expect(find.text('Debit ₹150.00'), findsOneWidget);

      // 2. Selecting 7D loads 7-day range
      await tester.tap(find.text('7D'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(chipFor('Today').selected, isFalse);
      expect(chipFor('7D').selected, isTrue);
      expect(find.text('Debit ₹1,050.00'), findsOneWidget);

      // 3. Fresh launch resets back to Today (not persisted across launches)
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(buildHome());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(chipFor('Today').selected, isTrue);
      expect(chipFor('7D').selected, isFalse);
      expect(find.text('Debit ₹150.00'), findsOneWidget);
    },
  );
}
