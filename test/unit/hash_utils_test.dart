import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/utils/hash_utils.dart';

void main() {
  group('HashUtils SHA-256 standard NIST vectors', () {
    test('hashes empty string correctly', () {
      expect(
        HashUtils.sha256Hex(''),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });

    test('hashes "abc" correctly', () {
      expect(
        HashUtils.sha256Hex('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('hashes longer sentence correctly', () {
      const input = 'The quick brown fox jumps over the lazy dog';
      expect(
        HashUtils.sha256Hex(input),
        'd7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592',
      );
    });
  });

  group('HashUtils computeDedupeKey', () {
    final now = DateTime(2026, 10, 25, 14, 30);

    test('uses UPI reference and direction as primary key when present', () {
      final key1 = HashUtils.computeDedupeKey(
        upiRef: '412345678901',
        direction: 'debit',
        amount: 25000,
        timestamp: now,
        sender: 'VM-HDFCBK',
      );

      final key2 = HashUtils.computeDedupeKey(
        upiRef: '412345678901',
        direction: 'debit',
        amount: 25000,
        timestamp: now.add(const Duration(seconds: 5)),
        sourceApp: 'com.google.android.apps.nbu.paisa.user',
      );

      // Even with different timestamps and raw text, UPI ref and debit direction matches!
      expect(key1, 'upi:412345678901:debit');
      expect(key1, equals(key2));
    });

    test('debit and credit with same UPI reference produce different dedupe keys', () {
      final debitKey = HashUtils.computeDedupeKey(
        upiRef: '412345678901',
        direction: 'debit',
        amount: 2000000,
        timestamp: now,
      );

      final creditKey = HashUtils.computeDedupeKey(
        upiRef: '412345678901',
        direction: 'credit',
        amount: 2000000,
        timestamp: now,
      );

      expect(debitKey, 'upi:412345678901:debit');
      expect(creditKey, 'upi:412345678901:credit');
      expect(debitKey, isNot(equals(creditKey)));
    });

    test('normalizes UPI reference casing and whitespace', () {
      final key = HashUtils.computeDedupeKey(
        upiRef: '  upi12345abc  ',
        direction: 'debit',
        amount: 1000,
        timestamp: now,
      );
      expect(key, 'upi:UPI12345ABC:debit');
    });

    test('falls back to SHA-256 hash when UPI reference is null or empty', () {
      final key1 = HashUtils.computeDedupeKey(
        upiRef: null,
        direction: 'debit',
        amount: 10000,
        timestamp: now,
        sender: 'VM-HDFCBK',
        accountHint: 'XX1234',
      );

      final key2 = HashUtils.computeDedupeKey(
        upiRef: '   ',
        direction: 'debit',
        amount: 10000,
        timestamp: now,
        sender: 'vm-hdfcbk',
        accountHint: 'xx1234',
      );

      expect(key1.startsWith('fallback:'), isTrue);
      expect(key1, equals(key2));
    });

    test('fallback key differs when amount, timestamp, or sender differs', () {
      final keyA = HashUtils.computeDedupeKey(
        upiRef: null,
        direction: 'debit',
        amount: 10000,
        timestamp: now,
        sender: 'VM-HDFCBK',
      );
      final keyB = HashUtils.computeDedupeKey(
        upiRef: null,
        direction: 'debit',
        amount: 20000,
        timestamp: now,
        sender: 'VM-HDFCBK',
      );
      final keyC = HashUtils.computeDedupeKey(
        upiRef: null,
        direction: 'debit',
        amount: 10000,
        timestamp: now,
        sender: 'JD-BOIIND-S',
      );
      expect(keyA, isNot(equals(keyB)));
      expect(keyA, isNot(equals(keyC)));
    });
  });
}
