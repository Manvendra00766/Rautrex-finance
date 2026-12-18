import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/core/diagnostics/parser_diagnostics.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/utils/date_format_utils.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

class ParserDiagnosticsScreen extends StatefulWidget {
  final SmsService smsService;
  final TransactionRepository repository;

  const ParserDiagnosticsScreen({
    super.key,
    required this.smsService,
    required this.repository,
  });

  @override
  State<ParserDiagnosticsScreen> createState() => _ParserDiagnosticsScreenState();
}

class _ParserDiagnosticsScreenState extends State<ParserDiagnosticsScreen> {
  bool _isScanning = false;
  bool _onlyHasAmount = false;

  @override
  void initState() {
    super.initState();
    _initDiagnostics();
  }

  Future<void> _initDiagnostics() async {
    final diag = widget.smsService.diagnostics;
    await diag.ensureLoaded();
    if (!mounted) return;
    if (!diag.hasStoredScan && diag.totalScanned == 0) {
      await _rescanInbox(showSnackbar: false);
    } else {
      setState(() {});
    }
  }

  Future<void> _rescanInbox({bool showSnackbar = true}) async {
    setState(() => _isScanning = true);
    await widget.smsService.runBackfill(
      days: 30,
      repository: widget.repository,
    );
    if (mounted) {
      setState(() => _isScanning = false);
      if (showSnackbar) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Inbox scan & diagnostics refreshed.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Masked SMS copied to clipboard. Paste into chat to diagnose.'),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final c = context.colors;
    final diag = widget.smsService.diagnostics;
    final filteredUnparsed = _onlyHasAmount
        ? diag.unparsedBankMessages
            .where((m) => ParserDiagnostics.hasAmountAndDirectionKeyword(m.maskedBody))
            .toList()
        : diag.unparsedBankMessages;
    final lastScannedText = diag.lastScannedAt != null
        ? 'Last scanned: ${DateFormatUtils.formatDateTime(diag.lastScannedAt!)}'
        : 'Last scanned: Never';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Parser Diagnostics'),
        actions: [
          IconButton(
            tooltip: 'Rescan Inbox (30 Days)',
            icon: _isScanning
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
            onPressed: _isScanning ? null : () => _rescanInbox(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              lastScannedText,
              key: const Key('parser_diag_last_scanned'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          // Diagnostic Metric Cards Grid
          Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  context,
                  title: 'Scanned SMS',
                  value: '${diag.totalScanned}',
                  icon: Icons.all_inbox_outlined,
                  color: context.colors.transfer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricCard(
                  context,
                  title: 'Bank Senders',
                  value: '${diag.bankSenderCount}',
                  icon: Icons.account_balance_outlined,
                  color: context.colors.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  context,
                  title: 'Parsed OK',
                  value: '${diag.parsedSuccessCount}',
                  icon: Icons.check_circle_outlined,
                  color: context.colors.credit,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricCard(
                  context,
                  title: 'Unparsed Bank',
                  value: '${diag.unparsedBankCount}',
                  icon: Icons.help_outline_outlined,
                  color: diag.unparsedBankCount > 0
                      ? context.colors.warning
                      : context.colors.silverDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  'Unparsed Bank Messages (${filteredUnparsed.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (diag.unparsedBankMessages.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Digits masked for privacy',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (diag.unparsedBankMessages.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                key: const Key('parser_diag_has_amount_chip'),
                label: Text(
                  'Has amount',
                  style: TextStyle(
                    color: _onlyHasAmount ? c.onAccent : c.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                selected: _onlyHasAmount,
                selectedColor: c.accent,
                checkmarkColor: c.onAccent,
                backgroundColor: c.surface,
                side: BorderSide(
                  color: _onlyHasAmount ? c.accent : c.silver,
                  width: 1,
                ),
                onSelected: (selected) {
                  setState(() => _onlyHasAmount = selected);
                },
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (filteredUnparsed.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
                child: Column(
                  children: [
                    Icon(
                      Icons.task_alt_outlined,
                      size: 44,
                      color: context.colors.credit,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _onlyHasAmount && diag.unparsedBankMessages.isNotEmpty
                          ? 'No Matching Amount Messages'
                          : 'No Unparsed Bank Messages',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _onlyHasAmount && diag.unparsedBankMessages.isNotEmpty
                          ? 'No unparsed messages contain both a currency amount and a debit/credit keyword.'
                          : (diag.totalScanned == 0
                              ? 'Tap the refresh button in the AppBar to scan your inbox.'
                              : 'All detected bank alerts were successfully parsed!'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else
            ...filteredUnparsed.map(
              (msg) => _buildUnparsedCard(context, msg),
            ),
          const SizedBox(height: 24),
          // Merged by migration section
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  'Merged by migration (${ParserDiagnostics.mergedMigrationRecords.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Debug Log',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ParserDiagnostics.mergedMigrationRecords.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                child: Center(
                  child: Text(
                    'No rows merged or deleted by migration.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            )
          else
            ...ParserDiagnostics.mergedMigrationRecords.map(
              (rec) => _buildMergedMigrationCard(context, rec),
            ),
        ],
      ),
    );
  }

  Widget _buildMergedMigrationCard(BuildContext context, MergedMigrationRecord rec) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDebit = rec.direction.toLowerCase() == 'debit';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (isDebit ? context.colors.debit : context.colors.credit)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Row #${rec.id} (${rec.direction.toUpperCase()})',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: isDebit ? context.colors.debit : context.colors.credit,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    DateFormatUtils.formatDateTime(rec.timestamp),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${rec.amount} paise (₹${(rec.amount / 100).toStringAsFixed(2)})',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Old Key: ${rec.maskedOldKey}',
                    style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'New Key: ${rec.maskedNewKey}',
                    style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                  ),
                  if (rec.collidedWithId != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Collided with Row ID: #${rec.collidedWithId}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: context.colors.warning,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnparsedCard(BuildContext context, UnparsedMessage msg) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          msg.sender,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      if (msg.skipReason != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: context.colors.warningBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            msg.skipReason!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: context.colors.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      Text(
                        DateFormatUtils.formatDateTime(msg.timestamp),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Copy Masked Text',
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () => _copyToClipboard(msg.maskedBody),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                msg.maskedBody,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
