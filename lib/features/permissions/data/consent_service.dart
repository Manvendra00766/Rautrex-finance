import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';

class ConsentState {
  final String? version;
  final DateTime? consentAt;
  final bool ageConfirmed;

  const ConsentState({this.version, this.consentAt, this.ageConfirmed = false});

  static const ConsentState empty = ConsentState();

  bool get isGranted =>
      version != null &&
      version == kPrivacyPolicyVersion &&
      consentAt != null &&
      ageConfirmed;
}

/// Persists privacy policy consent & 18+ confirmation in both `app_metadata`
/// (Dart SQLite) and Android `SharedPreferences` (`rautrex_consent_prefs`) so
/// Kotlin background receivers can enforce the consent gate while the app is closed.
abstract class ConsentService {
  static const String keyConsentVersion = 'consent_version';
  static const String keyConsentAt = 'consent_at';
  static const String keyAgeConfirmed = 'age_confirmed';

  Future<ConsentState> getConsentState();
  Future<bool> hasValidConsent();

  Future<void> grantConsent({
    required bool ageConfirmed,
    String version = kPrivacyPolicyVersion,
    DateTime? timestamp,
  });

  /// Withdraws consent in both Dart metadata and native SharedPreferences without
  /// deleting existing stored transactions or settings.
  Future<void> withdrawConsent();

  /// Syncs cached SQLite consent flag to native SharedPreferences on launch.
  Future<void> syncConsentToNative();

  /// Clears consent state completely (used by full data wipe).
  Future<void> resetForWipe();
}

class SqliteConsentService implements ConsentService {
  static const MethodChannel _defaultChannel = MethodChannel(
    'rautrex/native_queue',
  );

  final AppDatabase _dbProvider;
  final MethodChannel _nativeChannel;

  SqliteConsentService({AppDatabase? dbProvider, MethodChannel? nativeChannel})
    : _dbProvider = dbProvider ?? AppDatabase.instance,
      _nativeChannel = nativeChannel ?? _defaultChannel;

  @override
  Future<ConsentState> getConsentState() async {
    try {
      final db = await _dbProvider.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        columns: ['key', 'value'],
        where: 'key IN (?, ?, ?)',
        whereArgs: [
          ConsentService.keyConsentVersion,
          ConsentService.keyConsentAt,
          ConsentService.keyAgeConfirmed,
        ],
      );
      if (rows.isEmpty) return ConsentState.empty;
      final map = <String, String>{};
      for (final row in rows) {
        final k = row['key'] as String?;
        final v = row['value'] as String?;
        if (k != null && v != null) {
          map[k] = v;
        }
      }
      final version = map[ConsentService.keyConsentVersion]?.trim();
      final rawAt = map[ConsentService.keyConsentAt]?.trim();
      final age = map[ConsentService.keyAgeConfirmed] == 'true';
      final parsedAt = rawAt != null && rawAt.isNotEmpty
          ? (DateTime.tryParse(rawAt) ??
                (int.tryParse(rawAt) != null
                    ? DateTime.fromMillisecondsSinceEpoch(int.parse(rawAt))
                    : null))
          : null;
      return ConsentState(
        version: version?.isEmpty == true ? null : version,
        consentAt: parsedAt,
        ageConfirmed: age,
      );
    } catch (_) {
      return ConsentState.empty;
    }
  }

  @override
  Future<bool> hasValidConsent() async {
    final state = await getConsentState();
    return state.isGranted;
  }

  @override
  Future<void> grantConsent({
    required bool ageConfirmed,
    String version = kPrivacyPolicyVersion,
    DateTime? timestamp,
  }) async {
    final effectiveAt = timestamp ?? DateTime.now();
    final db = await _dbProvider.database;
    await db.insert(AppDatabase.tableMetadata, {
      'key': ConsentService.keyConsentVersion,
      'value': version,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await db.insert(AppDatabase.tableMetadata, {
      'key': ConsentService.keyConsentAt,
      'value': effectiveAt.toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await db.insert(AppDatabase.tableMetadata, {
      'key': ConsentService.keyAgeConfirmed,
      'value': ageConfirmed ? 'true' : 'false',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    await _pushToNative(
      granted: ageConfirmed,
      version: version,
      consentAt: effectiveAt.toIso8601String(),
      ageConfirmed: ageConfirmed,
    );
  }

  Future<void> _deleteMetadataKeys() async {
    try {
      final db = await _dbProvider.database;
      await db.delete(
        AppDatabase.tableMetadata,
        where: 'key IN (?, ?, ?)',
        whereArgs: [
          ConsentService.keyConsentVersion,
          ConsentService.keyConsentAt,
          ConsentService.keyAgeConfirmed,
        ],
      );
    } catch (_) {
      // Non-fatal metadata delete guard
    }
  }

  @override
  Future<void> withdrawConsent() async {
    await _deleteMetadataKeys();

    await _pushToNative(
      granted: false,
      version: '',
      consentAt: '',
      ageConfirmed: false,
    );
  }

  @override
  Future<void> syncConsentToNative() async {
    final state = await getConsentState();
    await _pushToNative(
      granted: state.isGranted,
      version: state.version ?? '',
      consentAt: state.consentAt?.toIso8601String() ?? '',
      ageConfirmed: state.ageConfirmed,
    );
  }

  @override
  Future<void> resetForWipe() async {
    await _deleteMetadataKeys();
  }

  Future<void> _pushToNative({
    required bool granted,
    required String version,
    required String consentAt,
    required bool ageConfirmed,
  }) async {
    try {
      await _nativeChannel.invokeMethod<dynamic>(
        'setConsentState',
        <String, dynamic>{
          'granted': granted,
          'version': version,
          'consentAt': consentAt,
          'ageConfirmed': ageConfirmed,
        },
      );
    } catch (_) {
      // Safe on non-Android/test environments
    }
  }
}

class InMemoryConsentService implements ConsentService {
  ConsentState _state;
  bool nativeConsentMirrored;
  final MethodChannel? _nativeChannel;

  InMemoryConsentService({
    bool accepted = false,
    String version = kPrivacyPolicyVersion,
    DateTime? consentAt,
    bool ageConfirmed = false,
    this._nativeChannel,
  }) : _state = accepted
           ? ConsentState(
               version: version,
               consentAt: consentAt ?? DateTime(2026, 12, 16),
               ageConfirmed: true,
             )
           : ConsentState(
               version: version == kPrivacyPolicyVersion && !ageConfirmed
                   ? null
                   : version,
               consentAt: consentAt,
               ageConfirmed: ageConfirmed,
             ),
       nativeConsentMirrored = accepted;

  @override
  Future<ConsentState> getConsentState() async => _state;

  @override
  Future<bool> hasValidConsent() async => _state.isGranted;

  @override
  Future<void> grantConsent({
    required bool ageConfirmed,
    String version = kPrivacyPolicyVersion,
    DateTime? timestamp,
  }) async {
    final effectiveAt = timestamp ?? DateTime.now();
    _state = ConsentState(
      version: version,
      consentAt: effectiveAt,
      ageConfirmed: ageConfirmed,
    );
    nativeConsentMirrored = _state.isGranted;
    if (_nativeChannel != null) {
      try {
        await _nativeChannel.invokeMethod<dynamic>(
          'setConsentState',
          <String, dynamic>{
            'granted': _state.isGranted,
            'version': version,
            'consentAt': effectiveAt.toIso8601String(),
            'ageConfirmed': ageConfirmed,
          },
        );
      } catch (_) {}
    }
  }

  @override
  Future<void> withdrawConsent() async {
    _state = ConsentState.empty;
    nativeConsentMirrored = false;
    if (_nativeChannel != null) {
      try {
        await _nativeChannel.invokeMethod<dynamic>(
          'setConsentState',
          <String, dynamic>{
            'granted': false,
            'version': '',
            'consentAt': '',
            'ageConfirmed': false,
          },
        );
      } catch (_) {}
    }
  }

  @override
  Future<void> syncConsentToNative() async {
    nativeConsentMirrored = _state.isGranted;
  }

  @override
  Future<void> resetForWipe() async {
    _state = ConsentState.empty;
    nativeConsentMirrored = false;
  }
}
