import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/app.dart';
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_view.dart';

import 'helpers/mock_sms_channel.dart';

void main() {
  setUp(setupMockPlatformChannels);
  tearDown(tearDownMockPlatformChannels);

  testWidgets('Rautrex home screen smoke test - empty state and seed action', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = InMemoryTransactionRepository();

    // 1. Initial empty state
    await tester.pumpWidget(RautrexApp(repository: repo));
    await tester.pumpAndSettle();

    expect(find.text(AppConstants.appName), findsOneWidget);
    expect(find.text(AppConstants.emptyTransactionsTitle), findsOneWidget);
    expect(find.text('Seed Sample Transactions'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Seed Sample Transactions'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(HomeView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();

    // 2. Tap Seed Sample Transactions button
    await tester.tap(find.text('Seed Sample Transactions'));
    await tester.pumpAndSettle();

    // Scroll to make sure lazy list items are built in the test viewport
    await tester.scrollUntilVisible(
      find.text('Swiggy'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(HomeView),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    // 3. Verify transactions list is rendered with seeded items
    expect(find.text('Swiggy'), findsOneWidget);
    expect(find.text('-₹450.00'), findsOneWidget);
    expect(find.text('Acme Corp Salary'), findsOneWidget);
    expect(find.text('+₹25,000.00'), findsOneWidget);
    expect(find.text('UPI: 429811223344'), findsOneWidget);
    expect(find.text(AppConstants.emptyTransactionsTitle), findsNothing);
  });
}
