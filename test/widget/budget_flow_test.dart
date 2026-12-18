import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_theme.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_notification_channel.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/budget/domain/budget_models.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_screen.dart';
import 'package:rautrex_test/features/home/presentation/widgets/budget_card.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/presentation/screens/profile_screen.dart';

import '../helpers/mock_sms_channel.dart';

void main() {
  setUp(() => setupMockPlatformChannels(
        smsGranted: true,
        notificationGranted: true,
        notificationListenerEnabled: true,
      ));
  tearDown(tearDownMockPlatformChannels);

  testWidgets(
      'BudgetCard renders none, ok, warning, and exceeded states cleanly at 320dp in light and dark themes',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final start = DateTime(2026, 12, 1);
    final end = DateTime(2027, 1, 1);

    final states = [
      BudgetStatus(
        budget: null,
        spent: 0,
        remaining: 0,
        percent: 0,
        periodStart: start,
        periodEnd: end,
        state: BudgetHealthState.none,
        daysLeft: 20,
      ),
      BudgetStatus(
        budget: 1000000,
        spent: 320000,
        remaining: 680000,
        percent: 32.0,
        periodStart: start,
        periodEnd: end,
        state: BudgetHealthState.ok,
        daysLeft: 20,
        dailyAllowancePaise: 34000,
      ),
      BudgetStatus(
        budget: 15000000,
        spent: 12500000,
        remaining: 2500000,
        percent: 83.3,
        periodStart: start,
        periodEnd: end,
        state: BudgetHealthState.warning,
        daysLeft: 10,
        dailyAllowancePaise: 250000,
      ),
      BudgetStatus(
        budget: 1000000,
        spent: 1045000,
        remaining: 0,
        percent: 104.5,
        periodStart: start,
        periodEnd: end,
        state: BudgetHealthState.exceeded,
        daysLeft: 5,
        dailyAllowancePaise: 0,
      ),
    ];

    for (final brightness in [Brightness.light, Brightness.dark]) {
      final themeMode =
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light;

      for (final status in states) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('${brightness.name}_${status.state.name}'),
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeMode,
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: BudgetCard(
                    status: status,
                    onEditBudget: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final cardContext = tester.element(find.byType(BudgetCard));
        expect(Theme.of(cardContext).brightness, brightness);
        final cardColors = cardContext.colors;

        if (status.state == BudgetHealthState.none) {
          expect(find.byKey(const Key('budget_set_button')), findsOneWidget);
        } else {
          if (status.budget == 15000000) {
            expect(find.text('₹1,25,000 of ₹1,50,000'), findsOneWidget);
          }
          final indicator = tester.widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          );
          final expectedColor = switch (status.state) {
            BudgetHealthState.ok => cardColors.accent,
            BudgetHealthState.warning => cardColors.warning,
            BudgetHealthState.exceeded => cardColors.debit,
            BudgetHealthState.none => cardColors.accent,
          };
          expect(
            (indicator.valueColor as AlwaysStoppedAnimation<Color>).value,
            expectedColor,
          );
        }
      }
    }
  });

  testWidgets('HomeScreen supports setting, editing, and removing monthly budget',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final txRepo = InMemoryTransactionRepository();
    await txRepo.insert(Transaction(
      amount: 320000, // ₹3,200
      direction: TransactionDirection.debit,
      merchant: 'Swiggy',
      timestamp: DateTime.now(),
      rawText: 'Paid Rs 3200',
      sourceType: TransactionSourceType.sms,
      upiRef: '999900001111',
    ));

    final profileRepo = InMemoryProfileRepository();
    final budgetRepo = InMemoryBudgetRepository(
      transactionRepository: txRepo,
      profileRepository: profileRepo,
      notificationChannel: const BudgetNotificationChannel(enabled: false),
    );
    addTearDown(budgetRepo.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: txRepo,
          profileRepository: profileRepo,
          appLockService: InMemoryAppLockService(),
          budgetRepository: budgetRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Initially no budget set
    expect(find.byKey(const Key('home_budget_card_empty')), findsOneWidget);

    // Tap Set budget -> enter ₹10,000 -> choose 90% -> Save
    await tester.tap(find.byKey(const Key('budget_set_button')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('budget_amount_input')),
      '10000',
    );
    await tester.tap(find.text('90%'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('budget_save_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home_budget_card')), findsOneWidget);
    expect(find.text('₹3,200 of ₹10,000'), findsOneWidget);
    expect(find.textContaining('₹6,800 left'), findsOneWidget);

    // Edit -> Remove budget
    await tester.tap(find.byKey(const Key('budget_edit_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('budget_remove_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home_budget_card_empty')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ProfileScreen exposes Monthly budget entry and updates value on save',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final txRepo = InMemoryTransactionRepository();
    final profileRepo = InMemoryProfileRepository();
    final budgetRepo = InMemoryBudgetRepository(
      transactionRepository: txRepo,
      profileRepository: profileRepo,
      notificationChannel: const BudgetNotificationChannel(enabled: false),
    );
    addTearDown(budgetRepo.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(
          repository: txRepo,
          profileRepository: profileRepo,
          appLockService: InMemoryAppLockService(),
          budgetRepository: budgetRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open Profile
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();

    final budgetRow = find.byKey(const Key('profile_monthly_budget_row'));
    await tester.scrollUntilVisible(
      budgetRow,
      200,
      scrollable: find.descendant(
        of: find.byType(ProfileScreen),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(budgetRow);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('budget_amount_input')),
      '15000',
    );
    await tester.tap(find.byKey(const Key('budget_save_button')));
    await tester.pumpAndSettle();

    expect(find.text('₹15,000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
