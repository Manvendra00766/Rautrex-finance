import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;
import 'package:rautrex_test/core/diagnostics/diagnostics_store.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/utils/hash_utils.dart';
import 'package:rautrex_test/core/utils/privacy_masker.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

class _FakeV7Database implements Database {
  final List<String> ops = <String>[];
  final Set<String> transactionColumns = <String>{
    'id',
    'amount',
    'direction',
    'merchant',
    'account_hint',
    'timestamp',
    'raw_text',
    'source_type',
    'source',
    'category',
    'upi_ref',
    'dedupe_hash',
    'kind',
    'is_manual',
    'balance_paise',
    'source_app',
    'notification_key',
    'cross_source_matched',
  };

  final List<Map<String, Object?>> transactionsRows;
  final Map<String, String> metadataRows;

  _FakeV7Database({
    required this.transactionsRows,
    required this.metadataRows,
  });

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    ops.add('execute:$sql');
    final upper = sql.toUpperCase();
    if (upper.contains('DROP TABLE')) {
      throw StateError('Migration must preserve existing tables');
    }
    if (upper.contains('ALTER TABLE TRANSACTIONS ADD COLUMN SENDER')) {
      transactionColumns.add('sender');
    }
    if (upper.contains('ALTER TABLE TRANSACTIONS ADD COLUMN VPA')) {
      transactionColumns.add('vpa');
    }
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    if (sql.toUpperCase().startsWith('PRAGMA TABLE_INFO')) {
      return transactionColumns
          .map((c) => <String, Object?>{'name': c})
          .toList();
    }
    return <Map<String, Object?>>[];
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    ops.add('query:$table');
    if (table == AppDatabase.tableTransactions) {
      return transactionsRows.map((r) => Map<String, Object?>.from(r)).toList();
    }
    return <Map<String, Object?>>[];
  }

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    conflictAlgorithm,
  }) async {
    ops.add('update:$table:${values.keys.join(",")}');
    if (table != AppDatabase.tableTransactions) return 0;
    final id = whereArgs?.first as int?;
    if (id == null) return 0;
    int count = 0;
    for (final row in transactionsRows) {
      if (row['id'] == id) {
        row.addAll(values);
        count++;
      }
    }
    return count;
  }

  @override
  Future<int> delete(
    String table, {
    String? where,
    List<Object?>? whereArgs,
  }) async {
    ops.add('delete:$table');
    if (table == AppDatabase.tableTransactions) {
      final id = whereArgs?.first as int?;
      final before = transactionsRows.length;
      transactionsRows.removeWhere((r) => r['id'] == id);
      return before - transactionsRows.length;
    }
    if (table == AppDatabase.tableMetadata) {
      final before = metadataRows.length;
      metadataRows.removeWhere(
        (key, _) =>
            key == DiagnosticsStore.keyNotificationDiagnostics ||
            key == DiagnosticsStore.keyParserDiagnostics ||
            key.startsWith('debug_'),
      );
      return before - metadataRows.length;
    }
    return 0;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('PrivacyMasker', () {
    test('masks account numbers keeping only last 4 digits and masks 6+ digit UPI refs', () {
      const input =
          'HDFC Bank: Rs 450.00 debited from A/c 123456789012 via UPI:634023586564 on 06-12-26.';
      final masked = PrivacyMasker.maskRawText(input);

      expect(masked.contains('12345678'), isFalse);
      expect(masked.contains('9012'), isTrue);
      expect(masked.contains('A/c •9012'), isTrue);
      expect(masked.contains('634023586564'), isFalse);
      expect(masked.contains('UPI:•'), isTrue);
      expect(masked.contains('HDFC Bank'), isTrue);
      expect(masked.contains('debited'), isTrue);
    });

    test('preserves already masked XX account last 4 digits and card digits', () {
      const input =
          'A/c XXXXX4222 debited INR 89.00 on 06-12-26 thru UPI:634023586564. Card ending 445566778899.';
      final masked = PrivacyMasker.maskRawText(input);

      expect(masked.contains('4222'), isTrue);
      expect(masked.contains('8899'), isTrue);
      expect(masked.contains('44556677'), isFalse);
      expect(masked.contains('634023586564'), isFalse);
    });

    test('replaces VPA local parts with bullets while preserving handle', () {
      const input =
          'Paid to anamika.store@okicici (or 9876543210@ybl). UMN: 5dcfabe1fd7bb8a9e0634bcee10a5083@okhdfcbank';
      final masked = PrivacyMasker.maskRawText(input);

      expect(masked.contains('anamika'), isFalse);
      expect(masked.contains('9876543210'), isFalse);
      expect(masked.contains('5dcfabe1fd7bb8a9'), isFalse);
      expect(masked.contains('•••@okicici'), isTrue);
      expect(masked.contains('•••@ybl'), isTrue);
      expect(masked.contains('•••@okhdfcbank'), isTrue);
    });

    test('drops phone numbers completely while keeping bank keywords', () {
      const input =
          'Not You? Call 18002586161/SMS BLOCK UPI to 7308080808. Helpdesk +91 98765 43210 or 9876543210. Call 18001031906, -BOI';
      final masked = PrivacyMasker.maskRawText(input);

      expect(masked.contains('18002586161'), isFalse);
      expect(masked.contains('6161'), isFalse);
      expect(masked.contains('7308080808'), isFalse);
      expect(masked.contains('0808'), isFalse);
      expect(masked.contains('98765'), isFalse);
      expect(masked.contains('43210'), isFalse);
      expect(masked.contains('18001031906'), isFalse);
      expect(masked.contains('1906'), isFalse);
      expect(masked.contains('-BOI'), isTrue);
      expect(masked.contains('BLOCK UPI'), isTrue);
    });
  });

  group('Ingest privacy & strict balance invariants', () {
    test('SmsParser stores masked rawText and strict Avl Bal balancePaise only', () {
      const smsWithAvlBal =
          'Rs.32.00 debited A/c 112233445873 and credited to anamika@okicici via UPI Ref No 222387256713 on 08Dec26. Avl Bal INR 2,157.49. Call 18001031906, if not done by you. -BOI';
      final parsed = SmsParser.parse(body: smsWithAvlBal, sender: 'JD-BOIIND-S')!;

      expect(parsed.balancePaise, 215749);
      expect(parsed.upiRef, '222387256713');
      expect(parsed.merchant, 'anamika@okicici');
      expect(parsed.sender, 'JD-BOIIND-S');
      expect(parsed.rawText.contains('11223344'), isFalse);
      expect(parsed.rawText.contains('•5873'), isTrue);
      expect(parsed.rawText.contains('•••@okicici'), isTrue);
      expect(parsed.rawText.contains('222387256713'), isFalse);
      expect(parsed.rawText.contains('18001031906'), isFalse);

      const minBalOnlySms =
          'A/c XX1234 debited Rs.700.00 to Store. Min Bal Rs. 10000.00. Card Limit Rs. 50000.00';
      final parsedNoAvl = SmsParser.parse(body: minBalOnlySms, sender: 'VM-HDFCBK')!;
      expect(parsedNoAvl.balancePaise, isNull);
    });

    test('NotificationParser stores masked rawText and hashed notificationKey without plaintext', () {
      final tx = NotificationParser.parse(
        package: NotificationParser.gpayPackage,
        title: 'Paid ₹49.00',
        text: 'Paid ₹49.00 to rahul@okaxis Ref 998877665544',
        timestamp: DateTime(2026, 12, 16, 12, 0),
      )!;

      expect(tx.amount, 4900);
      expect(tx.upiRef, '998877665544');
      expect(tx.rawText.contains('rahul@okaxis'), isFalse);
      expect(tx.rawText.contains('•••@okaxis'), isTrue);
      expect(tx.rawText.contains('998877665544'), isFalse);
      expect(tx.notificationKey!.contains('rahul'), isFalse);
      expect(tx.notificationKey!.contains('998877665544'), isFalse);
    });
  });

  group('DB v7 -> v8 privacy hardening migration', () {
    test('fills balance_paise first, recomputes dedupe_hash without raw_text, masks raw_text, and clears diagnostics', () async {
      expect(AppDatabase.databaseVersion, greaterThanOrEqualTo(8));

      final ts1 = DateTime(2026, 12, 10, 14, 0).millisecondsSinceEpoch;
      final ts2 = DateTime(2026, 12, 11, 16, 0).millisecondsSinceEpoch;

      final legacyRaw1 =
          'HDFC Bank: Rs 450.00 debited from A/c 123456788910 to rohit@okicici Ref 634011223344. Call 18001031906. Avl Bal INR 12,345.67';
      final legacyRaw2 =
          'Alert: INR 500.00 spent on HDFC Bank Card ending 6789 at FLIPKART on 11-12-26. Call +91 98765 43210.';

      final fakeDb = _FakeV7Database(
        transactionsRows: [
          {
            'id': 1,
            'amount': 45000,
            'direction': 'debit',
            'merchant': 'rohit@okicici',
            'account_hint': null,
            'timestamp': ts1,
            'raw_text': legacyRaw1,
            'source_type': 'sms',
            'source': 'receiver',
            'category': 'Food',
            'upi_ref': null,
            'dedupe_hash': 'fallback:oldhash1',
            'kind': 'spend',
            'is_manual': 0,
            'balance_paise': null,
            'source_app': null,
            'notification_key': null,
            'cross_source_matched': 0,
          },
          {
            'id': 2,
            'amount': 50000,
            'direction': 'debit',
            'merchant': 'FLIPKART',
            'account_hint': '6789',
            'timestamp': ts2,
            'raw_text': legacyRaw2,
            'source_type': 'sms',
            'source': 'backfill',
            'category': 'Shopping',
            'upi_ref': null,
            'dedupe_hash': 'fallback:oldhash_with_rawtext',
            'kind': 'spend',
            'is_manual': 0,
            'balance_paise': null,
            'source_app': null,
            'notification_key': null,
            'cross_source_matched': 0,
          },
        ],
        metadataRows: {
          DiagnosticsStore.keyNotificationDiagnostics: '[{"maskedText":"foo"}]',
          DiagnosticsStore.keyParserDiagnostics: '{"totalScanned":10}',
          'onboarding_completed': 'true',
        },
      );

      await AppDatabase.instance.upgradeForTesting(fakeDb, 7, 8);

      // Step order check: balance_paise update MUST precede raw_text update,
      // and dedupe_hash update MUST precede raw_text update, and diagnostics clear happens cleanly.
      final idxBalUpdate = fakeDb.ops.indexWhere((o) => o == 'update:transactions:balance_paise');
      final idxDedupeUpdate = fakeDb.ops.indexWhere((o) => o.contains('dedupe_hash'));
      final idxMaskUpdate = fakeDb.ops.indexWhere((o) => o == 'update:transactions:raw_text');
      final idxDiagDelete = fakeDb.ops.indexWhere((o) => o == 'delete:app_metadata');

      expect(idxBalUpdate, greaterThanOrEqualTo(0));
      expect(idxDedupeUpdate, greaterThanOrEqualTo(0));
      expect(idxMaskUpdate, greaterThanOrEqualTo(0));
      expect(idxDiagDelete, greaterThanOrEqualTo(0));
      expect(idxBalUpdate, lessThan(idxMaskUpdate));
      expect(idxDedupeUpdate, lessThan(idxMaskUpdate));
      expect(idxMaskUpdate, lessThan(idxDiagDelete));

      // Row 1 assertions
      final row1 = fakeDb.transactionsRows[0];
      expect(row1['balance_paise'], 1234567); // filled strictly from Avl Bal
      expect(row1['upi_ref'], '634011223344');
      expect(row1['account_hint'], 'XX8910');
      expect(row1['dedupe_hash'], 'upi:634011223344:debit');
      final masked1 = row1['raw_text'] as String;
      expect(masked1.contains('12345678'), isFalse);
      expect(masked1.contains('8910'), isTrue);
      expect(masked1.contains('rohit@okicici'), isFalse);
      expect(masked1.contains('•••@okicici'), isTrue);
      expect(masked1.contains('634011223344'), isFalse);
      expect(masked1.contains('18001031906'), isFalse);

      // Row 2 fallback dedupe_hash matches HashUtils.computeDedupeKey without rawText!
      final row2 = fakeDb.transactionsRows[1];
      final expectedHash2 = HashUtils.computeDedupeKey(
        upiRef: null,
        direction: 'debit',
        amount: 50000,
        timestamp: DateTime.fromMillisecondsSinceEpoch(ts2),
        accountHint: '6789',
      );
      expect(row2['dedupe_hash'], expectedHash2);
      expect((row2['raw_text'] as String).contains('98765'), isFalse);

      // Post-v8 model reconstruction preserves Transaction dedupe without raw_text
      final tx1 = Transaction.fromMap(row1);
      final tx2 = Transaction.fromMap(row2);
      expect(tx1.dedupeHash, 'upi:634011223344:debit');
      expect(tx2.dedupeHash, expectedHash2);

      // Diagnostics metadata deleted, non-diagnostics metadata intact
      expect(row1['vpa'], 'rohit@okicici');
      expect(fakeDb.metadataRows.containsKey(DiagnosticsStore.keyNotificationDiagnostics), isFalse);
      expect(fakeDb.metadataRows.containsKey(DiagnosticsStore.keyParserDiagnostics), isFalse);
      expect(fakeDb.metadataRows['onboarding_completed'], 'true');
    });

    test('v7 -> v8 migration extracts account_hint and upi_ref for A/cXX####, Ac XX####, and A/c <long> before masking raw_text', () async {
      expect(SmsParser.extractAccountSuffix('Rs.32 debited A/cXX5873'), '5873');
      expect(SmsParser.extractAccountSuffix('BOI Rs.700 Credited Ac XX4589'), '4589');
      expect(SmsParser.extractAccountSuffix('Debited from A/c 123456789012'), '9012');

      final ts = DateTime(2026, 12, 12, 10, 0).millisecondsSinceEpoch;
      final fakeDb = _FakeV7Database(
        transactionsRows: [
          {
            'id': 1,
            'amount': 3200,
            'direction': 'debit',
            'merchant': 'Delhi Metro',
            'account_hint': null,
            'timestamp': ts,
            'raw_text': 'Rs.32.00 debited A/cXX5873 and credited to Delhi Metro via UPI Ref No 222387256713 on 08Dec26.',
            'source_type': 'sms',
            'source': 'backfill',
            'category': 'Transport',
            'upi_ref': null,
            'dedupe_hash': 'fallback:old1',
            'kind': 'spend',
            'is_manual': 0,
            'balance_paise': null,
            'source_app': null,
            'notification_key': null,
            'cross_source_matched': 0,
          },
          {
            'id': 2,
            'amount': 70000,
            'direction': 'credit',
            'merchant': 'UPI credit',
            'account_hint': null,
            'timestamp': ts + 1000,
            'raw_text': 'BOI - Rs.700.00 Credited to your Ac XX4589 on 09-12-26 by UPI ref No.634310574857.Avl Bal 2157.49',
            'source_type': 'sms',
            'source': 'backfill',
            'category': 'Income',
            'upi_ref': null,
            'dedupe_hash': 'fallback:old2',
            'kind': 'income',
            'is_manual': 0,
            'balance_paise': null,
            'source_app': null,
            'notification_key': null,
            'cross_source_matched': 0,
          },
          {
            'id': 3,
            'amount': 15000,
            'direction': 'debit',
            'merchant': 'vendor@okicici',
            'account_hint': null,
            'timestamp': ts + 2000,
            'raw_text': 'Sent Rs.150.00 From HDFC Bank A/c 123456789012 To vendor@okicici On 12/12/26 Ref 634055667788',
            'source_type': 'sms',
            'source': 'receiver',
            'category': 'Other',
            'upi_ref': null,
            'dedupe_hash': 'fallback:old3',
            'kind': 'spend',
            'is_manual': 0,
            'balance_paise': null,
            'source_app': null,
            'notification_key': null,
            'cross_source_matched': 0,
          },
        ],
        metadataRows: <String, String>{},
      );

      await AppDatabase.instance.upgradeForTesting(fakeDb, 7, 8);

      expect(fakeDb.transactionsRows[0]['account_hint'], 'XX5873');
      expect(fakeDb.transactionsRows[0]['upi_ref'], '222387256713');
      expect((fakeDb.transactionsRows[0]['raw_text'] as String).contains('222387256713'), isFalse);

      expect(fakeDb.transactionsRows[1]['account_hint'], 'XX4589');
      expect(fakeDb.transactionsRows[1]['upi_ref'], '634310574857');
      expect(fakeDb.transactionsRows[1]['balance_paise'], 215749);

      expect(fakeDb.transactionsRows[2]['account_hint'], 'XX9012');
      expect(fakeDb.transactionsRows[2]['upi_ref'], '634055667788');
      expect(fakeDb.transactionsRows[2]['vpa'], 'vendor@okicici');
      expect((fakeDb.transactionsRows[2]['raw_text'] as String).contains('12345678'), isFalse);
      expect((fakeDb.transactionsRows[2]['raw_text'] as String).contains('9012'), isTrue);
    });
  });
}
