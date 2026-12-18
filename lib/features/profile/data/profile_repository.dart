import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';
import 'package:rautrex_test/features/profile/domain/profile_validators.dart';

abstract class ProfileRepository {
  Future<UserProfile> getProfile();
  Future<void> saveProfile(UserProfile profile);
  Stream<UserProfile> watchProfile();

  Future<List<UserAccount>> listAccounts();
  Stream<List<UserAccount>> watchAccounts();
  Future<int> addAccount(UserAccount account);
  Future<int> updateAccount(UserAccount account);
  Future<bool> deleteAccount(int id);
  Future<void> resetAfterWipe();
}

class SqliteProfileRepository implements ProfileRepository {
  final AppDatabase _dbProvider;
  final StreamController<UserProfile> _profileController =
      StreamController<UserProfile>.broadcast();
  final StreamController<List<UserAccount>> _accountsController =
      StreamController<List<UserAccount>>.broadcast();

  SqliteProfileRepository({AppDatabase? dbProvider})
      : _dbProvider = dbProvider ?? AppDatabase.instance;

  @override
  Future<UserProfile> getProfile() async {
    final db = await _dbProvider.database;
    final rows = await db.query(
      AppDatabase.tableUserProfile,
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (rows.isEmpty) {
      return UserProfile.empty;
    }
    return UserProfile.fromMap(rows.first);
  }

  @override
  Future<void> saveProfile(UserProfile profile) async {
    final sanitizedName = ProfileValidators.normalizeName(profile.displayName);
    final salaryErr = ProfileValidators.validateSalaryDay(profile.salaryDay);
    if (salaryErr != null) {
      throw ArgumentError(salaryErr);
    }
    final monthStartErr =
        ProfileValidators.validateMonthStartDay(profile.monthStartDay);
    if (monthStartErr != null) {
      throw ArgumentError(monthStartErr);
    }

    final normalized = profile.copyWith(
      id: 1,
      displayName: sanitizedName,
      updatedAt: DateTime.now(),
    );

    final db = await _dbProvider.database;
    await db.insert(
      AppDatabase.tableUserProfile,
      normalized.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _profileController.add(normalized);
  }

  @override
  Stream<UserProfile> watchProfile() => _profileController.stream;

  @override
  Future<List<UserAccount>> listAccounts() async {
    final db = await _dbProvider.database;
    final rows = await db.query(
      AppDatabase.tableUserAccounts,
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(UserAccount.fromMap).toList();
  }

  @override
  Stream<List<UserAccount>> watchAccounts() => _accountsController.stream;

  @override
  Future<int> addAccount(UserAccount account) async {
    final normalizedSuffix = ProfileValidators.normalizeSuffix(account.suffix);
    final bankErr = ProfileValidators.validateBankName(account.bankName);
    if (bankErr != null) {
      throw ArgumentError(bankErr);
    }

    final toInsert = account.copyWith(
      bankName: account.bankName.trim(),
      suffix: normalizedSuffix,
      createdAt: account.createdAt ?? DateTime.now(),
    );

    final db = await _dbProvider.database;
    final id = await db.insert(
      AppDatabase.tableUserAccounts,
      toInsert.toMap()..remove('id'),
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
    _accountsController.add(await listAccounts());
    return id;
  }

  @override
  Future<int> updateAccount(UserAccount account) async {
    if (account.id == null) {
      throw ArgumentError('Account id is required for update');
    }
    final normalizedSuffix = ProfileValidators.normalizeSuffix(account.suffix);
    final bankErr = ProfileValidators.validateBankName(account.bankName);
    if (bankErr != null) {
      throw ArgumentError(bankErr);
    }

    final toUpdate = account.copyWith(
      bankName: account.bankName.trim(),
      suffix: normalizedSuffix,
    );

    final db = await _dbProvider.database;
    final updated = await db.update(
      AppDatabase.tableUserAccounts,
      toUpdate.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [account.id],
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
    _accountsController.add(await listAccounts());
    return updated;
  }

  @override
  Future<bool> deleteAccount(int id) async {
    final db = await _dbProvider.database;
    final count = await db.delete(
      AppDatabase.tableUserAccounts,
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count > 0) {
      _accountsController.add(await listAccounts());
      return true;
    }
    return false;
  }

  @override
  Future<void> resetAfterWipe() async {
    _profileController.add(UserProfile.empty);
    _accountsController.add(const <UserAccount>[]);
  }
}

/// In-memory implementation of [ProfileRepository] enforcing identical
/// validation and uniqueness guarantees for unit and widget tests.
class InMemoryProfileRepository implements ProfileRepository {
  UserProfile _profile = UserProfile.empty;
  final List<UserAccount> _accounts = <UserAccount>[];
  int _nextAccountId = 1;

  final StreamController<UserProfile> _profileController =
      StreamController<UserProfile>.broadcast();
  final StreamController<List<UserAccount>> _accountsController =
      StreamController<List<UserAccount>>.broadcast();

  InMemoryProfileRepository({
    UserProfile? initialProfile,
    List<UserAccount>? initialAccounts,
  }) {
    if (initialProfile != null) {
      _profile = initialProfile;
    }
    if (initialAccounts != null) {
      for (final acct in initialAccounts) {
        _accounts.add(
          acct.id != null ? acct : acct.copyWith(id: _nextAccountId++),
        );
        if (acct.id != null && acct.id! >= _nextAccountId) {
          _nextAccountId = acct.id! + 1;
        }
      }
    }
  }

  @override
  Future<UserProfile> getProfile() async => _profile;

  @override
  Future<void> saveProfile(UserProfile profile) async {
    final sanitizedName = ProfileValidators.normalizeName(profile.displayName);
    final salaryErr = ProfileValidators.validateSalaryDay(profile.salaryDay);
    if (salaryErr != null) {
      throw ArgumentError(salaryErr);
    }
    final monthStartErr =
        ProfileValidators.validateMonthStartDay(profile.monthStartDay);
    if (monthStartErr != null) {
      throw ArgumentError(monthStartErr);
    }

    _profile = profile.copyWith(
      id: 1,
      displayName: sanitizedName,
      updatedAt: DateTime.now(),
    );
    _profileController.add(_profile);
  }

  @override
  Stream<UserProfile> watchProfile() => _profileController.stream;

  @override
  Future<List<UserAccount>> listAccounts() async =>
      List<UserAccount>.unmodifiable(_accounts);

  @override
  Stream<List<UserAccount>> watchAccounts() => _accountsController.stream;

  @override
  Future<int> addAccount(UserAccount account) async {
    final normalizedSuffix = ProfileValidators.normalizeSuffix(account.suffix);
    final bankErr = ProfileValidators.validateBankName(account.bankName);
    if (bankErr != null) {
      throw ArgumentError(bankErr);
    }

    final bankName = account.bankName.trim();
    final duplicateExists = _accounts.any((a) =>
        a.bankName.toLowerCase() == bankName.toLowerCase() &&
        a.suffix == normalizedSuffix);
    if (duplicateExists) {
      throw StateError(
        'UNIQUE constraint failed: user_accounts.bank_name, user_accounts.suffix',
      );
    }

    final id = _nextAccountId++;
    _accounts.add(
      account.copyWith(
        id: id,
        bankName: bankName,
        suffix: normalizedSuffix,
        nickname: account.nickname?.trim().isEmpty == true
            ? null
            : account.nickname?.trim(),
        createdAt: account.createdAt ?? DateTime.now(),
      ),
    );
    _accountsController.add(List<UserAccount>.unmodifiable(_accounts));
    return id;
  }

  @override
  Future<int> updateAccount(UserAccount account) async {
    if (account.id == null) {
      throw ArgumentError('Account id is required for update');
    }
    final normalizedSuffix = ProfileValidators.normalizeSuffix(account.suffix);
    final bankErr = ProfileValidators.validateBankName(account.bankName);
    if (bankErr != null) {
      throw ArgumentError(bankErr);
    }

    final bankName = account.bankName.trim();
    final duplicateExists = _accounts.any((a) =>
        a.id != account.id &&
        a.bankName.toLowerCase() == bankName.toLowerCase() &&
        a.suffix == normalizedSuffix);
    if (duplicateExists) {
      throw StateError(
        'UNIQUE constraint failed: user_accounts.bank_name, user_accounts.suffix',
      );
    }

    final idx = _accounts.indexWhere((a) => a.id == account.id);
    if (idx == -1) return 0;

    _accounts[idx] = account.copyWith(
      bankName: bankName,
      suffix: normalizedSuffix,
      nickname: account.nickname?.trim().isEmpty == true
          ? null
          : account.nickname?.trim(),
    );
    _accountsController.add(List<UserAccount>.unmodifiable(_accounts));
    return 1;
  }

  @override
  Future<bool> deleteAccount(int id) async {
    final before = _accounts.length;
    _accounts.removeWhere((a) => a.id == id);
    if (_accounts.length < before) {
      _accountsController.add(List<UserAccount>.unmodifiable(_accounts));
      return true;
    }
    return false;
  }

  @override
  Future<void> resetAfterWipe() async {
    _profile = UserProfile.empty;
    _accounts.clear();
    _nextAccountId = 1;
    _profileController.add(UserProfile.empty);
    _accountsController.add(const <UserAccount>[]);
  }
}
