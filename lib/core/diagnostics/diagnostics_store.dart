import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:rautrex_test/data/datasources/app_database.dart';

/// Debug-only persistence abstraction for masked diagnostics entries.
/// In release builds (`!kDebugMode`), all reads and writes are no-ops.
abstract class DiagnosticsStore {
  static const String keyNotificationDiagnostics =
      'debug_notification_diagnostics_v1';
  static const String keyParserDiagnostics = 'debug_parser_diagnostics_v1';

  Future<List<Map<String, dynamic>>> loadNotificationRecords();
  Future<void> saveNotificationRecords(List<Map<String, dynamic>> records);

  Future<Map<String, dynamic>?> loadParserDiagnostics();
  Future<void> saveParserDiagnostics(Map<String, dynamic> snapshot);

  Future<void> clearAll();

  /// Clears any persisted debug diagnostics from `app_metadata` (used by delete-my-data).
  static Future<void> clearPersistedDebugDiagnostics([
    AppDatabase? dbProvider,
  ]) async {
    try {
      final db = await (dbProvider ?? AppDatabase.instance).database;
      await db.delete(
        AppDatabase.tableMetadata,
        where: 'key IN (?, ?)',
        whereArgs: [keyNotificationDiagnostics, keyParserDiagnostics],
      );
    } catch (_) {
      // Safe when DB/table is absent in isolated unit tests.
    }
  }
}

class SqliteDiagnosticsStore implements DiagnosticsStore {
  final AppDatabase _dbProvider;

  SqliteDiagnosticsStore({AppDatabase? dbProvider})
      : _dbProvider = dbProvider ?? AppDatabase.instance;

  @override
  Future<List<Map<String, dynamic>>> loadNotificationRecords() async {
    if (!kDebugMode) return const <Map<String, dynamic>>[];
    try {
      final db = await _dbProvider.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [DiagnosticsStore.keyNotificationDiagnostics],
        limit: 1,
      );
      if (rows.isEmpty) return const <Map<String, dynamic>>[];
      final raw = rows.first['value'] as String?;
      if (raw == null || raw.isEmpty) return const <Map<String, dynamic>>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <Map<String, dynamic>>[];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  @override
  Future<void> saveNotificationRecords(
    List<Map<String, dynamic>> records,
  ) async {
    if (!kDebugMode) return;
    try {
      final db = await _dbProvider.database;
      await db.insert(
        AppDatabase.tableMetadata,
        {
          'key': DiagnosticsStore.keyNotificationDiagnostics,
          'value': jsonEncode(records),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Non-fatal debug store write failure.
    }
  }

  @override
  Future<Map<String, dynamic>?> loadParserDiagnostics() async {
    if (!kDebugMode) return null;
    try {
      final db = await _dbProvider.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [DiagnosticsStore.keyParserDiagnostics],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final raw = rows.first['value'] as String?;
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveParserDiagnostics(Map<String, dynamic> snapshot) async {
    if (!kDebugMode) return;
    try {
      final db = await _dbProvider.database;
      await db.insert(
        AppDatabase.tableMetadata,
        {
          'key': DiagnosticsStore.keyParserDiagnostics,
          'value': jsonEncode(snapshot),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Non-fatal debug store write failure.
    }
  }

  @override
  Future<void> clearAll() async {
    await DiagnosticsStore.clearPersistedDebugDiagnostics(_dbProvider);
  }
}

class InMemoryDiagnosticsStore implements DiagnosticsStore {
  List<Map<String, dynamic>> _notifRecords = <Map<String, dynamic>>[];
  Map<String, dynamic>? _parserSnapshot;

  @override
  Future<List<Map<String, dynamic>>> loadNotificationRecords() async {
    if (!kDebugMode) return const <Map<String, dynamic>>[];
    return List<Map<String, dynamic>>.from(_notifRecords);
  }

  @override
  Future<void> saveNotificationRecords(
    List<Map<String, dynamic>> records,
  ) async {
    if (!kDebugMode) return;
    _notifRecords = records.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  @override
  Future<Map<String, dynamic>?> loadParserDiagnostics() async {
    if (!kDebugMode) return null;
    return _parserSnapshot == null
        ? null
        : Map<String, dynamic>.from(_parserSnapshot!);
  }

  @override
  Future<void> saveParserDiagnostics(Map<String, dynamic> snapshot) async {
    if (!kDebugMode) return;
    _parserSnapshot = Map<String, dynamic>.from(snapshot);
  }

  @override
  Future<void> clearAll() async {
    _notifRecords = <Map<String, dynamic>>[];
    _parserSnapshot = null;
  }
}
