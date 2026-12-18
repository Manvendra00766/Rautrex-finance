import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/permissions_status_screen.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';
import 'package:rautrex_test/features/profile/presentation/screens/accounts_screen.dart';
import 'package:rautrex_test/features/profile/presentation/screens/profile_screen.dart';
import 'package:rautrex_test/features/transactions/presentation/screens/transactions_view.dart';

import '../helpers/mock_sms_channel.dart';

class _FakeSmsService extends SmsService {
  @override
  Future<SmsPermissionStatus> checkPermissions() async {
    return const SmsPermissionStatus(
      granted: false,
      readGranted: true,
      receiveGranted: false,
      permanentlyDenied: false,
    );
  }

  @override
  Future<NotificationPermissionStatus> checkNotificationPermission() async {
    return const NotificationPermissionStatus(
      granted: false,
      permanentlyDenied: false,
    );
  }
}

void main() {
  setUp(setupMockPlatformChannels);
  tearDown(tearDownMockPlatformChannels);

  testWidgets('ProfileScreen renders cleanly at 360dp width without overflow', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final profileRepo = InMemoryProfileRepository(
      initialProfile: const UserProfile(
        displayName: 'Manvendra Singh Rautela',
        monthlyIncomePaise: 15000000,
        salaryDay: 1,
        monthStartDay: 25,
      ),
      initialAccounts: const [
        UserAccount(
          id: 1,
          bankName: 'HDFC Bank',
          suffix: '8910',
          nickname: 'HDFC Primary Salary Account',
          type: UserAccountType.savings,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ProfileScreen(
          profileRepository: profileRepo,
          transactionRepository: InMemoryTransactionRepository(),
          smsService: _FakeSmsService(),
          appLockService: InMemoryAppLockService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Manvendra Singh Rautela'), findsOneWidget);
    expect(find.text('MR'), findsOneWidget);
    expect(find.text('Money'), findsOneWidget);
    expect(find.text('My accounts'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Permissions & data sources'), findsOneWidget);
  });

  testWidgets('AccountsScreen renders empty explanation and account list cleanly at 360dp', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final emptyRepo = InMemoryProfileRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: AccountsScreen(profileRepository: emptyRepo),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.text('Add your accounts so Rautrex can recognise transfers between them.'),
      findsOneWidget,
    );

    final populatedRepo = InMemoryProfileRepository(
      initialAccounts: const [
        UserAccount(
          id: 1,
          bankName: 'Kotak Mahindra Bank',
          suffix: '4321',
          nickname: 'Very Long Household Expenses Wallet Account',
          type: UserAccountType.savings,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AccountsScreen(profileRepository: populatedRepo),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Very Long Household Expenses Wallet Account'), findsOneWidget);
  });

  testWidgets('PermissionsStatusScreen renders cleanly at 360dp with Coming soon chip', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: PermissionsStatusScreen(
          smsService: _FakeSmsService(),
          repository: InMemoryTransactionRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('SMS read (READ_SMS)'), findsOneWidget);
    expect(find.text('Granted'), findsOneWidget);
    expect(find.text('SMS receive (RECEIVE_SMS)'), findsOneWidget);
    expect(find.text('Notification access'), findsOneWidget);
    expect(find.text('Coming soon'), findsOneWidget);
    expect(find.text('Notifications (Android 13+)'), findsOneWidget);
    expect(find.text('Fix'), findsNWidgets(2));
  });

  testWidgets('Transaction row with matched account chip, category, transfer badge, and long merchant does not overflow at 360dp', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final txRepo = InMemoryTransactionRepository();
    const account = UserAccount(
      id: 1,
      bankName: 'HDFC Bank',
      suffix: '8910',
      nickname: 'HDFC Primary Salary Account',
      type: UserAccountType.savings,
    );

    await txRepo.insert(Transaction(
      id: 1,
      amount: 1490500,
      direction: TransactionDirection.debit,
      merchant: 'THIS IS AN EXTRAORDINARILY LONG MERCHANT NAME FOR SELF TRANSFER CHECKING AT 360DP',
      accountHint: 'XX8910',
      timestamp: DateTime(2026, 11, 10, 14, 30),
      rawText: 'HDFC Bank: Rs 14905.00 debited from A/c XX8910',
      sourceType: TransactionSourceType.sms,
      category: 'Entertainment',
      kind: TransactionKind.transfer,
      upiRef: '110935724378',
    ));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransactionsView(
            repository: txRepo,
            userAccounts: const [account],
            onTransactionChanged: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('HDFC Primary Salary Account'), findsOneWidget);
    expect(find.text('TRANSFER'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Card),
        matching: find.text('Entertainment'),
      ),
      findsOneWidget,
    );
  });
}
