import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';

class _FakeV3Database implements Database {
  final List<String> executedSql = <String>[];
  final Set<String> transactionColumns = <String>{
    'id',
    'amount',
    'direction',
    'merchant',
    'account_hint',
    'timestamp',
    'raw_text',
    'source_type',
    'category',
    'upi_ref',
    'dedupe_hash',
    'kind',
    'is_manual',
  };

  final List<Map<String, dynamic>> existingRows = <Map<String, dynamic>>[
    {
      'id': 1,
      'amount': 45000,
      'direction': 'debit',
      'merchant': 'Swiggy',
      'timestamp': 1761382800000,
      'raw_text': 'HDFC Bank: Rs 450 debited',
      'source_type': 'sms',
      'dedupe_hash': 'upi:111111111111:debit',
    },
    {
      'id': 2,
      'amount': 129900,
      'direction': 'debit',
      'merchant': 'Amazon',
      'timestamp': 1761469200000,
      'raw_text': 'ICICI Bank: Rs 1299 debited',
      'source_type': 'sms',
      'dedupe_hash': 'upi:222222222222:debit',
    },
  ];

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    if (sql.contains('PRAGMA table_info(transactions)')) {
      return transactionColumns
          .map((c) => <String, Object?>{'name': c})
          .toList();
    }
    return <Map<String, Object?>>[];
  }

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    executedSql.add(sql);
    final upper = sql.toUpperCase();
    if (upper.contains('DROP TABLE')) {
      throw StateError('Migration must preserve existing tables and data');
    }
    if (upper.contains('ALTER TABLE TRANSACTIONS ADD COLUMN SOURCE')) {
      transactionColumns.add('source');
      for (final row in existingRows) {
        row['source'] = 'sms';
      }
    }
    if (upper.contains('UPDATE TRANSACTIONS SET SOURCE')) {
      for (final row in existingRows) {
        row['source'] = row['source_type'] ?? 'sms';
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('DB v3 -> v4 migration tests', () {
    test('upgrades v3 schema to v4 adding source column defaulting to sms while keeping all rows', () async {
      expect(AppDatabase.databaseVersion, greaterThanOrEqualTo(4));

      final fakeDb = _FakeV3Database();
      expect(fakeDb.transactionColumns.contains('source'), isFalse);

      await AppDatabase.instance.upgradeForTesting(fakeDb, 3, 4);

      expect(fakeDb.transactionColumns.contains('source'), isTrue);
      expect(fakeDb.existingRows.length, 2);
      for (final row in fakeDb.existingRows) {
        expect(row['source'], 'sms');
        final tx = Transaction.fromMap(row);
        expect(tx.sourceType, TransactionSourceType.sms);
        expect(tx.source, 'sms');
      }
    });

    test('Transaction toMap and fromMap preserve source field for sms and notification', () {
      final notifTx = Transaction(
        id: 5,
        amount: 25000,
        direction: TransactionDirection.debit,
        merchant: 'Zomato',
        timestamp: DateTime(2026, 12, 1, 10, 0),
        rawText: 'Paid ₹250 to Zomato',
        sourceType: TransactionSourceType.notification,
      );

      final map = notifTx.toMap();
      expect(map['source'], 'notification');
      expect(map['source_type'], 'notification');

      final roundTrip = Transaction.fromMap(map);
      expect(roundTrip.sourceType, TransactionSourceType.notification);
      expect(roundTrip.source, 'notification');
    });
  });
}
