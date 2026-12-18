import 'package:flutter/material.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/privacy_consent_screen.dart';
import 'package:rautrex_test/features/profile/data/privacy_data_service.dart';
import 'package:rautrex_test/features/profile/presentation/screens/privacy_policy_screen.dart';

class PrivacyDataScreen extends StatefulWidget {
  final ConsentService consentService;
  final PrivacyDataService privacyDataService;
  final SmsService smsService;
  final VoidCallback? onConsentChanged;
  final VoidCallback? onAllDataDeleted;

  const PrivacyDataScreen({
    super.key,
    required this.consentService,
    required this.privacyDataService,
    required this.smsService,
    this.onConsentChanged,
    this.onAllDataDeleted,
  });

  @override
  State<PrivacyDataScreen> createState() => _PrivacyDataScreenState();
}

class _PrivacyDataScreenState extends State<PrivacyDataScreen> {
  ConsentState _consent = ConsentState.empty;
  bool _loading = true;
  bool _busy = false;
  bool _withdrawnNoticeVisible = false;

  @override
  void initState() {
    super.initState();
    _loadConsent();
  }

  Future<void> _loadConsent() async {
    final state = await widget.consentService.getConsentState();
    if (!mounted) return;
    setState(() {
      _consent = state;
      _withdrawnNoticeVisible = !state.isGranted;
      _loading = false;
    });
  }

  String _formatConsentDate(DateTime dt) {
    final local = dt.toLocal();
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final month = months[local.month - 1];
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final min = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${local.day} $month ${local.year}, $hour:$min $period';
  }

  Future<void> _confirmWithdrawConsent() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.colors;
        return AlertDialog(
          title: const Text('Withdraw consent?'),
          content: const Text(
            'Rautrex will stop capturing new bank SMS and payment notifications immediately, and budget notifications will be turned off. Your existing data stays on your device until you delete it.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('privacy_data_confirm_withdraw_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(backgroundColor: colors.warning),
              child: const Text('Withdraw'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await widget.privacyDataService.withdrawConsent();
      final nextState = await widget.consentService.getConsentState();
      if (!mounted) return;
      setState(() {
        _consent = nextState;
        _withdrawnNoticeVisible = true;
      });
      widget.onConsentChanged?.call();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _grantConsentAgain() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (routeContext) => PrivacyConsentScreen(
          consentService: widget.consentService,
          onAgreed: () {
            Navigator.of(routeContext).pop();
          },
        ),
      ),
    );
    await widget.consentService.syncConsentToNative();
    await _loadConsent();
    widget.onConsentChanged?.call();
  }

  Future<void> _confirmDeleteAllData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.colors;
        return AlertDialog(
          key: const Key('privacy_data_delete_dialog'),
          title: const Text('Delete all my data?'),
          content: const Text(
            'This permanently erases all transactions, accounts, merchant aliases, budget settings, queued messages, preferences, and PIN/biometric settings from your phone. This cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('privacy_data_confirm_delete_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(backgroundColor: colors.debit),
              child: const Text('Delete all data'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await widget.privacyDataService.deleteAllUserData();
      if (!mounted) return;
      widget.onAllDataDeleted?.call();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy & Data'),
      ),
      body: SafeArea(
        child: _loading
            ? Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.accent,
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  Text(
                    'PRIVACY POLICY & CONSENT',
                    style: AppTypography.sectionLabel(context),
                  ),
                  const SizedBox(height: 10),
                  PremiumCard(
                    padding: EdgeInsets.zero,
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        children: [
                          ListTile(
                            key: const Key('privacy_data_view_policy'),
                            leading: Icon(
                              Icons.description_outlined,
                              color: colors.textPrimary,
                            ),
                            title: const Text('Read Privacy Policy'),
                            subtitle: const Text(
                                'On-device processing & DPDP details'),
                            trailing: Icon(
                              Icons.chevron_right,
                              color: colors.textSecondary,
                            ),
                            onTap: _busy
                                ? null
                                : () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const PrivacyPolicyScreen(),
                                      ),
                                    );
                                  },
                          ),
                          Divider(height: 1, color: colors.borderHairline),
                          ListTile(
                            key: const Key('privacy_data_consent_status'),
                            leading: Icon(
                              _consent.isGranted
                                  ? Icons.verified_user_outlined
                                  : Icons.gpp_maybe_outlined,
                              color: _consent.isGranted
                                  ? colors.credit
                                  : colors.warning,
                            ),
                            title: Text(
                              _consent.isGranted
                                  ? 'Consent active'
                                  : 'Consent withdrawn',
                            ),
                            subtitle: Text(
                              _consent.isGranted && _consent.consentAt != null
                                  ? 'Version ${_consent.version} · ${_formatConsentDate(_consent.consentAt!)}'
                                  : 'Background and inbox capture are paused.',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (_withdrawnNoticeVisible) ...[
                    Container(
                      key: const Key('privacy_data_withdrawn_notice'),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colors.warningBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.warningBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Capture has stopped. Your existing data stays on your phone until you delete it. You can also remove SMS and notification access in Android Settings',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  color: colors.textPrimary,
                                  height: 1.45,
                                ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                key: const Key('privacy_data_open_settings_button'),
                                onPressed: _busy
                                    ? null
                                    : () => widget.smsService.openAppSettings(),
                                child: const Text('Open Android Settings'),
                              ),
                              FilledButton(
                                key: const Key('privacy_data_regrant_button'),
                                onPressed: _busy ? null : _grantConsentAgain,
                                child: const Text('Grant consent'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                  Text(
                    'YOUR DATA CONTROLS',
                    style: AppTypography.sectionLabel(context),
                  ),
                  const SizedBox(height: 10),
                  PremiumCard(
                    padding: EdgeInsets.zero,
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        children: [
                          if (_consent.isGranted) ...[
                            ListTile(
                              key: const Key('privacy_data_withdraw_button'),
                              leading: Icon(
                                Icons.pause_circle_outline,
                                color: colors.warning,
                              ),
                              title: const Text('Withdraw consent'),
                              subtitle: const Text(
                                'Stops SMS & notification capture, keeps existing data',
                              ),
                              onTap: _busy ? null : _confirmWithdrawConsent,
                            ),
                            Divider(height: 1, color: colors.borderHairline),
                          ],
                          ListTile(
                            key: const Key('privacy_data_delete_all_button'),
                            leading: Icon(
                              Icons.delete_forever_outlined,
                              color: colors.debit,
                            ),
                            title: Text(
                              'Delete all my data',
                              style: TextStyle(
                                color: colors.debit,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: const Text(
                              'Erases transactions, budgets, queued alerts, and PIN settings',
                            ),
                            onTap: _busy ? null : _confirmDeleteAllData,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
