import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/utils/hash_utils.dart';
import 'package:rautrex_test/core/utils/privacy_masker.dart';

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  static const String databaseName = 'rautrex.db';
  static const int databaseVersion = 8;
  static const String tableTransactions = 'transactions';
  static const String tableMetadata = 'app_metadata';
  static const String tableUserProfile = 'user_profile';
  static const String tableUserAccounts = 'user_accounts';
  static const String tableMerchantAliases = 'merchant_alias';
  static const String tableBudgetSettings = 'budget_settings';
  static const String tableBudgetAlertState = 'budget_alert_state';
  static const String tableBalanceGaps = 'balance_gaps';

  /// Every table defined in `rautrex.db` (used for atomic full-wipe verification).
  static const List<String> allTables = <String>[
    tableTransactions,
    tableUserProfile,
    tableUserAccounts,
    tableMerchantAliases,
    tableBudgetSettings,
    tableBudgetAlertState,
    tableBalanceGaps,
    tableMetadata,
  ];

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = '$dbPath/$databaseName';
    final db = await openDatabase(
      path,
      version: databaseVersion,
      onCreate: _createDb,
      onUpgrade: _onUpgrade,
    );
    await _ensureColumnsExist(db);
    return db;
  }

  Future<void> _createDb(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $tableTransactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        amount INTEGER NOT NULL,
        direction TEXT NOT NULL,
        merchant TEXT NOT NULL,
        account_hint TEXT,
        timestamp INTEGER NOT NULL,
        raw_text TEXT NOT NULL,
        source_type TEXT NOT NULL,
        source TEXT NOT NULL DEFAULT 'sms',
        category TEXT,
        upi_ref TEXT,
        dedupe_hash TEXT UNIQUE NOT NULL,
        kind TEXT NOT NULL DEFAULT 'spend',
        is_manual INTEGER NOT NULL DEFAULT 0,
        balance_paise INTEGER,
        source_app TEXT,
        notification_key TEXT,
        cross_source_matched INTEGER NOT NULL DEFAULT 0,
        sender TEXT,
        vpa TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableMetadata (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_transactions_timestamp ON $tableTransactions(timestamp)
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_transactions_dedupe_hash ON $tableTransactions(dedupe_hash)
    ''');
    await db.execute('''
      CREATE INDEX idx_transactions_upi_ref ON $tableTransactions(upi_ref)
    ''');
    await db.execute('''
      CREATE INDEX idx_transactions_kind ON $tableTransactions(kind)
    ''');
    await db.execute('''
      CREATE INDEX idx_transactions_category ON $tableTransactions(category)
    ''');

    await _ensureProfileTablesExist(db);
    await _ensureMerchantAliasTableExists(db);
    await _ensureBudgetTablesExist(db);
    await _ensureBalanceGapTableExists(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _ensureColumnsExist(db);
    }
    if (oldVersion < 3) {
      await _ensureProfileTablesExist(db);
    }
    if (oldVersion < 4) {
      await _ensureSourceColumnExists(db);
    }
    if (oldVersion < 5) {
      await _ensureMerchantAliasTableExists(db);
    }
    if (oldVersion < 6) {
      await _ensureBudgetTablesExist(db);
    }
    if (oldVersion < 7) {
      await _ensurePhase7bTransactionColumns(db);
      await _ensureBalanceGapTableExists(db);
    }
    if (oldVersion < 8 && newVersion >= 8) {
      await _migrateV7ToV8(db);
    }
    try {
      await db.execute('''
        INSERT OR REPLACE INTO $tableMetadata (key, value)
        VALUES ('last_migration_at', '${DateTime.now().millisecondsSinceEpoch}')
      ''');
    } catch (_) {
      // Safe in test mocks where app_metadata is absent
    }
  }

  Future<void> _ensureSourceColumnExists(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info($tableTransactions)');
    final columnNames = columns.map((c) => c['name'] as String).toSet();
    if (!columnNames.contains('source')) {
      await db.execute(
        "ALTER TABLE $tableTransactions ADD COLUMN source TEXT NOT NULL DEFAULT 'sms'",
      );
      await db.execute(
        "UPDATE $tableTransactions SET source = COALESCE(source_type, 'sms')",
      );
    }
  }

  @visibleForTesting
  Future<void> upgradeForTesting(Database db, int oldVersion, int newVersion) {
    return _onUpgrade(db, oldVersion, newVersion);
  }

  Future<void> _ensureProfileTablesExist(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableUserProfile (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        display_name TEXT,
        monthly_income_paise INTEGER,
        salary_day INTEGER,
        month_start_day INTEGER NOT NULL DEFAULT 1,
        app_lock_enabled INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableUserAccounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        bank_name TEXT NOT NULL,
        suffix TEXT NOT NULL,
        nickname TEXT,
        type TEXT NOT NULL,
        created_at INTEGER,
        UNIQUE(bank_name, suffix)
      )
    ''');
  }

  Future<void> _ensureMerchantAliasTableExists(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableMerchantAliases (
        vpa TEXT PRIMARY KEY,
        display_name TEXT NOT NULL,
        category TEXT
      )
    ''');
  }

  Future<void> _ensureBudgetTablesExist(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableBudgetSettings (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        monthly_budget_paise INTEGER,
        notifications_enabled INTEGER NOT NULL DEFAULT 1,
        alert_at_percent INTEGER NOT NULL DEFAULT 80
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableBudgetAlertState (
        period_key TEXT PRIMARY KEY,
        warned INTEGER NOT NULL DEFAULT 0,
        exceeded INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _ensureBalanceGapTableExists(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableBalanceGaps (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_suffix TEXT NOT NULL,
        gap_amount_paise INTEGER NOT NULL,
        direction TEXT NOT NULL DEFAULT 'dropped',
        window_start INTEGER NOT NULL,
        window_end INTEGER NOT NULL,
        dismissed INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        UNIQUE(account_suffix, window_start, window_end)
      )
    ''');
    final gapColumns = await db.rawQuery('PRAGMA table_info($tableBalanceGaps)');
    final gapColNames = gapColumns.map((c) => c['name'] as String).toSet();
    if (gapColumns.isNotEmpty && !gapColNames.contains('direction')) {
      await db.execute(
        "ALTER TABLE $tableBalanceGaps ADD COLUMN direction TEXT NOT NULL DEFAULT 'dropped'",
      );
    }
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_balance_gaps_window_end ON $tableBalanceGaps(window_end)
    ''');
  }

  Future<void> _ensurePhase7bTransactionColumns(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info($tableTransactions)');
    final columnNames = columns.map((c) => c['name'] as String).toSet();
    if (!columnNames.contains('balance_paise')) {
      await db.execute(
        'ALTER TABLE $tableTransactions ADD COLUMN balance_paise INTEGER',
      );
    }
    if (!columnNames.contains('source_app')) {
      await db.execute(
        'ALTER TABLE $tableTransactions ADD COLUMN source_app TEXT',
      );
    }
    if (!columnNames.contains('notification_key')) {
      await db.execute(
        'ALTER TABLE $tableTransactions ADD COLUMN notification_key TEXT',
      );
    }
    if (!columnNames.contains('cross_source_matched')) {
      await db.execute(
        'ALTER TABLE $tableTransactions ADD COLUMN cross_source_matched INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  Future<void> _ensureV8TransactionColumns(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info($tableTransactions)');
    final columnNames = columns.map((c) => c['name'] as String).toSet();
    if (!columnNames.contains('sender')) {
      await db.execute(
        'ALTER TABLE $tableTransactions ADD COLUMN sender TEXT',
      );
    }
    if (!columnNames.contains('vpa')) {
      await db.execute(
        'ALTER TABLE $tableTransactions ADD COLUMN vpa TEXT',
      );
    }
  }

  /// Privacy hardening migration (v7 -> v8). Executed inside sqflite's single
  /// upgrade transaction (or caller's transaction) in strict step order:
  /// a) Backfill missing `balance_paise` using strict "Avl Bal" extraction before raw_text is masked.
  /// b) Ensure `upi_ref`, `account_hint`, `vpa`, and `dedupe_hash` are populated without reading raw_text.
  /// c) Replace `transactions.raw_text` with its privacy-masked form.
  /// d) Clear all persisted Notification & Parser Diagnostics entries.
  Future<void> _migrateV7ToV8(Database db) async {
    await _ensurePhase7bTransactionColumns(db);
    await _ensureV8TransactionColumns(db);

    final rawRows = await db.query(
      tableTransactions,
      columns: [
        'id',
        'amount',
        'direction',
        'merchant',
        'account_hint',
        'timestamp',
        'raw_text',
        'source_type',
        'upi_ref',
        'dedupe_hash',
        'balance_paise',
        'source_app',
        'notification_key',
        'sender',
        'vpa',
      ],
      orderBy: 'id ASC',
    );
    final rows = rawRows.map((r) => Map<String, Object?>.from(r)).toList();

    // Step 1a: For every row with balance_paise IS NULL, extract strict Avl Bal first.
    for (final row in rows) {
      final id = row['id'] as int?;
      if (id == null) continue;
      final existingBal = (row['balance_paise'] as num?)?.toInt();
      final rawText = row['raw_text'] as String? ?? '';
      if (existingBal == null && rawText.trim().isNotEmpty) {
        final strictBal = SmsParser.extractAvailableBalancePaise(rawText);
        if (strictBal != null) {
          await db.update(
            tableTransactions,
            {'balance_paise': strictBal},
            where: 'id = ?',
            whereArgs: [id],
          );
          row['balance_paise'] = strictBal;
        }
      }
    }

    // Step 1b: Recompute/store upi_ref and raw_text-free dedupe_hash in dedicated columns.
    final seenHashes = <String>{};
    final survivingRows = <Map<String, Object?>>[];
    for (final row in rows) {
      final id = row['id'] as int?;
      if (id == null) continue;
      final rawText = row['raw_text'] as String? ?? '';
      final direction = row['direction'] as String? ?? 'debit';
      final amount = (row['amount'] as num?)?.toInt() ?? 0;
      final tsMs = (row['timestamp'] as num?)?.toInt() ?? 0;
      final sourceType = row['source_type'] as String? ?? 'sms';
      final sourceApp = row['source_app'] as String?;
      final sender = row['sender'] as String?;

      var upiRef = (row['upi_ref'] as String?)?.trim();
      if ((upiRef == null || upiRef.isEmpty) && rawText.isNotEmpty) {
        upiRef = SmsParser.extractUpiRef(rawText);
      }

      var accountHint = (row['account_hint'] as String?)?.trim();
      if ((accountHint == null || accountHint.isEmpty) && rawText.isNotEmpty) {
        final suffix = SmsParser.extractAccountSuffix(rawText);
        if (suffix != null && suffix.isNotEmpty) {
          accountHint = 'XX$suffix';
        }
      }

      var vpa = (row['vpa'] as String?)?.trim().toLowerCase();
      if (vpa == null || vpa.isEmpty) {
        final extractedVpa = MerchantNormaliser.extractVpa(
          row['merchant'] as String? ?? '',
          rawText,
        );
        if (extractedVpa != null && !extractedVpa.startsWith('•')) {
          vpa = extractedVpa;
        }
      }

      var notificationKey = (row['notification_key'] as String?)?.trim();
      if (sourceType == 'notification' &&
          notificationKey != null &&
          notificationKey.contains('\n')) {
        final pkg = sourceApp ?? '';
        notificationKey = '$pkg|$tsMs|${HashUtils.sha256Hex(notificationKey)}';
      }

      final newDedupeHash = HashUtils.computeDedupeKey(
        upiRef: upiRef,
        direction: direction,
        amount: amount,
        timestamp: DateTime.fromMillisecondsSinceEpoch(tsMs),
        sender: sender,
        accountHint: accountHint,
        sourceApp: sourceApp,
        notificationKey: notificationKey,
      );

      if (seenHashes.contains(newDedupeHash)) {
        await db.delete(
          tableTransactions,
          where: 'id = ?',
          whereArgs: [id],
        );
        continue;
      }
      seenHashes.add(newDedupeHash);

      final updates = <String, Object?>{};
      if (upiRef != (row['upi_ref'] as String?)?.trim()) {
        updates['upi_ref'] = upiRef;
      }
      if (accountHint != (row['account_hint'] as String?)?.trim()) {
        updates['account_hint'] = accountHint;
      }
      if (vpa != (row['vpa'] as String?)?.trim().toLowerCase()) {
        updates['vpa'] = vpa;
      }
      if (notificationKey != (row['notification_key'] as String?)?.trim()) {
        updates['notification_key'] = notificationKey;
      }
      if (newDedupeHash != (row['dedupe_hash'] as String?)) {
        updates['dedupe_hash'] = newDedupeHash;
      }
      if (updates.isNotEmpty) {
        await db.update(
          tableTransactions,
          updates,
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      survivingRows.add(row);
    }

    // Step 1c (only after a and b): replace raw_text with masked version.
    for (final row in survivingRows) {
      final id = row['id'] as int?;
      if (id == null) continue;
      final rawText = row['raw_text'] as String? ?? '';
      final masked = PrivacyMasker.maskRawText(rawText);
      if (masked != rawText) {
        await db.update(
          tableTransactions,
          {'raw_text': masked},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    }

    // Step 1d: Delete all persisted Notification Diagnostics and Parser Diagnostics entries.
    try {
      await db.delete(
        tableMetadata,
        where: "key IN (?, ?) OR key LIKE 'debug_%'",
        whereArgs: [
          'debug_notification_diagnostics_v1',
          'debug_parser_diagnostics_v1',
        ],
      );
    } catch (_) {
      // Safe if app_metadata absent in isolated mock DB
    }
  }

  Future<void> _ensureColumnsExist(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableMetadata (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    final columns = await db.rawQuery('PRAGMA table_info($tableTransactions)');
    final columnNames = columns.map((c) => c['name'] as String).toSet();

    if (!columnNames.contains('kind')) {
      await db.execute('ALTER TABLE $tableTransactions ADD COLUMN kind TEXT DEFAULT "spend"');
      await db.execute("UPDATE $tableTransactions SET kind = 'income' WHERE direction = 'credit'");
    }
    if (!columnNames.contains('is_manual')) {
      await db.execute('ALTER TABLE $tableTransactions ADD COLUMN is_manual INTEGER DEFAULT 0');
    }

    if (!columnNames.contains('source')) {
      await db.execute(
        "ALTER TABLE $tableTransactions ADD COLUMN source TEXT NOT NULL DEFAULT 'sms'",
      );
      await db.execute(
        "UPDATE $tableTransactions SET source = COALESCE(source_type, 'sms')",
      );
    }

    await _ensureProfileTablesExist(db);
    await _ensureMerchantAliasTableExists(db);
    await _ensureBudgetTablesExist(db);
    await _ensurePhase7bTransactionColumns(db);
    await _ensureV8TransactionColumns(db);
    await _ensureBalanceGapTableExists(db);
  }

  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
