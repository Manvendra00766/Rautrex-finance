import 'dart:async';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:rautrex_test/core/diagnostics/diagnostics_store.dart';
import 'package:rautrex_test/core/diagnostics/parser_diagnostics.dart';
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/rules/category_rule.dart';
import 'package:rautrex_test/core/rules/duplicate_rule.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/rules/transfer_rule.dart';
import 'package:rautrex_test/core/utils/atm_utils.dart';
import 'package:rautrex_test/core/utils/hash_utils.dart';
import 'package:rautrex_test/core/utils/privacy_masker.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/merchant_alias.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';

abstract class TransactionRepository {
  /// Broadcast stream that emits whenever stored transactions are inserted,
  /// merged, updated, deleted, or reparsed so listeners can refresh reactively.
  Stream<void> get changes;

  /// Returns true if a transaction carrying [upiRef] (optionally matching [direction])
  /// already exists in storage.
  Future<bool> hasUpiRef(String upiRef, {TransactionDirection? direction});

  /// Returns a saved payee alias for [vpa] (case-insensitive), or `null`.
  Future<MerchantAlias?> getMerchantAlias(String vpa);

  /// Updates the transaction's payee display name (and optional [category]),
  /// persists the mapping into `merchant_alias` when [vpa] is provided, and
  /// applies it across all existing transactions sharing that VPA.
  Future<int> saveMerchantAlias({
    required int transactionId,
    String? vpa,
    required String displayName,
    String? category,
  });

  /// Inserts a transaction into storage.
  /// Returns the newly inserted integer id, or `null` if the transaction is a duplicate.
  Future<int?> insert(Transaction transaction);

  /// Returns all stored transactions, newest first.
  Future<List<Transaction>> getAll({int? limit, int? offset});

  /// Returns transactions within the specified date range [start, end], inclusive.
  Future<List<Transaction>> getByDateRange(DateTime start, DateTime end);

  /// Returns a transaction by its local database id, or `null` if not found.
  Future<Transaction?> getById(int id);

  /// Returns a transaction with matching dedupe key, or `null` if not found.
  Future<Transaction?> getByDedupeHash(String dedupeHash);

  /// Checks if a transaction with the given dedupe key already exists.
  Future<bool> isDuplicate(String dedupeHash);

  /// Updates category for a transaction and marks it as manually edited (isManual = true)
  /// so subsequent re-parse operations never overwrite the user's choice.
  Future<int> updateCategory(int id, String category);

  /// Updates kind (spend, income, transfer) for a transaction and marks it as manually edited.
  Future<int> updateKind(int id, TransactionKind kind);

  /// Deletes a transaction by id. Returns true if a record was removed.
  Future<bool> delete(int id);

  /// Clears all transactions. Returns the number of removed rows.
  /// Deletes all rows in the transactions table only (dev/testing use only).
  Future<int> deleteAllTransactions();

  /// Resets in-memory caches and notifies listeners after a full data wipe.
  Future<void> resetAfterWipe();

  /// Deletes only mock/seed transactions (carrying category = 'seed'),
  /// preserving all real transactions captured from bank SMS.
  Future<int> deleteSeedTransactions();

  /// Re-parses all stored transactions in place from their raw_text.
  /// Recomputes dedupe keys to include direction (`upi:<ref>:<direction>`),
  /// classifies transfers (optionally using [userDisplayName] and [userAccounts]),
  /// and logs any merged duplicates to ParserDiagnostics.
  Future<int> reparseStoredTransactions({
    String? userDisplayName,
    List<UserAccount>? userAccounts,
  });

  /// Returns total count of transactions.
  Future<int> count();
}

class SqliteTransactionRepository implements TransactionRepository {
  final AppDatabase _dbProvider;
  final ProfileRepository? _profileRepository;
  final StreamController<void> _changesController =
      StreamController<void>.broadcast();

  SqliteTransactionRepository({
    AppDatabase? dbProvider,
    this._profileRepository,
  }) : _dbProvider = dbProvider ?? AppDatabase.instance;

  @override
  Stream<void> get changes => _changesController.stream;

  void _notifyChanged() {
    if (!_changesController.isClosed) {
      _changesController.add(null);
    }
  }

  @override
  Future<bool> hasUpiRef(
    String upiRef, {
    TransactionDirection? direction,
  }) async {
    final cleanRef = upiRef.trim();
    if (cleanRef.isEmpty) return false;
    final db = await _dbProvider.database;
    final rows = await db.query(
      AppDatabase.tableTransactions,
      columns: ['id'],
      where: direction != null ? 'upi_ref = ? AND direction = ?' : 'upi_ref = ?',
      whereArgs: direction != null ? [cleanRef, direction.value] : [cleanRef],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<({String? displayName, List<UserAccount> accounts})>
  _loadProfileContext() async {
    try {
      final repo =
          _profileRepository ??
          SqliteProfileRepository(dbProvider: _dbProvider);
      final profile = await repo.getProfile();
      final accounts = await repo.listAccounts();
      return (displayName: profile.displayName, accounts: accounts);
    } catch (_) {
      return (displayName: null, accounts: const <UserAccount>[]);
    }
  }

  @override
  Future<MerchantAlias?> getMerchantAlias(String vpa) async {
    final normVpa = vpa.trim().toLowerCase();
    if (normVpa.isEmpty) return null;
    final db = await _dbProvider.database;
    final rows = await db.query(
      AppDatabase.tableMerchantAliases,
      where: 'vpa = ?',
      whereArgs: [normVpa],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MerchantAlias.fromMap(rows.first);
  }

  @override
  Future<int> saveMerchantAlias({
    required int transactionId,
    String? vpa,
    required String displayName,
    String? category,
  }) async {
    final cleanName = displayName.trim();
    if (cleanName.isEmpty) return 0;

    final db = await _dbProvider.database;
    int updatedCount = 0;

    final normVpa = vpa?.trim().toLowerCase();
    final rowUpdate = <String, Object?>{
      'merchant': cleanName,
      'is_manual': 1,
    };
    if (category != null && category.trim().isNotEmpty) {
      rowUpdate['category'] = category.trim();
    }
    if (normVpa != null && normVpa.isNotEmpty) {
      rowUpdate['vpa'] = normVpa;
    }

    updatedCount += await db.update(
      AppDatabase.tableTransactions,
      rowUpdate,
      where: 'id = ?',
      whereArgs: [transactionId],
    );

    if (normVpa != null && normVpa.isNotEmpty) {
      await db.insert(
        AppDatabase.tableMerchantAliases,
        MerchantAlias(
          vpa: normVpa,
          displayName: cleanName,
          category: category?.trim().isNotEmpty == true ? category!.trim() : null,
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      final candidateRows = await db.query(
        AppDatabase.tableTransactions,
        columns: ['id', 'merchant', 'vpa'],
        where: 'LOWER(vpa) = ? OR LOWER(merchant) = ?',
        whereArgs: [normVpa, normVpa],
      );

      for (final row in candidateRows) {
        final id = row['id'] as int?;
        if (id == null || id == transactionId) continue;
        final merchantStr = (row['merchant'] as String? ?? '').trim().toLowerCase();
        final vpaStr = (row['vpa'] as String? ?? '').trim().toLowerCase();
        if (vpaStr == normVpa || merchantStr == normVpa) {
          updatedCount += await db.update(
            AppDatabase.tableTransactions,
            rowUpdate,
            where: 'id = ?',
            whereArgs: [id],
          );
        }
      }
    }

    if (updatedCount > 0 || (normVpa != null && normVpa.isNotEmpty)) {
      _notifyChanged();
    }
    return updatedCount;
  }

  @override
  Future<int?> insert(Transaction transaction) async {
    final db = await _dbProvider.database;

    var txToInsert = transaction;
    final extractedVpa = txToInsert.vpa ??
        MerchantNormaliser.extractVpa(txToInsert.merchant, txToInsert.rawText);
    final vpa = (extractedVpa != null && !extractedVpa.startsWith('•'))
        ? extractedVpa.trim().toLowerCase()
        : null;
    if (vpa != null && txToInsert.vpa != vpa) {
      txToInsert = txToInsert.copyWith(vpa: vpa);
    }
    if (!txToInsert.isManual && vpa != null) {
      final alias = await getMerchantAlias(vpa);
      if (alias != null) {
        txToInsert = txToInsert.copyWith(
          merchant: alias.displayName,
          category: (alias.category != null && alias.category!.isNotEmpty)
              ? alias.category
              : txToInsert.category,
        );
      }
    }
    final ctx = await _loadProfileContext();

    // Classify with profile context
    if (!txToInsert.isManual && txToInsert.kind != TransactionKind.transfer) {
      final profileKind = TransferClassifier.classifySingle(
        txToInsert,
        userDisplayName: ctx.displayName,
        userAccounts: ctx.accounts,
      );
      if (profileKind == TransactionKind.transfer) {
        txToInsert = txToInsert.copyWith(kind: TransactionKind.transfer);
      }
    }

    // Ensure strict Avl Bal balance_paise is extracted before masking rawText
    if (txToInsert.balancePaise == null &&
        !txToInsert.isManual &&
        txToInsert.sourceType == TransactionSourceType.sms &&
        txToInsert.rawText.isNotEmpty) {
      final strictBal = SmsParser.extractAvailableBalancePaise(txToInsert.rawText);
      if (strictBal != null) {
        txToInsert = txToInsert.copyWith(balancePaise: strictBal);
      }
    }

    // Store only privacy-masked text in database
    txToInsert = txToInsert.copyWith(
      rawText: PrivacyMasker.maskRawText(txToInsert.rawText),
    );

    // Check exact dedupeHash collision (merge if cross-source so richer data survives)
    final existingByHash = await getByDedupeHash(txToInsert.dedupeHash);
    if (existingByHash != null) {
      if (existingByHash.sourceType != txToInsert.sourceType) {
        var merged = DuplicateMergeRule.mergePair(existingByHash, txToInsert);
        merged = await _reapplyAliasIfNeeded(merged);
        if (!merged.isManual && merged.kind != TransactionKind.transfer) {
          final mergedKind = TransferClassifier.classifySingle(
            merged,
            userDisplayName: ctx.displayName,
            userAccounts: ctx.accounts,
          );
          if (mergedKind == TransactionKind.transfer) {
            merged = merged.copyWith(kind: TransactionKind.transfer);
          }
        }
        await _updateMergedRow(db, merged);
        _notifyChanged();
      }
      return null;
    }

    // Prevent fallback-hash SMS duplicates when live broadcast PDU timestamp differs slightly from Inbox.DATE
    if (txToInsert.upiRef == null &&
        txToInsert.sourceType == TransactionSourceType.sms) {
      final startWindow = txToInsert.timestamp
          .subtract(const Duration(minutes: 5))
          .millisecondsSinceEpoch;
      final endWindow = txToInsert.timestamp
          .add(const Duration(minutes: 5))
          .millisecondsSinceEpoch;
      final existingSameSms = await db.query(
        AppDatabase.tableTransactions,
        columns: ['id'],
        where:
            "source_type = 'sms' AND upi_ref IS NULL AND amount = ? AND direction = ? AND merchant = ? AND COALESCE(account_hint, '') = ? AND COALESCE(sender, '') = ? AND timestamp >= ? AND timestamp <= ?",
        whereArgs: [
          txToInsert.amount,
          txToInsert.direction.value,
          txToInsert.merchant,
          txToInsert.accountHint ?? '',
          txToInsert.sender ?? '',
          startWindow,
          endWindow,
        ],
        limit: 1,
      );
      if (existingSameSms.isNotEmpty) {
        return null;
      }
    }

    // Check cross-source duplicate within 120 seconds (same amount + direction)
    final crossWindowStart = txToInsert.timestamp
        .subtract(const Duration(milliseconds: DuplicateMergeRule.crossSourceWindowMs))
        .millisecondsSinceEpoch;
    final crossWindowEnd = txToInsert.timestamp
        .add(const Duration(milliseconds: DuplicateMergeRule.crossSourceWindowMs))
        .millisecondsSinceEpoch;

    final candidateMaps = await db.query(
      AppDatabase.tableTransactions,
      where: 'amount = ? AND direction = ? AND timestamp >= ? AND timestamp <= ?',
      whereArgs: [
        txToInsert.amount,
        txToInsert.direction.value,
        crossWindowStart,
        crossWindowEnd,
      ],
    );

    for (final map in candidateMaps) {
      final candidate = Transaction.fromMap(map);
      if (candidate.sourceType != txToInsert.sourceType &&
          DuplicateMergeRule.isDuplicatePair(candidate, txToInsert)) {
        var merged = DuplicateMergeRule.mergePair(candidate, txToInsert);
        merged = await _reapplyAliasIfNeeded(merged);
        if (!merged.isManual && merged.kind != TransactionKind.transfer) {
          final mergedKind = TransferClassifier.classifySingle(
            merged,
            userDisplayName: ctx.displayName,
            userAccounts: ctx.accounts,
          );
          if (mergedKind == TransactionKind.transfer) {
            merged = merged.copyWith(kind: TransactionKind.transfer);
          }
        }
        await _updateMergedRow(db, merged);
        _notifyChanged();
        return null;
      }
    }

    // Check for opposite-direction same-amount transfer within 24h
    if (!txToInsert.isManual && txToInsert.kind != TransactionKind.transfer) {
      final startWindow = txToInsert.timestamp
          .subtract(const Duration(hours: 24))
          .millisecondsSinceEpoch;
      final endWindow = txToInsert.timestamp
          .add(const Duration(hours: 24))
          .millisecondsSinceEpoch;
      final oppositeDir = txToInsert.isDebit ? 'credit' : 'debit';

      final matchingOpposites = await db.query(
        AppDatabase.tableTransactions,
        where: 'amount = ? AND direction = ? AND timestamp >= ? AND timestamp <= ?',
        whereArgs: [txToInsert.amount, oppositeDir, startWindow, endWindow],
        limit: 1,
      );

      if (matchingOpposites.isNotEmpty) {
        txToInsert = txToInsert.copyWith(kind: TransactionKind.transfer);
        final otherId = matchingOpposites.first['id'] as int?;
        final otherManual =
            (matchingOpposites.first['is_manual'] as int? ?? 0) == 1;
        if (otherId != null && !otherManual) {
          await db.update(
            AppDatabase.tableTransactions,
            {'kind': TransactionKind.transfer.value},
            where: 'id = ?',
            whereArgs: [otherId],
          );
        }
      }
    }

    try {
      final id = await db.insert(
        AppDatabase.tableTransactions,
        txToInsert.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );

      // ConflictAlgorithm.ignore returns 0 when row insertion is ignored due to unique constraint
      if (id > 0) {
        _notifyChanged();
        return id;
      }
      return null;
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        return null;
      }
      rethrow;
    }
  }

  Future<Transaction> _reapplyAliasIfNeeded(Transaction merged) async {
    if (merged.isManual) return merged;
    final vpa = merged.vpa?.trim().toLowerCase();
    if (vpa == null || vpa.isEmpty) return merged;
    final alias = await getMerchantAlias(vpa);
    if (alias == null) return merged;
    return merged.copyWith(
      merchant: alias.displayName,
      category: (alias.category != null && alias.category!.isNotEmpty)
          ? alias.category
          : merged.category,
    );
  }

  Future<void> _updateMergedRow(Database db, Transaction merged) async {
    if (merged.id == null) return;
    await db.update(
      AppDatabase.tableTransactions,
      {
        'merchant': merged.merchant,
        'account_hint': merged.accountHint,
        'upi_ref': merged.upiRef,
        'source_type': merged.sourceType.value,
        'source': merged.captureSource?.dbValue ?? merged.sourceType.value,
        'timestamp': merged.timestamp.millisecondsSinceEpoch,
        'raw_text': PrivacyMasker.maskRawText(merged.rawText),
        'dedupe_hash': merged.dedupeHash,
        'category': merged.category,
        'kind': merged.kind.value,
        'balance_paise': merged.balancePaise,
        'source_app': merged.sourceApp,
        'notification_key': merged.notificationKey,
        'cross_source_matched': merged.hasMergedCrossSource ? 1 : 0,
        'sender': merged.sender,
        'vpa': merged.vpa,
      },
      where: 'id = ?',
      whereArgs: [merged.id],
    );
  }

  @override
  Future<int> updateCategory(int id, String category) async {
    final db = await _dbProvider.database;
    final updated = await db.update(
      AppDatabase.tableTransactions,
      {'category': category, 'is_manual': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (updated > 0) _notifyChanged();
    return updated;
  }

  @override
  Future<int> updateKind(int id, TransactionKind kind) async {
    final db = await _dbProvider.database;
    final updated = await db.update(
      AppDatabase.tableTransactions,
      {'kind': kind.value, 'is_manual': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (updated > 0) _notifyChanged();
    return updated;
  }

  @override
  Future<List<Transaction>> getAll({int? limit, int? offset}) async {
    final db = await _dbProvider.database;
    final maps = await db.query(
      AppDatabase.tableTransactions,
      orderBy: 'timestamp DESC',
      limit: limit,
      offset: offset,
    );

    return maps.map(Transaction.fromMap).toList();
  }

  @override
  Future<List<Transaction>> getByDateRange(DateTime start, DateTime end) async {
    final db = await _dbProvider.database;
    final startMs = start.millisecondsSinceEpoch;
    final endMs = end.millisecondsSinceEpoch;

    final maps = await db.query(
      AppDatabase.tableTransactions,
      where: 'timestamp >= ? AND timestamp <= ?',
      whereArgs: [startMs, endMs],
      orderBy: 'timestamp DESC',
    );

    return maps.map(Transaction.fromMap).toList();
  }

  @override
  Future<Transaction?> getById(int id) async {
    final db = await _dbProvider.database;
    final maps = await db.query(
      AppDatabase.tableTransactions,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return Transaction.fromMap(maps.first);
  }

  @override
  Future<Transaction?> getByDedupeHash(String dedupeHash) async {
    final db = await _dbProvider.database;
    final maps = await db.query(
      AppDatabase.tableTransactions,
      where: 'dedupe_hash = ?',
      whereArgs: [dedupeHash],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return Transaction.fromMap(maps.first);
  }

  @override
  Future<bool> isDuplicate(String dedupeHash) async {
    final record = await getByDedupeHash(dedupeHash);
    return record != null;
  }

  @override
  Future<bool> delete(int id) async {
    final db = await _dbProvider.database;
    final count = await db.delete(
      AppDatabase.tableTransactions,
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count > 0) _notifyChanged();
    return count > 0;
  }

  @override
  Future<int> deleteAllTransactions() async {
    final db = await _dbProvider.database;
    final count = await db.delete(AppDatabase.tableTransactions);
    await DiagnosticsStore.clearPersistedDebugDiagnostics(_dbProvider);
    if (count > 0) _notifyChanged();
    return count;
  }

  @override
  Future<void> resetAfterWipe() async {
    _notifyChanged();
  }

  @override
  Future<int> deleteSeedTransactions() async {
    final db = await _dbProvider.database;
    final count = await db.delete(
      AppDatabase.tableTransactions,
      where: "category = 'seed' OR upi_ref IN ('429811223344', '429855667788', '429899001122') OR raw_text LIKE '%XX9002 on 23-OCT-26%'",
    );
    if (count > 0) _notifyChanged();
    return count;
  }

  @override
  Future<int> reparseStoredTransactions({
    String? userDisplayName,
    List<UserAccount>? userAccounts,
  }) async {
    final db = await _dbProvider.database;
    final allRows = await getAll();
    int updatedCount = 0;

    // Pass 1: Normalise names, extract secondary refs, and re-categorise Cash & merchants
    for (final tx in allRows) {
      final newUpiRef = tx.upiRef ?? SmsParser.extractUpiRef(tx.rawText);

      String newMerchant = tx.merchant;
      String newCategory = tx.category ?? 'Other';

      if (!tx.isManual) {
        if (tx.sourceType == TransactionSourceType.notification) {
          newMerchant = MerchantNormaliser.normalise(tx.merchant);
          newCategory = CategoryRule.categorise(newMerchant, tx.rawText);
        } else if (AtmUtils.isAtmWithdrawal(tx.rawText)) {
          newMerchant = 'ATM withdrawal';
          newCategory = CategoryRule.cash;
        } else {
          final reparsed = SmsParser.parse(
            body: tx.rawText,
            sender: tx.sender ?? 'HDFCBK',
          );
          if (reparsed != null &&
              reparsed.merchant != MerchantNormaliser.unknownPayee &&
              !reparsed.merchant.contains('•')) {
            newMerchant = reparsed.merchant;
          } else {
            newMerchant = MerchantNormaliser.normalise(tx.merchant);
          }
          newCategory = CategoryRule.categorise(newMerchant, tx.rawText);
        }
        final rawVpa =
            tx.vpa ?? MerchantNormaliser.extractVpa(newMerchant, tx.rawText);
        final vpa = (rawVpa != null && !rawVpa.startsWith('•'))
            ? rawVpa.trim().toLowerCase()
            : null;
        if (vpa != null) {
          final alias = await getMerchantAlias(vpa);
          if (alias != null) {
            newMerchant = alias.displayName;
            if (alias.category != null && alias.category!.isNotEmpty) {
              newCategory = alias.category!;
            }
          }
        }
      }

      final newDedupeKey = HashUtils.computeDedupeKey(
        upiRef: newUpiRef,
        direction: tx.direction.value,
        amount: tx.amount,
        timestamp: tx.timestamp,
        sender: tx.sender,
        accountHint: tx.accountHint,
        sourceApp: tx.sourceApp,
        notificationKey: tx.notificationKey,
      );

      final effectiveVpa = tx.vpa ??
          (() {
            final extracted = MerchantNormaliser.extractVpa(tx.merchant, tx.rawText);
            return (extracted != null && !extracted.startsWith('•'))
                ? extracted
                : null;
          })();

      // Check if anything changed
      if (tx.upiRef != newUpiRef ||
          tx.dedupeHash != newDedupeKey ||
          tx.category != newCategory ||
          tx.merchant != newMerchant ||
          tx.vpa != effectiveVpa) {
        final existingConflict = await getByDedupeHash(newDedupeKey);
        if (existingConflict != null && existingConflict.id != tx.id) {
          ParserDiagnostics.recordMergedMigration(
            MergedMigrationRecord(
              id: tx.id ?? 0,
              amount: tx.amount,
              direction: tx.direction.value,
              timestamp: tx.timestamp,
              oldDedupeKey: tx.dedupeHash,
              newDedupeKey: newDedupeKey,
              collidedWithId: existingConflict.id,
            ),
          );
          if (tx.id != null) {
            await delete(tx.id!);
          }
        } else {
          await db.update(
            AppDatabase.tableTransactions,
            {
              'merchant': newMerchant,
              'upi_ref': newUpiRef,
              'dedupe_hash': newDedupeKey,
              'category': newCategory,
              'vpa': effectiveVpa,
            },
            where: 'id = ?',
            whereArgs: [tx.id],
          );
          updatedCount++;
        }
      }
    }

    // Pass 2: Apply second-pass duplicate merge rule (collapsing HDFC dual alerts etc.)
    final rowsForDedupe = await getAll();
    final mergeResult = DuplicateMergeRule.mergeDuplicates(rowsForDedupe);
    for (final droppedId in mergeResult.droppedIds) {
      final droppedRow = rowsForDedupe.firstWhere((r) => r.id == droppedId);
      ParserDiagnostics.recordMergedMigration(
        MergedMigrationRecord(
          id: droppedId,
          amount: droppedRow.amount,
          direction: droppedRow.direction.value,
          timestamp: droppedRow.timestamp,
          oldDedupeKey: droppedRow.dedupeHash,
          newDedupeKey: 'merged:duplicate_rule',
        ),
      );
      await delete(droppedId);
      updatedCount++;
    }

    for (final updatedTx in mergeResult.updatedTransactions) {
      if (updatedTx.id != null) {
        await _updateMergedRow(db, updatedTx);
        updatedCount++;
      }
    }

    // Pass 3: Classify transfers across all non-manual rows (including profile rules)
    final ctx = (userDisplayName != null || userAccounts != null)
        ? (
            displayName: userDisplayName,
            accounts: userAccounts ?? const <UserAccount>[],
          )
        : await _loadProfileContext();

    final refreshedRows = await getAll();
    final classified = TransferClassifier.classifyAll(
      refreshedRows,
      userDisplayName: ctx.displayName,
      userAccounts: ctx.accounts,
    );
    for (final tx in classified) {
      if (!tx.isManual) {
        final prev = refreshedRows.firstWhere((r) => r.id == tx.id);
        if (prev.kind != tx.kind) {
          await db.update(
            AppDatabase.tableTransactions,
            {'kind': tx.kind.value},
            where: 'id = ?',
            whereArgs: [tx.id],
          );
          updatedCount++;
        }
      }
    }

    if (updatedCount > 0) _notifyChanged();
    return updatedCount;
  }

  @override
  Future<int> count() async {
    final db = await _dbProvider.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM ${AppDatabase.tableTransactions}',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }
}

/// In-memory implementation of [TransactionRepository] for unit tests,
/// mocking, and fast desktop/CI execution without native SQLite binaries.
class InMemoryTransactionRepository implements TransactionRepository {
  final List<Transaction> _items = <Transaction>[];
  final Map<String, MerchantAlias> _aliases = <String, MerchantAlias>{};
  final ProfileRepository? _profileRepository;
  final StreamController<void> _changesController =
      StreamController<void>.broadcast();
  int _autoIncrementId = 1;

  InMemoryTransactionRepository({this._profileRepository});

  @override
  Future<MerchantAlias?> getMerchantAlias(String vpa) async {
    final normVpa = vpa.trim().toLowerCase();
    if (normVpa.isEmpty) return null;
    return _aliases[normVpa];
  }

  @override
  Future<int> saveMerchantAlias({
    required int transactionId,
    String? vpa,
    required String displayName,
    String? category,
  }) async {
    final cleanName = displayName.trim();
    if (cleanName.isEmpty) return 0;

    final cleanCat = category?.trim().isNotEmpty == true ? category!.trim() : null;
    final normVpa = vpa?.trim().toLowerCase();
    int updatedCount = 0;

    final idx = _items.indexWhere((tx) => tx.id == transactionId);
    if (idx != -1) {
      _items[idx] = _items[idx].copyWith(
        merchant: cleanName,
        category: cleanCat ?? _items[idx].category,
        vpa: (normVpa != null && normVpa.isNotEmpty) ? normVpa : _items[idx].vpa,
        isManual: true,
      );
      updatedCount++;
    }

    if (normVpa != null && normVpa.isNotEmpty) {
      _aliases[normVpa] = MerchantAlias(
        vpa: normVpa,
        displayName: cleanName,
        category: cleanCat,
      );

      for (int i = 0; i < _items.length; i++) {
        final item = _items[i];
        if (item.id == transactionId) continue;
        final itemVpa = item.vpa?.trim().toLowerCase();
        if (itemVpa == normVpa ||
            item.merchant.trim().toLowerCase() == normVpa) {
          _items[i] = item.copyWith(
            merchant: cleanName,
            category: cleanCat ?? item.category,
            vpa: normVpa,
            isManual: true,
          );
          updatedCount++;
        }
      }
    }

    if (updatedCount > 0 || (normVpa != null && normVpa.isNotEmpty)) {
      _notifyChanged();
    }
    return updatedCount;
  }

  @override
  Stream<void> get changes => _changesController.stream;

  void _notifyChanged() {
    if (!_changesController.isClosed) {
      _changesController.add(null);
    }
  }

  @override
  Future<bool> hasUpiRef(
    String upiRef, {
    TransactionDirection? direction,
  }) async {
    final cleanRef = upiRef.trim();
    if (cleanRef.isEmpty) return false;
    return _items.any(
      (tx) =>
          tx.upiRef == cleanRef &&
          (direction == null || tx.direction == direction),
    );
  }

  Future<({String? displayName, List<UserAccount> accounts})>
  _loadProfileContext() async {
    if (_profileRepository == null) {
      return (displayName: null, accounts: const <UserAccount>[]);
    }
    final profile = await _profileRepository.getProfile();
    final accounts = await _profileRepository.listAccounts();
    return (displayName: profile.displayName, accounts: accounts);
  }

  @override
  Future<int?> insert(Transaction transaction) async {
    var txToInsert = transaction;
    final extractedVpa = txToInsert.vpa ??
        MerchantNormaliser.extractVpa(txToInsert.merchant, txToInsert.rawText);
    final vpa = (extractedVpa != null && !extractedVpa.startsWith('•'))
        ? extractedVpa.trim().toLowerCase()
        : null;
    if (vpa != null && txToInsert.vpa != vpa) {
      txToInsert = txToInsert.copyWith(vpa: vpa);
    }
    if (!txToInsert.isManual && vpa != null) {
      final alias = _aliases[vpa];
      if (alias != null) {
        txToInsert = txToInsert.copyWith(
          merchant: alias.displayName,
          category: (alias.category != null && alias.category!.isNotEmpty)
              ? alias.category
              : txToInsert.category,
        );
      }
    }
    final ctx = await _loadProfileContext();

    // Classify with profile context
    if (!txToInsert.isManual && txToInsert.kind != TransactionKind.transfer) {
      final profileKind = TransferClassifier.classifySingle(
        txToInsert,
        userDisplayName: ctx.displayName,
        userAccounts: ctx.accounts,
      );
      if (profileKind == TransactionKind.transfer) {
        txToInsert = txToInsert.copyWith(kind: TransactionKind.transfer);
      }
    }

    // Ensure strict Avl Bal balance_paise is extracted before masking rawText
    if (txToInsert.balancePaise == null &&
        !txToInsert.isManual &&
        txToInsert.sourceType == TransactionSourceType.sms &&
        txToInsert.rawText.isNotEmpty) {
      final strictBal = SmsParser.extractAvailableBalancePaise(txToInsert.rawText);
      if (strictBal != null) {
        txToInsert = txToInsert.copyWith(balancePaise: strictBal);
      }
    }

    // Store only privacy-masked text
    txToInsert = txToInsert.copyWith(
      rawText: PrivacyMasker.maskRawText(txToInsert.rawText),
    );

    // Check exact dedupeHash collision (merge if cross-source so richer data survives)
    for (int i = 0; i < _items.length; i++) {
      final existing = _items[i];
      if (existing.dedupeHash == txToInsert.dedupeHash) {
        if (existing.sourceType != txToInsert.sourceType) {
          var merged = DuplicateMergeRule.mergePair(existing, txToInsert);
          if (!merged.isManual && merged.vpa != null && merged.vpa!.isNotEmpty) {
            final alias = await getMerchantAlias(merged.vpa!);
            if (alias != null) {
              merged = merged.copyWith(
                merchant: alias.displayName,
                category: (alias.category != null && alias.category!.isNotEmpty)
                    ? alias.category
                    : merged.category,
              );
            }
          }
          if (!merged.isManual && merged.kind != TransactionKind.transfer) {
            final mergedKind = TransferClassifier.classifySingle(
              merged,
              userDisplayName: ctx.displayName,
              userAccounts: ctx.accounts,
            );
            if (mergedKind == TransactionKind.transfer) {
              merged = merged.copyWith(kind: TransactionKind.transfer);
            }
          }
          _items[i] = merged;
          _notifyChanged();
        }
        return null;
      }
    }

    // Prevent fallback-hash SMS duplicates when live broadcast timestamp differs slightly from Inbox.DATE
    if (txToInsert.upiRef == null &&
        txToInsert.sourceType == TransactionSourceType.sms &&
        txToInsert.rawText.trim().isNotEmpty) {
      final alreadyExists = _items.any(
        (existing) =>
            existing.sourceType == TransactionSourceType.sms &&
            existing.upiRef == null &&
            existing.amount == txToInsert.amount &&
            existing.direction == txToInsert.direction &&
            existing.merchant == txToInsert.merchant &&
            (existing.accountHint ?? '') == (txToInsert.accountHint ?? '') &&
            (existing.sender ?? '') == (txToInsert.sender ?? '') &&
            existing.timestamp.difference(txToInsert.timestamp).abs() <=
                const Duration(minutes: 5),
      );
      if (alreadyExists) {
        return null;
      }
    }

    // Check cross-source duplicate within 120 seconds (same amount + direction)
    for (int i = 0; i < _items.length; i++) {
      final existing = _items[i];
      if (existing.sourceType != txToInsert.sourceType &&
          DuplicateMergeRule.isDuplicatePair(existing, txToInsert)) {
        var merged = DuplicateMergeRule.mergePair(existing, txToInsert);
        if (!merged.isManual && merged.vpa != null && merged.vpa!.isNotEmpty) {
          final alias = await getMerchantAlias(merged.vpa!);
          if (alias != null) {
            merged = merged.copyWith(
              merchant: alias.displayName,
              category: (alias.category != null && alias.category!.isNotEmpty)
                  ? alias.category
                  : merged.category,
            );
          }
        }
        if (!merged.isManual && merged.kind != TransactionKind.transfer) {
          final mergedKind = TransferClassifier.classifySingle(
            merged,
            userDisplayName: ctx.displayName,
            userAccounts: ctx.accounts,
          );
          if (mergedKind == TransactionKind.transfer) {
            merged = merged.copyWith(kind: TransactionKind.transfer);
          }
        }
        _items[i] = merged;
        _notifyChanged();
        return null;
      }
    }

    // Check for opposite-direction same-amount transfer within 24h
    if (!txToInsert.isManual && txToInsert.kind != TransactionKind.transfer) {
      for (int i = 0; i < _items.length; i++) {
        final existing = _items[i];
        if (existing.amount == txToInsert.amount &&
            existing.direction != txToInsert.direction &&
            existing.timestamp.difference(txToInsert.timestamp).abs() <=
                const Duration(hours: 24)) {
          txToInsert = txToInsert.copyWith(kind: TransactionKind.transfer);
          if (!existing.isManual) {
            _items[i] = existing.copyWith(kind: TransactionKind.transfer);
          }
          break;
        }
      }
    }

    final newId = _autoIncrementId++;
    final stored = txToInsert.copyWith(id: newId);
    _items.add(stored);
    _notifyChanged();
    return newId;
  }

  @override
  Future<int> updateCategory(int id, String category) async {
    final index = _items.indexWhere((tx) => tx.id == id);
    if (index != -1) {
      _items[index] = _items[index].copyWith(
        category: category,
        isManual: true,
      );
      _notifyChanged();
      return 1;
    }
    return 0;
  }

  @override
  Future<int> updateKind(int id, TransactionKind kind) async {
    final index = _items.indexWhere((tx) => tx.id == id);
    if (index != -1) {
      _items[index] = _items[index].copyWith(kind: kind, isManual: true);
      _notifyChanged();
      return 1;
    }
    return 0;
  }

  @override
  Future<List<Transaction>> getAll({int? limit, int? offset}) async {
    final sorted = List<Transaction>.from(_items)
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    Iterable<Transaction> result = sorted;
    if (offset != null) {
      result = result.skip(offset);
    }
    if (limit != null) {
      result = result.take(limit);
    }
    return result.toList();
  }

  @override
  Future<List<Transaction>> getByDateRange(DateTime start, DateTime end) async {
    final startMs = start.millisecondsSinceEpoch;
    final endMs = end.millisecondsSinceEpoch;

    final filtered = _items.where((tx) {
      final ms = tx.timestamp.millisecondsSinceEpoch;
      return ms >= startMs && ms <= endMs;
    }).toList();

    filtered.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return filtered;
  }

  @override
  Future<Transaction?> getById(int id) async {
    try {
      return _items.firstWhere((tx) => tx.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Transaction?> getByDedupeHash(String dedupeHash) async {
    try {
      return _items.firstWhere((tx) => tx.dedupeHash == dedupeHash);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> isDuplicate(String dedupeHash) async {
    return _items.any((tx) => tx.dedupeHash == dedupeHash);
  }

  @override
  Future<bool> delete(int id) async {
    final initialLen = _items.length;
    _items.removeWhere((tx) => tx.id == id);
    final changed = _items.length < initialLen;
    if (changed) _notifyChanged();
    return changed;
  }

  @override
  Future<int> deleteAllTransactions() async {
    final count = _items.length;
    _items.clear();
    if (count > 0) _notifyChanged();
    return count;
  }

  @override
  Future<void> resetAfterWipe() async {
    _items.clear();
    _aliases.clear();
    _autoIncrementId = 1;
    _notifyChanged();
  }

  @override
  Future<int> deleteSeedTransactions() async {
    final initialLen = _items.length;
    _items.removeWhere(
      (tx) =>
          tx.category == 'seed' ||
          tx.upiRef == '429811223344' ||
          tx.upiRef == '429855667788' ||
          tx.upiRef == '429899001122' ||
          tx.rawText.contains('XX9002 on 23-OCT-26'),
    );
    final removed = initialLen - _items.length;
    if (removed > 0) _notifyChanged();
    return removed;
  }

  @override
  Future<int> reparseStoredTransactions({
    String? userDisplayName,
    List<UserAccount>? userAccounts,
  }) async {
    int updatedCount = 0;
    final copy = List<Transaction>.from(_items);

    // Pass 1: Normalise names, extract secondary refs, and re-categorise Cash & merchants
    for (final tx in copy) {
      final newUpiRef = tx.upiRef ?? SmsParser.extractUpiRef(tx.rawText);

      String newMerchant = tx.merchant;
      String newCategory = tx.category ?? 'Other';

      if (!tx.isManual) {
        if (tx.sourceType == TransactionSourceType.notification) {
          newMerchant = MerchantNormaliser.normalise(tx.merchant);
          newCategory = CategoryRule.categorise(newMerchant, tx.rawText);
        } else if (AtmUtils.isAtmWithdrawal(tx.rawText)) {
          newMerchant = 'ATM withdrawal';
          newCategory = CategoryRule.cash;
        } else {
          final reparsed = SmsParser.parse(
            body: tx.rawText,
            sender: tx.sender ?? 'HDFCBK',
          );
          if (reparsed != null &&
              reparsed.merchant != MerchantNormaliser.unknownPayee &&
              !reparsed.merchant.contains('•')) {
            newMerchant = reparsed.merchant;
          } else {
            newMerchant = MerchantNormaliser.normalise(tx.merchant);
          }
          newCategory = CategoryRule.categorise(newMerchant, tx.rawText);
        }
        final rawVpa =
            tx.vpa ?? MerchantNormaliser.extractVpa(newMerchant, tx.rawText);
        final vpa = (rawVpa != null && !rawVpa.startsWith('•'))
            ? rawVpa.trim().toLowerCase()
            : null;
        if (vpa != null) {
          final alias = _aliases[vpa];
          if (alias != null) {
            newMerchant = alias.displayName;
            if (alias.category != null && alias.category!.isNotEmpty) {
              newCategory = alias.category!;
            }
          }
        }
      }

      final newDedupeKey = HashUtils.computeDedupeKey(
        upiRef: newUpiRef,
        direction: tx.direction.value,
        amount: tx.amount,
        timestamp: tx.timestamp,
        sender: tx.sender,
        accountHint: tx.accountHint,
        sourceApp: tx.sourceApp,
        notificationKey: tx.notificationKey,
      );

      final effectiveVpa = tx.vpa ??
          (() {
            final extracted = MerchantNormaliser.extractVpa(tx.merchant, tx.rawText);
            return (extracted != null && !extracted.startsWith('•'))
                ? extracted
                : null;
          })();

      if (tx.upiRef != newUpiRef ||
          tx.dedupeHash != newDedupeKey ||
          tx.category != newCategory ||
          tx.merchant != newMerchant ||
          tx.vpa != effectiveVpa) {
        final existingConflict = _items.any(
          (other) => other.id != tx.id && other.dedupeHash == newDedupeKey,
        );
        if (existingConflict) {
          final conflictTx = _items.firstWhere(
            (other) => other.id != tx.id && other.dedupeHash == newDedupeKey,
          );
          ParserDiagnostics.recordMergedMigration(
            MergedMigrationRecord(
              id: tx.id ?? 0,
              amount: tx.amount,
              direction: tx.direction.value,
              timestamp: tx.timestamp,
              oldDedupeKey: tx.dedupeHash,
              newDedupeKey: newDedupeKey,
              collidedWithId: conflictTx.id,
            ),
          );
          _items.removeWhere((other) => other.id == tx.id);
        } else {
          final index = _items.indexWhere((other) => other.id == tx.id);
          if (index != -1) {
            _items[index] = tx.copyWith(
              merchant: newMerchant,
              upiRef: newUpiRef,
              dedupeHash: newDedupeKey,
              category: newCategory,
              vpa: effectiveVpa,
            );
            updatedCount++;
          }
        }
      }
    }

    // Pass 2: Apply second-pass duplicate merge rule
    final mergeResult = DuplicateMergeRule.mergeDuplicates(_items);
    for (final droppedId in mergeResult.droppedIds) {
      final droppedRow = _items.firstWhere((r) => r.id == droppedId);
      ParserDiagnostics.recordMergedMigration(
        MergedMigrationRecord(
          id: droppedId,
          amount: droppedRow.amount,
          direction: droppedRow.direction.value,
          timestamp: droppedRow.timestamp,
          oldDedupeKey: droppedRow.dedupeHash,
          newDedupeKey: 'merged:duplicate_rule',
        ),
      );
      _items.removeWhere((r) => r.id == droppedId);
      updatedCount++;
    }

    for (final updatedTx in mergeResult.updatedTransactions) {
      final idx = _items.indexWhere((r) => r.id == updatedTx.id);
      if (idx != -1) {
        _items[idx] = updatedTx;
        updatedCount++;
      }
    }

    // Pass 3: Classify transfers across all non-manual items (including profile rules)
    final ctx = (userDisplayName != null || userAccounts != null)
        ? (
            displayName: userDisplayName,
            accounts: userAccounts ?? const <UserAccount>[],
          )
        : await _loadProfileContext();

    final classified = TransferClassifier.classifyAll(
      _items,
      userDisplayName: ctx.displayName,
      userAccounts: ctx.accounts,
    );
    for (int i = 0; i < classified.length; i++) {
      if (!_items[i].isManual) {
        if (_items[i].kind != classified[i].kind) {
          _items[i] = classified[i];
          updatedCount++;
        }
      }
    }

    if (updatedCount > 0) _notifyChanged();
    if (updatedCount > 0) _notifyChanged();
    return updatedCount;
  }

  @override
  Future<int> count() async {
    return _items.length;
  }
}
