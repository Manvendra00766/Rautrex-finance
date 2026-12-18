import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:rautrex_test/data/datasources/app_database.dart';

/// Persists first-launch onboarding completion and the last reached step index
/// so setup can resume mid-flow if Android restarts the app during settings hops.
abstract class OnboardingService {
  static const String keyCompleted = 'onboarding_completed';
  static const String keyLastStep = 'onboarding_last_step';

  Future<bool> isCompleted();
  Future<int> getLastStep();
  Future<void> saveLastStep(int stepIndex);
  Future<void> markCompleted();
  Future<void> resetForRerun();
  Future<void> resetForWipe();
}

class SqliteOnboardingService implements OnboardingService {
  final AppDatabase _dbProvider;

  SqliteOnboardingService({AppDatabase? dbProvider})
      : _dbProvider = dbProvider ?? AppDatabase.instance;

  @override
  Future<bool> isCompleted() async {
    try {
      final db = await _dbProvider.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [OnboardingService.keyCompleted],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      return rows.first['value'] == 'true';
    } catch (_) {
      return false;
    }
  }

  @override
  Future<int> getLastStep() async {
    try {
      final db = await _dbProvider.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [OnboardingService.keyLastStep],
        limit: 1,
      );
      if (rows.isEmpty) return 0;
      return int.tryParse(rows.first['value'] as String? ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<void> saveLastStep(int stepIndex) async {
    try {
      final db = await _dbProvider.database;
      await db.insert(
        AppDatabase.tableMetadata,
        {'key': OnboardingService.keyLastStep, 'value': '$stepIndex'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Non-fatal metadata write failure
    }
  }

  @override
  Future<void> markCompleted() async {
    try {
      final db = await _dbProvider.database;
      await db.insert(
        AppDatabase.tableMetadata,
        {'key': OnboardingService.keyCompleted, 'value': 'true'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Non-fatal metadata write failure
    }
  }

  @override
  Future<void> resetForRerun() async {
    try {
      final db = await _dbProvider.database;
      await db.insert(
        AppDatabase.tableMetadata,
        {'key': OnboardingService.keyLastStep, 'value': '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore
    }
  }

  @override
  Future<void> resetForWipe() async {
    try {
      final db = await _dbProvider.database;
      await db.delete(
        AppDatabase.tableMetadata,
        where: 'key IN (?, ?)',
        whereArgs: [OnboardingService.keyCompleted, OnboardingService.keyLastStep],
      );
    } catch (_) {
      // Ignore
    }
  }
}

/// In-memory [OnboardingService] for deterministic widget & unit tests.
class InMemoryOnboardingService implements OnboardingService {
  bool _completed;
  int _lastStep;

  InMemoryOnboardingService({this._completed = false, this._lastStep = 0});

  @override
  Future<bool> isCompleted() async => _completed;

  @override
  Future<int> getLastStep() async => _lastStep;

  @override
  Future<void> saveLastStep(int stepIndex) async {
    _lastStep = stepIndex;
  }

  @override
  Future<void> markCompleted() async {
    _completed = true;
  }

  @override
  Future<void> resetForRerun() async {
    _lastStep = 0;
  }

  @override
  Future<void> resetForWipe() async {
    _completed = false;
    _lastStep = 0;
  }
}
