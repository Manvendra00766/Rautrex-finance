import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_theme.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/analytics_repository.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_screen.dart';
import 'package:rautrex_test/features/home/presentation/widgets/spend_summary_card.dart';
import 'package:rautrex_test/features/insights/presentation/screens/insights_view.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/transactions/presentation/screens/transactions_view.dart';

import '../helpers/mock_sms_channel.dart';

class _TestSmsService extends SmsService {
  @override
  Future<SmsPermissionStatus> checkPermissions() async {
    return const SmsPermissionStatus(
      granted: true,
      readGranted: true,
      receiveGranted: true,
      permanentlyDenied: false,
    );
  }
}

class _TestNotificationService extends NotificationService {
  _TestNotificationService() : super(bindChannel: false);

  @override
  Future<bool> isNotificationListenerEnabled() async => true;

  @override
  Future<bool> getCaptureEnabled() async => true;

  @override
  Future<void> syncCaptureSettingToNative() async {}
}

void main() {
  setUp(() => setupMockPlatformChannels(
        smsGranted: true,
        notificationListenerEnabled: true,
      ));
  tearDown(tearDownMockPlatformChannels);

  test('AppTheme tokens expose off-white light, charcoal dark, and stable category palette', () {
    final light = AppTheme.lightTheme;
    final dark = AppTheme.darkTheme;

    expect(light.scaffoldBackgroundColor, AppColors.lightBackground);
    expect(dark.scaffoldBackgroundColor, AppColors.darkBackground);
    expect(light.textTheme.bodyMedium?.fontFamily, 'Inter');
    expect(dark.textTheme.bodyMedium?.fontFamily, 'Inter');

    final lightExt = light.extension<RautrexColors>()!;
    expect(lightExt.debit, AppColors.lightDebit);
    expect(lightExt.credit, AppColors.lightCredit);
    expect(lightExt.transfer, AppColors.lightTransfer);
    expect(
      lightExt.colorForCategory('Food'),
      lightExt.colorForCategory('Food'),
    );
    expect(lightExt.colorForCategory('Transfers'), lightExt.transfer);
  });

  testWidgets(
    'Home, Transactions, and Insights render at 360x640 with 1.3x text scale without overflow',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = InMemoryTransactionRepository();
      final analytics = InMemoryAnalyticsRepository(transactionRepository: repo);

      await repo.insert(
        Transaction(
          amount: 8900,
          direction: TransactionDirection.debit,
          merchant: 'anamika.store@okicici',
          timestamp: DateTime(2026, 12, 6, 11, 32),
          rawText:
              'Sent Rs.89.00 From HDFC Bank A/c *1234 To anamika.store@okicici On 06/12/26 Ref 634023586564',
          sourceType: TransactionSourceType.sms,
          category: 'Groceries',
          upiRef: '634023586564',
        ),
      );
      await repo.insert(
        Transaction(
          amount: 250000,
          direction: TransactionDirection.credit,
          merchant: 'Acme Corp',
          timestamp: DateTime(2026, 12, 5, 9, 15),
          rawText: 'Credited Rs 2500.00 Ref 634099887766',
          sourceType: TransactionSourceType.sms,
          category: 'Other',
          upiRef: '634099887766',
        ),
      );
      await repo.insert(
        Transaction(
          amount: 50000,
          direction: TransactionDirection.debit,
          merchant: 'Self Transfer',
          timestamp: DateTime(2026, 12, 4, 15, 0),
          rawText: 'Transfer to own a/c',
          sourceType: TransactionSourceType.sms,
          category: 'Transfers',
          kind: TransactionKind.transfer,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: HomeScreen(
              repository: repo,
              analyticsRepository: analytics,
              smsService: _TestSmsService(),
              notificationService: _TestNotificationService(),
              profileRepository: InMemoryProfileRepository(),
              appLockService: InMemoryAppLockService(),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('UPI · anamika.store@okicici'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('UPI · anamika.store@okicici'), findsOneWidget);

      // Switch to Transactions tab
      await tester.tap(find.text('Transactions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
      expect(find.byType(TransactionsView), findsOneWidget);
      expect(find.text('TRANSFER'), findsOneWidget);

      // Switch to Insights tab
      await tester.tap(find.text('Insights'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
      expect(find.byType(InsightsView), findsOneWidget);
    },
  );

  double contrastRatio(Color a, Color b) {
    final l1 = a.computeLuminance();
    final l2 = b.computeLuminance();
    return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
  }

  void verifyAllFilterChipContrasts(WidgetTester tester, {required bool isDark}) {
    final chips = tester.widgetList<FilterChip>(find.byType(FilterChip)).toList();
    expect(chips, isNotEmpty);

    var selectedCount = 0;
    var unselectedCount = 0;

    for (final chip in chips) {
      final chipFinder = find.byWidget(chip);
      final chipStates = chip.selected ? {WidgetState.selected} : <WidgetState>{};
      final bgColor = chip.color?.resolve(chipStates) ??
          (chip.selected ? chip.selectedColor : chip.backgroundColor);

      final renderParagraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: chipFinder, matching: find.byType(Text)),
      );
      final fgColor = renderParagraph.text.style?.color;

      expect(bgColor, isNotNull, reason: 'Chip background must resolve cleanly');
      expect(fgColor, isNotNull, reason: 'Chip label must resolve a color');
      expect(
        fgColor,
        isNot(equals(bgColor)),
        reason: 'Chip label color must not match background (dark=$isDark)',
      );
      expect(
        contrastRatio(fgColor!, bgColor!),
        greaterThanOrEqualTo(4.5),
        reason: 'Chip label contrast must satisfy WCAG AA >= 4.5 (dark=$isDark)',
      );

      if (chip.selected) {
        selectedCount++;
      } else {
        unselectedCount++;
      }
    }

    expect(selectedCount, greaterThanOrEqualTo(1));
    expect(unselectedCount, greaterThanOrEqualTo(1));
  }

  for (final isDark in [false, true]) {
    testWidgets(
      'Period selector and Transactions filter chips maintain >= 4.5 contrast in ${isDark ? "dark" : "light"} theme',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = InMemoryTransactionRepository();
        final analytics = InMemoryAnalyticsRepository(transactionRepository: repo);
        await repo.insert(
          Transaction(
            amount: 12000,
            direction: TransactionDirection.debit,
            merchant: 'Swiggy',
            timestamp: DateTime(2026, 12, 6, 10, 0),
            rawText: 'Debited Rs 120 to Swiggy Ref 634011223344',
            sourceType: TransactionSourceType.sms,
            category: 'Food',
            upiRef: '634011223344',
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: isDark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: HomeScreen(
              repository: repo,
              analyticsRepository: analytics,
              smsService: _TestSmsService(),
              notificationService: _TestNotificationService(),
              profileRepository: InMemoryProfileRepository(),
              appLockService: InMemoryAppLockService(),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 350));

        // Verify Home period selector chips (7D, 15D, 30D, etc.)
        verifyAllFilterChipContrasts(tester, isDark: isDark);

        // Switch to Transactions tab and verify All/Debits/Credits/Transfers/Category chips
        await tester.tap(find.text('Transactions'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        verifyAllFilterChipContrasts(tester, isDark: isDark);
      },
    );
  }

  testWidgets(
    'SpendSummaryCard shows full Debit and Credit split without ellipsis at 360px width and 1.3x scale',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: SpendSummaryCard(
                  totals: const AnalyticsTotals(
                    spent: 12345678,
                    received: 9876543,
                    net: -2469135,
                    txnCount: 42,
                  ),
                  comparison: const PeriodComparison(
                    currentSpent: 12345678,
                    previousSpent: 8000000,
                    delta: 4345678,
                    percentageChange: 54,
                    isIncrease: true,
                    isCovered: true,
                  ),
                  includeTransfers: false,
                  onToggleTransfers: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(tester.takeException(), isNull);

      final debitFinder = find.text('Debit ₹1,23,456.78');
      final creditFinder = find.text('Credit ₹98,765.43');
      expect(debitFinder, findsOneWidget);
      expect(creditFinder, findsOneWidget);

      final debitRender = tester.renderObject<RenderParagraph>(debitFinder);
      final creditRender = tester.renderObject<RenderParagraph>(creditFinder);
      expect(debitRender.didExceedMaxLines, isFalse);
      expect(creditRender.didExceedMaxLines, isFalse);
    },
  );
}
