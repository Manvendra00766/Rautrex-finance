import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/transactions/presentation/widgets/transaction_detail_sheet.dart';

void main() {
  testWidgets(
    'TransactionDetailSheet displays VPA as UPI · <vpa> and lets user rename payee & category into merchant_alias',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = InMemoryTransactionRepository();
      final id1 = await repo.insert(
        Transaction(
          amount: 100,
          direction: TransactionDirection.debit,
          merchant: 'anamika.store@okicici',
          timestamp: DateTime(2026, 12, 6, 11, 30),
          rawText:
              'Sent Rs.1.00 From HDFC Bank A/c *1234 To anamika.store@okicici On 06/12/26 Ref 634011223344',
          sourceType: TransactionSourceType.sms,
          category: 'Other',
          upiRef: '634011223344',
        ),
      );
      await repo.insert(
        Transaction(
          amount: 200,
          direction: TransactionDirection.debit,
          merchant: 'anamika.store@okicici',
          timestamp: DateTime(2026, 12, 6, 12, 30),
          rawText:
              'Sent Rs.2.00 From HDFC Bank A/c *1234 To anamika.store@okicici On 06/12/26 Ref 634011223345',
          sourceType: TransactionSourceType.sms,
          category: 'Other',
          upiRef: '634011223345',
        ),
      );

      final firstTx = (await repo.getById(id1!))!;
      var updatedCallbackCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransactionDetailSheet(
              transaction: firstTx,
              repository: repo,
              onUpdated: () => updatedCallbackCount++,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('UPI · anamika.store@okicici'), findsOneWidget);

      await tester.tap(find.text('Edit Payee & Category'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Edit Payee & VPA Alias'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Anamika Store');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Groceries').last);
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(updatedCallbackCount, 1);
      expect(find.text('Anamika Store'), findsOneWidget);

      final alias = await repo.getMerchantAlias('anamika.store@okicici');
      expect(alias, isNotNull);
      expect(alias!.displayName, 'Anamika Store');
      expect(alias.category, 'Groceries');

      final all = await repo.getAll();
      expect(all.every((t) => t.merchant == 'Anamika Store'), isTrue);
      expect(all.every((t) => t.category == 'Groceries'), isTrue);
    },
  );
}
