import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/features/profile/domain/pin_hasher.dart';

void main() {
  group('PinHasher unit tests', () {
    test('validates 4-6 numeric digit PINs', () {
      expect(PinHasher.isValidPin('1234'), isTrue);
      expect(PinHasher.isValidPin('12345'), isTrue);
      expect(PinHasher.isValidPin('123456'), isTrue);

      expect(PinHasher.isValidPin('123'), isFalse);
      expect(PinHasher.isValidPin('1234567'), isFalse);
      expect(PinHasher.isValidPin('12a4'), isFalse);
      expect(PinHasher.isValidPin(''), isFalse);
    });

    test('hashes and verifies PIN correctly without storing plaintext', () {
      final salt = PinHasher.generateSalt();
      final hash = PinHasher.hashPin('2580', salt);

      expect(hash.length, 64);
      expect(hash.contains('2580'), isFalse);
      expect(PinHasher.verifyPin('2580', salt, hash), isTrue);
      expect(PinHasher.verifyPin('0000', salt, hash), isFalse);
      expect(PinHasher.verifyPin('2580', 'wrong_salt', hash), isFalse);
    });

    test('generates unique salts producing distinct hashes for identical PINs', () {
      final salt1 = PinHasher.generateSalt();
      final salt2 = PinHasher.generateSalt();
      expect(salt1, isNot(equals(salt2)));

      final hash1 = PinHasher.hashPin('4321', salt1);
      final hash2 = PinHasher.hashPin('4321', salt2);
      expect(hash1, isNot(equals(hash2)));
    });
  });
}
