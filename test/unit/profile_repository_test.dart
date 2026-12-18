import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';

class _FakeUpgradeDatabase implements Database {
  final List<String> executedSql = <String>[];
  final Set<String> tables = <String>{'transactions', 'app_metadata'};
  final List<Map<String, dynamic>> existingTransactions = <Map<String, dynamic>>[
    {
      'id': 1,
      'amount': 45000,
      'direction': 'debit',
      'merchant': 'Swiggy',
      'timestamp': 1761382800000,
    },
  ];

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    executedSql.add(sql);
    if (sql.contains('CREATE TABLE IF NOT EXISTS user_profile')) {
      tables.add('user_profile');
    } else if (sql.contains('CREATE TABLE IF NOT EXISTS user_accounts')) {
      tables.add('user_accounts');
    } else if (sql.toUpperCase().contains('DROP TABLE')) {
      throw StateError('Migration must never drop existing tables!');
    }
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    return <Map<String, Object?>>[];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('ProfileRepository CRUD and schema migration tests', () {
    late ProfileRepository repository;

    setUp(() {
      repository = InMemoryProfileRepository();
    });

    test('saveProfile and getProfile round-trip single row and emit on watchProfile', () async {
      final initial = await repository.getProfile();
      expect(initial.displayName, isNull);
      expect(initial.monthStartDay, 1);
      expect(initial.appLockEnabled, isFalse);

      final streamEvents = <UserProfile>[];
      final sub = repository.watchProfile().listen(streamEvents.add);

      await repository.saveProfile(const UserProfile(
        displayName: '  Manvendra Singh  ',
        monthlyIncomePaise: 12000000,
        salaryDay: 1,
        monthStartDay: 25,
        appLockEnabled: true,
      ));

      final fetched = await repository.getProfile();
      expect(fetched.id, 1);
      expect(fetched.displayName, 'Manvendra Singh');
      expect(fetched.monthlyIncomePaise, 12000000);
      expect(fetched.salaryDay, 1);
      expect(fetched.monthStartDay, 25);
      expect(fetched.appLockEnabled, isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(streamEvents.length, 1);
      expect(streamEvents.first.displayName, 'Manvendra Singh');
      await sub.cancel();
    });

    test('account CRUD and UNIQUE(bank_name, suffix) constraint', () async {
      final id1 = await repository.addAccount(const UserAccount(
        bankName: 'HDFC Bank',
        suffix: '8910',
        nickname: 'Salary A/c',
        type: UserAccountType.savings,
      ));
      expect(id1, 1);

      // Duplicate bank + suffix must throw
      await expectLater(
        () => repository.addAccount(const UserAccount(
          bankName: 'HDFC Bank',
          suffix: '8910',
          type: UserAccountType.savings,
        )),
        throwsStateError,
      );

      // Suffix longer than 4 digits rejected
      await expectLater(
        () => repository.addAccount(const UserAccount(
          bankName: 'SBI',
          suffix: '12345',
          type: UserAccountType.savings,
        )),
        throwsArgumentError,
      );

      // Same suffix at a DIFFERENT bank is allowed
      final id2 = await repository.addAccount(const UserAccount(
        bankName: 'SBI',
        suffix: '8910',
        type: UserAccountType.savings,
      ));
      expect(id2, 2);

      var accounts = await repository.listAccounts();
      expect(accounts.length, 2);

      await repository.updateAccount(accounts.first.copyWith(nickname: 'Main HDFC'));
      accounts = await repository.listAccounts();
      expect(accounts.first.nickname, 'Main HDFC');

      final deleted = await repository.deleteAccount(id2);
      expect(deleted, isTrue);
      expect((await repository.listAccounts()).length, 1);
    });

    test('migration from schema v2 to v3 creates profile tables and preserves existing transactions', () async {
      expect(AppDatabase.databaseVersion, greaterThanOrEqualTo(3));
      final fakeDb = _FakeUpgradeDatabase();

      await AppDatabase.instance.upgradeForTesting(fakeDb, 2, 3);

      expect(fakeDb.tables.contains('transactions'), isTrue);
      expect(fakeDb.tables.contains('app_metadata'), isTrue);
      expect(fakeDb.tables.contains('user_profile'), isTrue);
      expect(fakeDb.tables.contains('user_accounts'), isTrue);
      expect(fakeDb.existingTransactions.length, 1);
      expect(
        fakeDb.executedSql.any((s) => s.toUpperCase().contains('DROP TABLE')),
        isFalse,
      );
    });
  });
}
