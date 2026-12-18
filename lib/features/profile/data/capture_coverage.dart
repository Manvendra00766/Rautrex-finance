import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';

class BankCaptureCoverage {
  final String label;
  final int smsOnlyCount;
  final int notificationOnlyCount;
  final int bothCount;

  const BankCaptureCoverage({
    required this.label,
    required this.smsOnlyCount,
    required this.notificationOnlyCount,
    required this.bothCount,
  });

  int get totalCount => smsOnlyCount + notificationOnlyCount + bothCount;

  double get notificationOnlyShare =>
      totalCount == 0 ? 0.0 : notificationOnlyCount / totalCount;

  int get notificationOnlyPercent => (notificationOnlyShare * 100).round();
}

class CaptureCoverageReport {
  final List<BankCaptureCoverage> rows;
  final BankCaptureCoverage total;

  const CaptureCoverageReport({
    required this.rows,
    required this.total,
  });

  bool get isEmpty => total.totalCount == 0;
}

/// Computes strictly on-device capture source statistics over the last 30 days
/// using existing transaction columns (`source_type`, `cross_source_matched`,
/// `account_hint`, `sender`) and configured user accounts.
class CaptureCoverageCalculator {
  CaptureCoverageCalculator._();

  static const int defaultLookbackDays = 30;

  static CaptureCoverageReport compute({
    required Iterable<Transaction> transactions,
    List<UserAccount> userAccounts = const <UserAccount>[],
    DateTime? now,
    int lookbackDays = defaultLookbackDays,
  }) {
    final effectiveNow = now ?? DateTime.now();
    final cutoff = effectiveNow.subtract(Duration(days: lookbackDays));

    final accountBankBySuffix = <String, String>{};
    for (final acct in userAccounts) {
      final suffix = acct.suffix.trim();
      final bank = acct.bankName.trim();
      if (suffix.isNotEmpty && bank.isNotEmpty) {
        accountBankBySuffix.putIfAbsent(suffix, () => bank);
      }
    }

    final buckets =
        <String, ({String label, int smsOnly, int notifOnly, int both})>{};

    var totalSmsOnly = 0;
    var totalNotifOnly = 0;
    var totalBoth = 0;

    for (final tx in transactions) {
      if (tx.isManual) continue;
      if (tx.category?.trim().toLowerCase() == 'seed') continue;
      if (tx.timestamp.isBefore(cutoff)) continue;

      final label = _resolveBankLabel(tx, accountBankBySuffix);
      final key = label.toLowerCase();
      final prev =
          buckets[key] ?? (label: label, smsOnly: 0, notifOnly: 0, both: 0);

      if (tx.hasMergedCrossSource) {
        buckets[key] = (
          label: prev.label,
          smsOnly: prev.smsOnly,
          notifOnly: prev.notifOnly,
          both: prev.both + 1,
        );
        totalBoth++;
      } else if (tx.sourceType == TransactionSourceType.notification) {
        buckets[key] = (
          label: prev.label,
          smsOnly: prev.smsOnly,
          notifOnly: prev.notifOnly + 1,
          both: prev.both,
        );
        totalNotifOnly++;
      } else {
        buckets[key] = (
          label: prev.label,
          smsOnly: prev.smsOnly + 1,
          notifOnly: prev.notifOnly,
          both: prev.both,
        );
        totalSmsOnly++;
      }
    }

    final rows = buckets.values
        .map(
          (b) => BankCaptureCoverage(
            label: b.label,
            smsOnlyCount: b.smsOnly,
            notificationOnlyCount: b.notifOnly,
            bothCount: b.both,
          ),
        )
        .toList()
      ..sort((a, b) {
        final cmp = b.totalCount.compareTo(a.totalCount);
        if (cmp != 0) return cmp;
        return a.label.compareTo(b.label);
      });

    return CaptureCoverageReport(
      rows: rows,
      total: BankCaptureCoverage(
        label: 'Total',
        smsOnlyCount: totalSmsOnly,
        notificationOnlyCount: totalNotifOnly,
        bothCount: totalBoth,
      ),
    );
  }

  static String _resolveBankLabel(
    Transaction tx,
    Map<String, String> accountBankBySuffix,
  ) {
    final suffix = tx.accountSuffix;
    final senderBank = (tx.sender != null && tx.sender!.trim().isNotEmpty)
        ? SmsParser.extractBankLabel(tx.sender!)
        : null;
    final mappedBank = suffix != null ? accountBankBySuffix[suffix] : null;
    final bankName = mappedBank ?? senderBank;

    if (bankName != null && suffix != null) {
      return '$bankName (XX$suffix)';
    }
    if (bankName != null) {
      return bankName;
    }
    if (suffix != null) {
      return 'Account XX$suffix';
    }
    return 'Payment apps (no SMS bank)';
  }
}
