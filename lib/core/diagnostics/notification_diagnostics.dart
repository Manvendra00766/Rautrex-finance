import 'package:flutter/foundation.dart';
import 'package:rautrex_test/core/diagnostics/diagnostics_store.dart';
import 'package:rautrex_test/core/diagnostics/parser_diagnostics.dart';
import 'package:rautrex_test/core/parser/notification_parser.dart';

class NotificationDiagnosticRecord {
  final String packageName;
  final String appLabel;
  final String maskedTitle;
  final String maskedText;
  final DateTime timestamp;
  final bool parsed;
  final String? parsedSummary;
  final String source; // 'live' or 'queue'
  final String? reason;

  const NotificationDiagnosticRecord({
    required this.packageName,
    required this.appLabel,
    required this.maskedTitle,
    required this.maskedText,
    required this.timestamp,
    required this.parsed,
    this.parsedSummary,
    this.source = 'live',
    this.reason,
  });

  String get copyPayload {
    final parts = <String>[
      '[$appLabel | $packageName | $source]',
      if (maskedTitle.isNotEmpty) 'Title: $maskedTitle',
      if (maskedText.isNotEmpty) 'Text: $maskedText',
      if (!parsed && reason != null && reason!.isNotEmpty) 'Reason: $reason',
    ];
    return parts.join('\n');
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'packageName': packageName,
      'appLabel': appLabel,
      'maskedTitle': maskedTitle,
      'maskedText': maskedText,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'parsed': parsed,
      'parsedSummary': parsedSummary,
      'source': source,
      'reason': reason,
    };
  }

  factory NotificationDiagnosticRecord.fromJson(Map<String, dynamic> map) {
    final pkg = map['packageName'] as String? ?? '';
    return NotificationDiagnosticRecord(
      packageName: pkg,
      appLabel: map['appLabel'] as String? ??
          NotificationDiagnostics.labelForPackage(pkg),
      maskedTitle: map['maskedTitle'] as String? ?? '',
      maskedText: map['maskedText'] as String? ?? '',
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (map['timestamp'] as num?)?.toInt() ?? 0,
      ),
      parsed: map['parsed'] as bool? ?? false,
      parsedSummary: map['parsedSummary'] as String?,
      source: map['source'] as String? ?? 'live',
      reason: map['reason'] as String?,
    );
  }
}

/// Debug-only ring buffer (max 50 entries) of masked allowlisted payment-app notifications.
class NotificationDiagnostics {
  static const int maxRecords = 50;

  DiagnosticsStore? _store;
  bool _loaded = false;
  final List<NotificationDiagnosticRecord> _records =
      <NotificationDiagnosticRecord>[];

  NotificationDiagnostics({DiagnosticsStore? store})
      : _store = store ?? (kDebugMode ? SqliteDiagnosticsStore() : null);

  void attachStore(DiagnosticsStore store) {
    _store = store;
    _loaded = false;
  }

  List<NotificationDiagnosticRecord> get records =>
      List<NotificationDiagnosticRecord>.unmodifiable(_records);

  int get totalCount => _records.length;
  int get parsedCount => _records.where((r) => r.parsed).length;
  int get unparsedCount => _records.where((r) => !r.parsed).length;

  Future<void> ensureLoaded() async {
    if (!kDebugMode || _loaded) return;
    _loaded = true;
    final store = _store;
    if (store == null) return;
    final rawList = await store.loadNotificationRecords();
    if (rawList.isEmpty) return;

    // Preserve any records already recorded in this session before load completed.
    final loaded = rawList.map(NotificationDiagnosticRecord.fromJson).toList();
    if (_records.isEmpty) {
      _records.addAll(loaded.take(maxRecords));
    } else {
      final combined = <NotificationDiagnosticRecord>[
        ..._records,
        ...loaded,
      ];
      _records
        ..clear()
        ..addAll(combined.take(maxRecords));
    }
  }

  Future<void> persist() async {
    if (!kDebugMode) return;
    final store = _store;
    if (store == null) return;
    await store.saveNotificationRecords(
      _records.take(maxRecords).map((r) => r.toJson()).toList(),
    );
  }

  void record({
    required String packageName,
    required String title,
    required String text,
    required DateTime timestamp,
    required bool parsed,
    String? parsedSummary,
    String source = 'live',
    String? reason,
  }) {
    if (!kDebugMode) return;
    if (!NotificationParser.allowedPackages.contains(packageName)) return;

    final entry = NotificationDiagnosticRecord(
      packageName: packageName,
      appLabel: labelForPackage(packageName),
      maskedTitle: ParserDiagnostics.maskDiagnosticText(title),
      maskedText: ParserDiagnostics.maskDiagnosticText(text),
      timestamp: timestamp,
      parsed: parsed,
      parsedSummary: parsedSummary,
      source: source,
      reason: reason,
    );

    _records.insert(0, entry);
    if (_records.length > maxRecords) {
      _records.removeRange(maxRecords, _records.length);
    }
    persist();
  }

  Future<void> reset() async {
    _records.clear();
    _loaded = true;
    if (kDebugMode) {
      await _store?.saveNotificationRecords(const <Map<String, dynamic>>[]);
    }
  }

  static String labelForPackage(String packageName) {
    switch (packageName) {
      case NotificationParser.gpayPackage:
        return 'GPay';
      case NotificationParser.phonePePackage:
        return 'PhonePe';
      case NotificationParser.paytmPackage:
        return 'Paytm';
      case NotificationParser.superMoneyPackage:
        return 'super.money';
      case NotificationParser.bhimPackage:
        return 'BHIM';
      default:
        return packageName;
    }
  }
}
