import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:rautrex_test/features/profile/domain/pin_hasher.dart';

abstract class AppLockService {
  Future<bool> hasPinConfigured();
  Future<void> setPin(String pin);
  Future<bool> verifyPin(String pin);
  Future<void> clearSecurityData();

  Future<bool> isBiometricSupported();
  Future<bool> isBiometricEnabled();
  Future<void> setBiometricEnabled(bool enabled);
  Future<bool> authenticateWithBiometrics();

  Future<void> setFlagSecure(bool enabled);
}

class DeviceAppLockService implements AppLockService {
  static const String _keyPinSalt = 'rautrex_pin_salt';
  static const String _keyPinHash = 'rautrex_pin_hash';
  static const String _keyBiometricEnabled = 'rautrex_biometric_enabled';
  static const MethodChannel _securityChannel = MethodChannel(
    'com.rautrex.app/security_channel',
  );

  final FlutterSecureStorage _secureStorage;
  final LocalAuthentication _localAuth;

  DeviceAppLockService({
    FlutterSecureStorage? secureStorage,
    LocalAuthentication? localAuth,
  }) : _secureStorage =
           secureStorage ??
           const FlutterSecureStorage(
             aOptions: AndroidOptions(encryptedSharedPreferences: true),
           ),
       _localAuth = localAuth ?? LocalAuthentication();

  @override
  Future<bool> hasPinConfigured() async {
    try {
      final salt = await _secureStorage.read(key: _keyPinSalt);
      final hash = await _secureStorage.read(key: _keyPinHash);
      return salt != null && salt.isNotEmpty && hash != null && hash.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setPin(String pin) async {
    final salt = PinHasher.generateSalt();
    final hash = PinHasher.hashPin(pin, salt);
    await _secureStorage.write(key: _keyPinSalt, value: salt);
    await _secureStorage.write(key: _keyPinHash, value: hash);
  }

  @override
  Future<bool> verifyPin(String pin) async {
    try {
      final salt = await _secureStorage.read(key: _keyPinSalt);
      final hash = await _secureStorage.read(key: _keyPinHash);
      if (salt == null || hash == null) return false;
      return PinHasher.verifyPin(pin, salt, hash);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> clearSecurityData() async {
    try {
      await _secureStorage.delete(key: _keyPinSalt);
      await _secureStorage.delete(key: _keyPinHash);
      await _secureStorage.delete(key: _keyBiometricEnabled);
      await _secureStorage.deleteAll();
    } catch (_) {
      // Ignore secure storage cleanup failure on unsupported environments
    }
  }

  @override
  Future<bool> isBiometricSupported() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      return canCheck || isSupported;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isBiometricEnabled() async {
    try {
      final val = await _secureStorage.read(key: _keyBiometricEnabled);
      return val == 'true';
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setBiometricEnabled(bool enabled) async {
    await _secureStorage.write(
      key: _keyBiometricEnabled,
      value: enabled ? 'true' : 'false',
    );
  }

  @override
  Future<bool> authenticateWithBiometrics() async {
    try {
      return await _localAuth.authenticate(
        localizedReason: 'Unlock Rautrex',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setFlagSecure(bool enabled) async {
    try {
      await _securityChannel.invokeMethod<bool>(
        'setFlagSecure',
        <String, dynamic>{'enabled': enabled},
      );
    } catch (_) {
      // Ignored cleanly when running on non-Android/test environments
    }
  }
}

/// In-memory [AppLockService] for unit & widget tests without native plugins.
class InMemoryAppLockService implements AppLockService {
  String? _salt;
  String? _hash;
  bool _biometricEnabled = false;
  bool biometricSupportedValue;
  bool biometricAuthResult;
  bool flagSecureEnabled = false;

  InMemoryAppLockService({
    String? initialPin,
    this._biometricEnabled = false,
    this.biometricSupportedValue = true,
    this.biometricAuthResult = true,
  }) {
    if (initialPin != null) {
      final salt = PinHasher.generateSalt();
      _salt = salt;
      _hash = PinHasher.hashPin(initialPin, salt);
    }
  }

  @override
  Future<bool> hasPinConfigured() async => _salt != null && _hash != null;

  @override
  Future<void> setPin(String pin) async {
    final salt = PinHasher.generateSalt();
    _salt = salt;
    _hash = PinHasher.hashPin(pin, salt);
  }

  @override
  Future<bool> verifyPin(String pin) async {
    if (_salt == null || _hash == null) return false;
    return PinHasher.verifyPin(pin, _salt!, _hash!);
  }

  @override
  Future<void> clearSecurityData() async {
    _salt = null;
    _hash = null;
    _biometricEnabled = false;
  }

  @override
  Future<bool> isBiometricSupported() async => biometricSupportedValue;

  @override
  Future<bool> isBiometricEnabled() async => _biometricEnabled;

  @override
  Future<void> setBiometricEnabled(bool enabled) async {
    _biometricEnabled = enabled;
  }

  @override
  Future<bool> authenticateWithBiometrics() async => biometricAuthResult;

  @override
  Future<void> setFlagSecure(bool enabled) async {
    flagSecureEnabled = enabled;
  }
}
