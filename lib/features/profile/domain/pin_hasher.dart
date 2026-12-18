import 'dart:math';
import 'package:rautrex_test/core/utils/hash_utils.dart';

/// Pure Dart PIN validation, random salt generation, and salted SHA-256 hashing.
/// Never stores or logs plaintext PINs.
class PinHasher {
  PinHasher._();

  static const int minPinLength = 4;
  static const int maxPinLength = 6;

  /// Validates that [pin] consists strictly of 4 to 6 numeric digits.
  static bool isValidPin(String pin) {
    return RegExp(r'^\d{4,6}$').hasMatch(pin);
  }

  /// Generates a cryptographically secure random hex salt of [byteLength] bytes.
  static String generateSalt({int byteLength = 16, Random? random}) {
    final rng = random ?? Random.secure();
    final buffer = StringBuffer();
    for (int i = 0; i < byteLength; i++) {
      buffer.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Computes salted SHA-256 digest of [pin] with [salt] using [HashUtils.sha256Hex].
  static String hashPin(String pin, String salt) {
    if (!isValidPin(pin)) {
      throw ArgumentError('PIN must be 4 to 6 digits');
    }
    if (salt.isEmpty) {
      throw ArgumentError('Salt must not be empty');
    }
    return HashUtils.sha256Hex('rautrex_pin:$salt:$pin');
  }

  /// Verifies [pin] against [salt] and [expectedHash] using fixed-length comparison.
  static bool verifyPin(String pin, String salt, String expectedHash) {
    if (!isValidPin(pin) || salt.isEmpty || expectedHash.isEmpty) {
      return false;
    }
    final actual = hashPin(pin, salt);
    if (actual.length != expectedHash.length) return false;

    int diff = 0;
    for (int i = 0; i < actual.length; i++) {
      diff |= actual.codeUnitAt(i) ^ expectedHash.codeUnitAt(i);
    }
    return diff == 0;
  }
}
