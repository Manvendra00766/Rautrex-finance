import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/core/diagnostics/notification_diagnostics.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/utils/date_format_utils.dart';

/// Debug-only diagnostics screen listing up to the last 50 allowlisted
/// payment-app notifications (digits masked, amounts preserved) and parse status.
class NotificationDiagnosticsScreen extends StatefulWidget {
  final NotificationService notificationService;

  const NotificationDiagnosticsScreen({
    super.key,
    required this.notificationService,
  });

  @override
  State<NotificationDiagnosticsScreen> createState() =>
      _NotificationDiagnosticsScreenState();
}

class _NotificationDiagnosticsScreenState
    extends State<NotificationDiagnosticsScreen> {
  @override
  void initState() {
    super.initState();
    _loadPersisted();
  }

  Future<void> _loadPersisted() async {
    await widget.notificationService.diagnostics.ensureLoaded();
    if (mounted) {
      setState(() {});
    }
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Masked notification copied to clipboard. Paste into chat to diagnose.',
        ),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final diag = widget.notificationService.diagnostics;
    final records = diag.records;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notification Diagnostics'),
        actions: [
          if (records.isNotEmpty)
            IconButton(
              tooltip: 'Clear Notification Log',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                await diag.reset();
                if (mounted) setState(() {});
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  context,
                  title: 'Captured (Max 50)',
                  value: '${diag.totalCount}',
                  icon: Icons.notifications_active_outlined,
                  color: context.colors.transfer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricCard(
                  context,
                  title: 'Parsed OK',
                  value: '${diag.parsedCount}',
                  icon: Icons.check_circle_outlined,
                  color: context.colors.credit,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricCard(
                  context,
                  title: 'Not Parsed',
                  value: '${diag.unparsedCount}',
                  icon: Icons.help_outline_outlined,
                  color: diag.unparsedCount > 0
                      ? context.colors.warning
                      : context.colors.silverDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Recent Allowlisted Notifications (${records.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Digits masked',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (records.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 32,
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      size: 44,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No payment-app notifications recorded yet',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Allowlisted notifications from GPay, PhonePe, Paytm, super.money, and BHIM while the app is active appear here with digits masked.',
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
            ...records.map((rec) => _buildRecordCard(context, rec)),
        ],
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
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 6),
            Text(
              value,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordCard(
    BuildContext context,
    NotificationDiagnosticRecord rec,
  ) {
    final c = context.colors;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final statusBg = rec.parsed
        ? c.credit.withValues(alpha: 0.14)
        : c.warningBg;
    final statusFg = rec.parsed ? c.credit : c.warning;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          rec.appLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: statusBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          rec.parsed ? 'Parsed' : 'Not parsed',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: statusFg,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSoft,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: c.borderHairline, width: 1),
                        ),
                        child: Text(
                          rec.source.toUpperCase(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: c.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!rec.parsed &&
                          rec.reason != null &&
                          rec.reason!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.warningBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            rec.reason!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: c.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      Text(
                        DateFormatUtils.formatDateTime(rec.timestamp),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Copy Masked Notification',
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () => _copyToClipboard(rec.copyPayload),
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
              child: SelectableText(
                rec.copyPayload,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  height: 1.4,
                ),
              ),
            ),
            if (rec.parsedSummary != null) ...[
              const SizedBox(height: 8),
              Text(
                'Extracted: ${rec.parsedSummary}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: c.credit,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
