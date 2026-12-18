import 'package:flutter/material.dart';
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/notification_listener_blocker_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/permissions_status_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/privacy_consent_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/sms_required_screen.dart';

/// Full-screen, 6-step setup walkthrough launched on first install (or re-run
/// from Profile > Permissions & data sources):
/// 0. Privacy consent & 18+ confirmation
/// 1. Welcome
/// 2. SMS permission (required)
/// 3. Payment app notification access (recommended / skippable by default)
/// 4. App notifications (soft gate for budget alerts)
/// 5. Summary & initial 180-day backfill
class OnboardingScreen extends StatefulWidget {
  final SmsService smsService;
  final NotificationService notificationService;
  final OnboardingService onboardingService;
  final ConsentService? consentService;
  final Future<BackfillResult?> Function()? onRunInitialBackfill;
  final VoidCallback onFinished;
  final int initialStep;
  final bool isRerun;
  final bool? listenerRequiredOverride;

  const OnboardingScreen({
    super.key,
    required this.smsService,
    required this.notificationService,
    required this.onboardingService,
    required this.onFinished,
    this.consentService,
    this.onRunInitialBackfill,
    this.initialStep = 0,
    this.isRerun = false,
    this.listenerRequiredOverride,
  });

  static const int totalSteps = 6;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with WidgetsBindingObserver {
  late final PageController _pageController;
  late int _currentStep;

  SmsPermissionStatus _smsStatus = const SmsPermissionStatus(
    granted: false,
    readGranted: false,
    receiveGranted: false,
    permanentlyDenied: false,
  );
  NotificationPermissionStatus _notifStatus =
      const NotificationPermissionStatus(
    granted: false,
    permanentlyDenied: false,
  );
  bool _listenerEnabled = false;

  bool _smsPromptedOnce = false;
  bool _smsBlocked = false;
  bool _listenerBlocked = false;

  bool _backfillTriggered = false;
  bool _isBackfilling = false;
  bool _savingConsent = false;
  BackfillResult? _backfillResult;

  bool get _effectiveListenerRequired =>
      widget.listenerRequiredOverride ?? kNotificationListenerRequired;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentStep =
        widget.initialStep.clamp(0, OnboardingScreen.totalSteps - 1);
    _pageController = PageController(initialPage: _currentStep);
    _loadInitialStates();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshDetectablePermissions();
    }
  }

  Future<void> _loadInitialStates() async {
    await _refreshDetectablePermissions();
    if (_currentStep == OnboardingScreen.totalSteps - 1) {
      _maybeRunInitialBackfill();
    }
  }

  Future<void> _refreshDetectablePermissions() async {
    final sms = await widget.smsService.checkPermissions();
    final notif = await widget.smsService.checkNotificationPermission();
    final listener =
        await widget.notificationService.isNotificationListenerEnabled();

    if (!mounted) return;
    final wasSmsBlocked = _smsBlocked;
    final wasListenerBlocked = _listenerBlocked;
    setState(() {
      _smsStatus = sms;
      _notifStatus = notif;
      _listenerEnabled = listener;
      if (sms.granted) {
        _smsBlocked = false;
      }
      if (listener) {
        _listenerBlocked = false;
      }
    });
    if (wasSmsBlocked && sms.granted && _currentStep == 2) {
      await _goToStep(3);
    } else if (wasListenerBlocked && listener && _currentStep == 3) {
      await _goToStep(4);
    }
  }

  Future<void> _goToStep(int step) async {
    final target = step.clamp(0, OnboardingScreen.totalSteps - 1);
    await widget.onboardingService.saveLastStep(target);
    if (!mounted) return;
    setState(() => _currentStep = target);
    if (_pageController.hasClients) {
      await _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
    if (target == OnboardingScreen.totalSteps - 1) {
      _maybeRunInitialBackfill();
    }
  }

  Future<void> _maybeRunInitialBackfill() async {
    if (!_smsStatus.granted ||
        _backfillTriggered ||
        widget.onRunInitialBackfill == null) {
      return;
    }
    _backfillTriggered = true;
    setState(() => _isBackfilling = true);
    try {
      final result = await widget.onRunInitialBackfill!();
      if (mounted) {
        setState(() {
          _backfillResult = result;
          _isBackfilling = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isBackfilling = false);
      }
    }
  }

  Future<void> _completeOnboarding() async {
    await widget.onboardingService.saveLastStep(OnboardingScreen.totalSteps - 1);
    await widget.onboardingService.markCompleted();
    if (mounted) {
      widget.onFinished();
    }
  }

  Future<void> _handleSmsPrimaryAction() async {
    if (_smsStatus.granted) {
      await _goToStep(3);
      return;
    }
    if (_smsPromptedOnce && _smsStatus.permanentlyDenied) {
      await widget.smsService.openAppSettings();
      await _refreshDetectablePermissions();
      return;
    }

    _smsPromptedOnce = true;
    final granted = await widget.smsService.requestPermissions();
    await _refreshDetectablePermissions();
    if (granted || _smsStatus.granted) {
      await _goToStep(3);
    } else if (mounted) {
      setState(() => _smsBlocked = true);
    }
  }

  Future<void> _handleOpenNotificationAccess() async {
    if (_listenerEnabled) {
      await _goToStep(4);
      return;
    }
    await widget.notificationService.openNotificationListenerSettings();
    await _refreshDetectablePermissions();
    if (_effectiveListenerRequired && !_listenerEnabled && mounted) {
      setState(() => _listenerBlocked = true);
    } else if (_listenerEnabled && mounted) {
      await _goToStep(4);
    }
  }

  Future<void> _handleNotifPrimaryAction() async {
    if (_notifStatus.granted) {
      await _goToStep(5);
      return;
    }
    await widget.smsService.requestNotificationPermission();
    await _refreshDetectablePermissions();
    // Notification permission is a soft gate: continue to summary even if denied.
    if (mounted) {
      await _goToStep(5);
    }
  }

  Future<void> _handleAgreeConsent() async {
    setState(() => _savingConsent = true);
    try {
      await widget.consentService?.grantConsent(ageConfirmed: true);
      if (!mounted) return;
      await _goToStep(1);
    } finally {
      if (mounted) {
        setState(() => _savingConsent = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    if (_smsBlocked && !_smsStatus.granted) {
      return SmsRequiredBlockerScreen(
        permanentlyDenied: _smsStatus.permanentlyDenied,
        onAllow: _handleSmsPrimaryAction,
        onOpenSettings: () async {
          await widget.smsService.openAppSettings();
          await _refreshDetectablePermissions();
        },
      );
    }

    if (_effectiveListenerRequired && _listenerBlocked && !_listenerEnabled) {
      return NotificationListenerBlockerScreen(
        onAllow: _handleOpenNotificationAccess,
        onOpenAppInfo: () async {
          await widget.smsService.openAppSettings();
          await _refreshDetectablePermissions();
        },
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar with progress dots
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  if (_currentStep > 0)
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () => _goToStep(_currentStep - 1),
                      icon: Icon(
                        Icons.arrow_back_outlined,
                        color: c.textPrimary,
                        size: 20,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                    )
                  else
                    const SizedBox(width: 32),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(OnboardingScreen.totalSteps, (i) {
                        final active = i == _currentStep;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: active ? 18 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: active
                                ? c.accent
                                : (i < _currentStep
                                    ? c.silverDark
                                    : c.silverLight),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        );
                      }),
                    ),
                  ),
                  SizedBox(
                    width: 32,
                    child: Text(
                      '${_currentStep + 1}/${OnboardingScreen.totalSteps}',
                      textAlign: TextAlign.end,
                      style: AppTypography.amount(
                        context,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  PrivacyConsentStepBody(
                    busy: _savingConsent,
                    onAgree: _handleAgreeConsent,
                  ),
                  _buildWelcomePage(context, theme),
                  _buildSmsPage(context, theme),
                  _buildNotificationAccessPage(context, theme),
                  _buildNotificationsPage(context, theme),
                  _buildDonePage(context, theme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepShell(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String reason,
    Widget? statusBadge,
    Widget? body,
    required String primaryLabel,
    required VoidCallback onPrimary,
    String? secondaryLabel,
    VoidCallback? onSecondary,
    bool showSkip = true,
    VoidCallback? onSkip,
    String skipLabel = 'Skip',
    String continueLabel = 'Continue',
    VoidCallback? onContinue,
  }) {
    final c = context.colors;
    final theme = Theme.of(context);

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: c.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.borderHairline, width: 1),
                    ),
                    child: Icon(icon, size: 26, color: c.accent),
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    ?statusBadge,
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  reason,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: c.textSecondary,
                    height: 1.45,
                  ),
                ),
                if (body != null) ...[
                  const SizedBox(height: 20),
                  body,
                ],
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          decoration: BoxDecoration(
            color: c.background,
            border: Border(
              top: BorderSide(color: c.borderHairline, width: 1),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (secondaryLabel != null && onSecondary != null) ...[
                OutlinedButton(
                  key: const Key('onboarding_secondary_button'),
                  onPressed: onSecondary,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  child: Text(secondaryLabel),
                ),
                const SizedBox(height: 10),
              ],
              FilledButton(
                key: const Key('onboarding_primary_button'),
                onPressed: onPrimary,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: Text(primaryLabel),
              ),
              if ((showSkip && onSkip != null) || onContinue != null) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (showSkip && onSkip != null)
                        TextButton(
                          key: const Key('onboarding_skip_button'),
                          onPressed: onSkip,
                          child: Text(skipLabel),
                        )
                      else
                        const SizedBox.shrink(),
                      if (onContinue != null)
                        TextButton(
                          key: const Key('onboarding_continue_button'),
                          onPressed: onContinue,
                          child: Text(continueLabel),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatusPill(
    BuildContext context, {
    required String label,
    required bool isPositive,
  }) {
    final c = context.colors;
    final fg = isPositive ? c.credit : c.warning;
    final bg = isPositive ? c.credit.withValues(alpha: 0.12) : c.warningBg;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }

  // 1. Welcome
  Widget _buildWelcomePage(BuildContext context, ThemeData theme) {
    return _buildStepShell(
      context,
      icon: Icons.shield_outlined,
      title: 'Welcome to Rautrex',
      reason:
          'Rautrex automatically tracks your UPI and bank payments privately. All SMS and notification data stays 100% on your device.',
      body: PremiumCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBulletRow(
              context,
              Icons.lock_outline,
              'Zero cloud servers, zero logins — everything runs locally.',
            ),
            const SizedBox(height: 12),
            _buildBulletRow(
              context,
              Icons.bolt_outlined,
              'Captures bank SMS alerts and optional UPI app notifications seamlessly.',
            ),
            const SizedBox(height: 12),
            _buildBulletRow(
              context,
              Icons.tune_outlined,
              'Takes under a minute to get set up.',
            ),
          ],
        ),
      ),
      primaryLabel: 'Get Started',
      onPrimary: () => _goToStep(2),
      showSkip: false,
      onContinue: () => _goToStep(2),
      continueLabel: 'Continue',
      skipLabel: 'Skip',
      onSkip: null,
    );
  }

  // 2. SMS permission (required)
  Widget _buildSmsPage(BuildContext context, ThemeData theme) {
    final c = context.colors;
    final primaryText = _smsStatus.granted
        ? 'Continue'
        : ((_smsPromptedOnce && _smsStatus.permanentlyDenied)
            ? 'Open app settings'
            : 'Allow SMS Access');

    return _buildStepShell(
      context,
      icon: Icons.sms_outlined,
      title: 'SMS Permission',
      reason: 'Reads bank messages for payments above Rs 500.',
      statusBadge: _buildStatusPill(
        context,
        label: _smsStatus.granted ? 'Granted' : 'Required',
        isPositive: _smsStatus.granted,
      ),
      body: PremiumCard(
        padding: const EdgeInsets.all(16),
        color: c.surfaceSoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'WHAT RAUTREX READS',
              style: AppTypography.sectionLabel(context),
            ),
            const SizedBox(height: 8),
            Text(
              'Only bank and UPI alert messages are parsed locally on your device. Personal messages and OTPs are ignored.',
              style: theme.textTheme.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
      primaryLabel: primaryText,
      onPrimary: _handleSmsPrimaryAction,
      showSkip: false,
      onSkip: null,
      onContinue: _smsStatus.granted ? () => _goToStep(3) : null,
    );
  }

  // 3. Step C: Payment-app Notification Access (skippable when flag is false)
  Widget _buildNotificationAccessPage(BuildContext context, ThemeData theme) {
    final c = context.colors;
    final requiredMode = _effectiveListenerRequired;
    final badgeLabel = _listenerEnabled
        ? 'Granted'
        : (requiredMode ? 'Required' : 'Recommended');

    return _buildStepShell(
      context,
      icon: Icons.notifications_active_outlined,
      title: 'Payment App Access',
      reason: 'Catches small payments your bank no longer sends SMS for.',
      statusBadge: _buildStatusPill(
        context,
        label: badgeLabel,
        isPositive: _listenerEnabled,
      ),
      body: Column(
        children: [
          PremiumCard(
            padding: const EdgeInsets.all(16),
            color: c.warningBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '1. ALLOW RESTRICTED SETTINGS (SIDELOADED APPS)',
                  style: AppTypography.sectionLabel(context).copyWith(
                    color: c.warning,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Apps installed outside Play Store require enabling "Allow restricted settings" in App info (top-right three-dot menu or toggle) before Notification access can be turned on.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.textPrimary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PremiumCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '2. ENABLE NOTIFICATION ACCESS',
                  style: AppTypography.sectionLabel(context),
                ),
                const SizedBox(height: 6),
                Text(
                  PermissionsStatusScreen.notificationDisclosureText,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      secondaryLabel: 'Open App Info (Restricted Settings)',
      onSecondary: () async {
        await widget.smsService.openAppSettings();
        await _refreshDetectablePermissions();
      },
      primaryLabel:
          _listenerEnabled ? 'Continue' : 'Open Notification Access Settings',
      onPrimary: _handleOpenNotificationAccess,
      showSkip: !requiredMode,
      skipLabel: 'Skip for now',
      onSkip: !requiredMode ? () => _goToStep(4) : null,
      onContinue: _listenerEnabled ? () => _goToStep(4) : null,
    );
  }

  // 4. Step D: Notifications (POST_NOTIFICATIONS - soft gate)
  Widget _buildNotificationsPage(BuildContext context, ThemeData theme) {
    final primaryText =
        _notifStatus.granted ? 'Continue' : 'Allow Notifications';

    return _buildStepShell(
      context,
      icon: Icons.notifications_outlined,
      title: 'App Notifications',
      reason: 'Used only for budget alerts.',
      statusBadge: _buildStatusPill(
        context,
        label: _notifStatus.granted ? 'Granted' : 'Optional',
        isPositive: _notifStatus.granted,
      ),
      primaryLabel: primaryText,
      onPrimary: _handleNotifPrimaryAction,
      onSkip: () => _goToStep(5),
      onContinue: () => _goToStep(5),
    );
  }

  // 5. Done summary checklist + backfill status
  Widget _buildDonePage(BuildContext context, ThemeData theme) {
    final c = context.colors;

    return _buildStepShell(
      context,
      icon: Icons.verified_outlined,
      title: 'Setup Summary',
      reason: _smsStatus.granted
          ? 'Rautrex is ready to track your transactions locally.'
          : 'Review your permission status below before continuing.',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PremiumCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildChecklistRow(
                  context,
                  label: 'SMS access (read & receive)',
                  statusText: _smsStatus.granted ? 'Granted' : 'Missing',
                  isOk: _smsStatus.granted,
                ),
                const Divider(height: 20),
                _buildChecklistRow(
                  context,
                  label: 'Payment app access',
                  statusText: _listenerEnabled ? 'Granted' : 'Skipped',
                  isOk: _listenerEnabled,
                ),
                const Divider(height: 20),
                _buildChecklistRow(
                  context,
                  label: 'App notifications',
                  statusText: _notifStatus.granted ? 'Granted' : 'Off',
                  isOk: _notifStatus.granted,
                ),
              ],
            ),
          ),
          if (_isBackfilling || _backfillResult != null) ...[
            const SizedBox(height: 16),
            PremiumCard(
              padding: const EdgeInsets.all(16),
              color: c.surfaceSoft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isBackfilling
                        ? 'Scanning past 180 days of SMS...'
                        : '180-Day Import Complete',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_isBackfilling)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 5,
                        backgroundColor: c.silverLight,
                        valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                      ),
                    )
                  else if (_backfillResult != null)
                    Text(
                      'Scanned ${_backfillResult!.totalScanned} messages · Imported ${_backfillResult!.insertedCount} transactions.',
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
      primaryLabel: 'Go to Home',
      onPrimary: _completeOnboarding,
      showSkip: false,
    );
  }

  Widget _buildBulletRow(BuildContext context, IconData icon, String text) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: c.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: c.textPrimary,
                ),
          ),
        ),
      ],
    );
  }

  Widget _buildChecklistRow(
    BuildContext context, {
    required String label,
    required String statusText,
    required bool isOk,
  }) {
    final c = context.colors;
    return Row(
      children: [
        Icon(
          isOk ? Icons.check_circle_outline : Icons.warning_amber_outlined,
          size: 18,
          color: isOk ? c.credit : c.warning,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ),
        const SizedBox(width: 8),
        _buildStatusPill(context, label: statusText, isPositive: isOk),
      ],
    );
  }
}
