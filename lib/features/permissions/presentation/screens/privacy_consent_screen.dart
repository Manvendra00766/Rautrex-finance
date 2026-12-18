import 'package:flutter/material.dart';
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/profile/presentation/screens/privacy_policy_screen.dart';

/// Reusable consent body embedded both as Step 0 of onboarding and inside
/// [PrivacyConsentScreen] when existing installs or withdrawn users need
/// to grant consent before any capture runs.
class PrivacyConsentStepBody extends StatefulWidget {
  final Future<void> Function() onAgree;
  final VoidCallback? onOpenPolicy;
  final bool busy;

  const PrivacyConsentStepBody({
    super.key,
    required this.onAgree,
    this.onOpenPolicy,
    this.busy = false,
  });

  @override
  State<PrivacyConsentStepBody> createState() => _PrivacyConsentStepBodyState();
}

class _PrivacyConsentStepBodyState extends State<PrivacyConsentStepBody> {
  bool _ageConfirmed = false;
  bool _declined = false;

  static const List<String> _summaryBullets = <String>[
    'Reads bank SMS and 5 payment-app notifications to track your payments',
    'Ignores OTPs, personal chats, and all other apps',
    'Everything stays on your phone — no internet access',
    'You can delete everything anytime',
  ];

  void _openPolicy() {
    if (widget.onOpenPolicy != null) {
      widget.onOpenPolicy!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const PrivacyPolicyScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    if (_declined) {
      return Center(
        key: const Key('consent_declined_view'),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.surfaceSubtle,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.info_outline,
                  size: 36,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Consent required',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                'Rautrex cannot read payment alerts or track transactions without your consent and age confirmation. No messages have been read or stored.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                      height: 1.5,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),
              SizedBox(
                height: 50,
                child: FilledButton(
                  key: const Key('consent_review_button'),
                  onPressed: () => setState(() => _declined = false),
                  child: const Text('Review consent'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      key: const Key('consent_step_view'),
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        color: colors.surfaceSubtle,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.verified_user_outlined,
                        size: 32,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: Text(
                      'Privacy & Consent',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: Text(
                      'Before Rautrex accesses payment alerts, please review what stays on your phone.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                            height: 1.45,
                          ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 20),
                  PremiumCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'IN PLAIN LANGUAGE',
                          style: AppTypography.sectionLabel(context),
                        ),
                        const SizedBox(height: 12),
                        for (int i = 0; i < _summaryBullets.length; i++) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Icon(
                                  Icons.check_circle_outline,
                                  size: 18,
                                  color: colors.credit,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _summaryBullets[i],
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        color: colors.textPrimary,
                                        height: 1.4,
                                      ),
                                ),
                              ),
                            ],
                          ),
                          if (i < _summaryBullets.length - 1)
                            const SizedBox(height: 10),
                        ],
                        const SizedBox(height: 12),
                        TextButton.icon(
                          key: const Key('consent_read_policy_button'),
                          onPressed: _openPolicy,
                          icon: const Icon(Icons.description_outlined, size: 18),
                          label: const Text('Read full Privacy Policy'),
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.borderHairline),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      borderRadius: BorderRadius.circular(14),
                      clipBehavior: Clip.antiAlias,
                      child: CheckboxListTile(
                        key: const Key('consent_age_checkbox'),
                        value: _ageConfirmed,
                        onChanged: widget.busy
                            ? null
                            : (val) =>
                                setState(() => _ageConfirmed = val ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(
                          'I am 18 or older',
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w500,
                                    color: colors.textPrimary,
                                  ),
                        ),
                        subtitle: Text(
                          'Policy v$kPrivacyPolicyVersion',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colors.textSecondary,
                                  ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 50,
            child: FilledButton(
              key: const Key('onboarding_primary_button'),
              onPressed: _ageConfirmed && !widget.busy ? () => widget.onAgree() : null,
              child: widget.busy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.background,
                      ),
                    )
                  : const Text('Agree and continue'),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('consent_decline_button'),
            onPressed: widget.busy ? null : () => setState(() => _declined = true),
            child: Text(
              'Decline',
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Standalone full-screen consent gate shown to existing installs that do
/// not yet have a recorded consent version or users who withdrew consent.
class PrivacyConsentScreen extends StatefulWidget {
  final ConsentService consentService;
  final VoidCallback onAgreed;

  const PrivacyConsentScreen({
    super.key,
    required this.consentService,
    required this.onAgreed,
  });

  @override
  State<PrivacyConsentScreen> createState() => _PrivacyConsentScreenState();
}

class _PrivacyConsentScreenState extends State<PrivacyConsentScreen> {
  bool _saving = false;

  Future<void> _handleAgree() async {
    setState(() => _saving = true);
    try {
      await widget.consentService.grantConsent(ageConfirmed: true);
      if (!mounted) return;
      widget.onAgreed();
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: PrivacyConsentStepBody(
            busy: _saving,
            onAgree: _handleAgree,
          ),
        ),
      ),
    );
  }
}
