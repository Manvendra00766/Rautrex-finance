import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/services/sms_service.dart';

class SmsPermissionRationaleScreen extends StatefulWidget {
  final SmsService smsService;
  final VoidCallback onPermissionGranted;

  const SmsPermissionRationaleScreen({
    super.key,
    required this.smsService,
    required this.onPermissionGranted,
  });

  static Future<void> show(
    BuildContext context, {
    required SmsService smsService,
    required VoidCallback onPermissionGranted,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => SmsPermissionRationaleScreen(
        smsService: smsService,
        onPermissionGranted: onPermissionGranted,
      ),
    );
  }

  @override
  State<SmsPermissionRationaleScreen> createState() =>
      _SmsPermissionRationaleScreenState();
}

class _SmsPermissionRationaleScreenState
    extends State<SmsPermissionRationaleScreen> {
  bool _isChecking = true;
  SmsPermissionStatus? _status;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    setState(() => _isChecking = true);
    final status = await widget.smsService.checkPermissions();
    if (mounted) {
      setState(() {
        _status = status;
        _isChecking = false;
      });
      if (status.granted) {
        widget.onPermissionGranted();
        Navigator.pop(context);
      }
    }
  }

  Future<void> _handlePermissionAction() async {
    if (_status?.permanentlyDenied == true) {
      await widget.smsService.openAppSettings();
      // After returning from settings, user can tap check again or resume
      await _refreshStatus();
      return;
    }

    final granted = await widget.smsService.requestPermissions();
    if (mounted) {
      if (granted) {
        widget.onPermissionGranted();
        Navigator.pop(context);
      } else {
        await _refreshStatus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isPermanent = _status?.permanentlyDenied == true;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // Header icon
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.mark_email_read_rounded,
                  size: 32,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Automated SMS Tracking',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Rautrex tracks your UPI and online transactions automatically by detecting bank SMS alerts with zero manual entry.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            // Rationale Feature Points
            _buildRationalePoint(
              context,
              icon: Icons.history_rounded,
              title: 'Import Past 30 Days (READ_SMS)',
              subtitle:
                  'Performs a one-time scan of past bank alerts to backfill your recent spending history.',
            ),
            const SizedBox(height: 16),
            _buildRationalePoint(
              context,
              icon: Icons.bolt_rounded,
              title: 'Live Payment Capture (RECEIVE_SMS)',
              subtitle:
                  'Detects new UPI, debit, and credit alerts in real time as soon as they arrive on your phone.',
            ),
            const SizedBox(height: 16),
            _buildRationalePoint(
              context,
              icon: Icons.verified_user_rounded,
              title: '100% On-Device & Private',
              subtitle:
                  'Personal chats are ignored. No financial data leaves your phone or connects to external servers.',
            ),
            const SizedBox(height: 24),
            if (isPermanent)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.colors.warningBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.colors.warningBorder),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: context.colors.warning),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Permission was declined previously. Please enable SMS permissions in App Settings.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            // Primary Action Button
            FilledButton.icon(
              onPressed: _isChecking ? null : _handlePermissionAction,
              icon: Icon(isPermanent ? Icons.settings_rounded : Icons.check_circle_rounded),
              label: Text(isPermanent ? 'Open App Settings' : 'Enable Automatic Tracking'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Not Now'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRationalePoint(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: colorScheme.primary),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
