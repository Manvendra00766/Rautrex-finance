import 'package:flutter/material.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/core/utils/date_format_utils.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/background_reliability_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/onboarding_screen.dart';

class PermissionsStatusScreen extends StatefulWidget {
  static const String notificationDisclosureText =
      'Rautrex reads notifications from GPay, PhonePe, Paytm, super.money and BHIM only, to record payment amounts. Notifications from other apps are never read. Data stays on your phone.';

  final SmsService smsService;
  final NotificationService? notificationService;
  final TransactionRepository? repository;
  final OnboardingService? onboardingService;
  final Future<BackfillResult?> Function()? onRunInitialBackfill;
  final Future<DateTime?> Function()? loadLastSyncTime;
  final VoidCallback? onPermissionsUpdated;

  const PermissionsStatusScreen({
    super.key,
    required this.smsService,
    this.notificationService,
    this.repository,
    this.onboardingService,
    this.onRunInitialBackfill,
    this.loadLastSyncTime,
    this.onPermissionsUpdated,
  });

  @override
  State<PermissionsStatusScreen> createState() =>
      _PermissionsStatusScreenState();
}

class _PermissionsStatusScreenState extends State<PermissionsStatusScreen>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  SmsPermissionStatus _smsStatus = const SmsPermissionStatus(
    granted: false,
    readGranted: false,
    receiveGranted: false,
    permanentlyDenied: false,
  );
  NotificationPermissionStatus _notificationStatus =
      const NotificationPermissionStatus(
    granted: false,
    permanentlyDenied: false,
  );
  bool _smsPromptedOnce = false;
  bool _notifPromptedOnce = false;
  bool _listenerEnabled = false;
  DateTime? _lastSyncTime;
  int? _transactionCount;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
    }
  }

  Future<void> _refreshStatus() async {
    var smsStatus = _smsStatus;
    var notifStatus = _notificationStatus;
    var listenerEnabled = false;
    DateTime? lastSync;
    int? txCount;

    try {
      try {
        smsStatus = await widget.smsService.checkPermissions();
      } catch (_) {}
      try {
        notifStatus = await widget.smsService.checkNotificationPermission();
      } catch (_) {}
      try {
        listenerEnabled = widget.notificationService != null
            ? await widget.notificationService!.isNotificationListenerEnabled()
            : false;
      } catch (_) {
        listenerEnabled = false;
      }

      if (widget.loadLastSyncTime != null) {
        try {
          lastSync = await widget.loadLastSyncTime!();
        } catch (_) {}
      } else if (widget.repository is SqliteTransactionRepository) {
        lastSync = await _readExistingBackfillTimestamp();
      }

      if (widget.repository != null) {
        try {
          txCount = await widget.repository!.count();
        } catch (_) {}
      }
    } finally {
      if (mounted) {
        setState(() {
          _smsStatus = smsStatus;
          _notificationStatus = notifStatus;
          _listenerEnabled = listenerEnabled;
          _lastSyncTime = lastSync;
          _transactionCount = txCount;
          _isLoading = false;
        });
      }
    }
  }

  Future<DateTime?> _readExistingBackfillTimestamp() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        AppDatabase.tableMetadata,
        where: 'key = ?',
        whereArgs: ['backfill_180d_completed'],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final val = rows.first['value'] as String?;
      return val != null ? DateTime.tryParse(val) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _fixSmsPermission() async {
    if (_smsPromptedOnce && _smsStatus.permanentlyDenied) {
      await widget.smsService.openAppSettings();
      await _refreshStatus();
      widget.onPermissionsUpdated?.call();
      return;
    }

    _smsPromptedOnce = true;
    final granted = await widget.smsService.requestPermissions();
    if (!granted && _smsStatus.permanentlyDenied) {
      await widget.smsService.openAppSettings();
    }
    await _refreshStatus();
    widget.onPermissionsUpdated?.call();
  }

  Future<void> _fixNotificationPermission() async {
    if (_notifPromptedOnce && _notificationStatus.permanentlyDenied) {
      await widget.smsService.openAppSettings();
      await _refreshStatus();
      return;
    }

    _notifPromptedOnce = true;
    final granted = await widget.smsService.requestNotificationPermission();
    if (!granted && _notificationStatus.permanentlyDenied) {
      await widget.smsService.openAppSettings();
    }
    await _refreshStatus();
  }

  Future<void> _fixNotificationListener() async {
    if (widget.notificationService == null) return;

    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Notification access'),
        content: const Text(
          PermissionsStatusScreen.notificationDisclosureText,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );

    if (proceed == true) {
      await widget.notificationService!.openNotificationListenerSettings();
      await _refreshStatus();
      widget.onPermissionsUpdated?.call();
    }
  }

  Future<void> _rerunSetup() async {
    final service = widget.onboardingService ??
        (widget.repository is InMemoryTransactionRepository
            ? InMemoryOnboardingService()
            : SqliteOnboardingService());
    await service.resetForRerun();
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (ctx) => OnboardingScreen(
          smsService: widget.smsService,
          notificationService:
              widget.notificationService ?? NotificationService(bindChannel: false),
          onboardingService: service,
          onRunInitialBackfill: widget.onRunInitialBackfill,
          initialStep: 1,
          isRerun: true,
          onFinished: () {
            Navigator.of(ctx).pop();
          },
        ),
      ),
    );
    await _refreshStatus();
    widget.onPermissionsUpdated?.call();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Permissions & data sources'),
      ),
      body: _isLoading
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              child: SilverShimmer(
                child: Column(
                  children: const [
                    ShimmerBox(height: 88, radius: 16),
                    SizedBox(height: 10),
                    ShimmerBox(height: 88, radius: 16),
                    SizedBox(height: 10),
                    ShimmerBox(height: 88, radius: 16),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _buildPermissionTile(
                  context,
                  icon: Icons.mark_email_read_outlined,
                  title: 'SMS read (READ_SMS)',
                  subtitle: 'Needed for bank SMS backfill',
                  statusLabel:
                      _smsStatus.readGranted ? 'Granted' : 'Not granted',
                  isGranted: _smsStatus.readGranted,
                  onFix: _smsStatus.readGranted ? null : _fixSmsPermission,
                ),
                const SizedBox(height: 10),
                _buildPermissionTile(
                  context,
                  icon: Icons.bolt_rounded,
                  title: 'SMS receive (RECEIVE_SMS)',
                  subtitle: 'Needed for live capture',
                  statusLabel:
                      _smsStatus.receiveGranted ? 'Granted' : 'Not granted',
                  isGranted: _smsStatus.receiveGranted,
                  onFix: _smsStatus.receiveGranted ? null : _fixSmsPermission,
                ),
                const SizedBox(height: 10),
                _buildPermissionTile(
                  context,
                  icon: Icons.notifications_active_outlined,
                  title: 'Notification access',
                  subtitle: widget.notificationService != null
                      ? 'Reads GPay, PhonePe, Paytm, super.money & BHIM notifications'
                      : 'Phase 6B notification listener is not built yet',
                  statusLabel: widget.notificationService != null
                      ? (_listenerEnabled ? 'Granted' : 'Not granted')
                      : 'Coming soon',
                  isGranted: widget.notificationService != null && _listenerEnabled,
                  isComingSoon: widget.notificationService == null,
                  onFix: (widget.notificationService != null && !_listenerEnabled)
                      ? _fixNotificationListener
                      : null,
                ),
                const SizedBox(height: 10),
                _buildPermissionTile(
                  context,
                  icon: Icons.notifications_outlined,
                  title: 'Notifications (Android 13+)',
                  subtitle: 'Needed for future alerts',
                  statusLabel: _notificationStatus.granted
                      ? 'Granted'
                      : 'Not granted',
                  isGranted: _notificationStatus.granted,
                  onFix: _notificationStatus.granted
                      ? null
                      : _fixNotificationPermission,
                ),
                const SizedBox(height: 10),
                ListTile(
                  key: const Key('permissions_background_reliability_tile'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.help_outline,
                    size: 20,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  title: const Text('Improve background reliability'),
                  subtitle: const Text(
                    'Instructions for keeping SMS capture active',
                  ),
                  trailing: const Icon(Icons.chevron_right_outlined),
                  onTap: () {
                    Navigator.push<void>(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => BackgroundReliabilityScreen(
                          smsService: widget.smsService,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('permissions_rerun_setup_button'),
                    onPressed: _rerunSetup,
                    icon: const Icon(Icons.restart_alt_outlined, size: 18),
                    label: const Text('Re-run setup'),
                  ),
                ),
                if (_lastSyncTime != null || _transactionCount != null) ...[
                  const SizedBox(height: 20),
                  PremiumCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Local Sync Summary',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_lastSyncTime != null)
                          _buildSummaryRow(
                            context,
                            'Last SMS sync',
                            DateFormatUtils.formatDateTime(_lastSyncTime!),
                          ),
                        if (_transactionCount != null)
                          _buildSummaryRow(
                            context,
                            'Transactions imported',
                            '$_transactionCount',
                          ),
                        const SizedBox(height: 4),
                        Text(
                          'All SMS parsing runs locally on your device.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildPermissionTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required String statusLabel,
    required bool isGranted,
    bool isComingSoon = false,
    String actionLabel = 'Fix',
    VoidCallback? onFix,
  }) {
    final c = context.colors;
    final theme = Theme.of(context);

    final Color chipBg;
    final Color chipFg;
    if (isComingSoon) {
      chipBg = c.surfaceSubtle;
      chipFg = c.textSecondary;
    } else if (isGranted) {
      chipBg = c.credit.withValues(alpha: 0.12);
      chipFg = c.credit;
    } else {
      chipBg = c.warningBg;
      chipFg = c.warning;
    }

    return PremiumCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: c.surfaceSubtle,
            child: Icon(
              icon,
              size: 18,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: chipBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: chipFg.withValues(alpha: 0.25),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        statusLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: chipFg,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (onFix != null)
                      FilledButton.tonal(
                        onPressed: onFix,
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          backgroundColor: c.accent,
                          foregroundColor: c.surface,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                        ),
                        child: Text(actionLabel),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(BuildContext context, String label, String value) {
    final c = context.colors;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: c.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: c.textPrimary,
              fontFeatures: AppTypography.tabularFeatures,
            ),
          ),
        ],
      ),
    );
  }
}
