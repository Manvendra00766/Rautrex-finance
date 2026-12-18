import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';

/// Full-screen gate shown when SMS permission is declined or revoked.
/// Blocks all app features until SMS access is granted.
class SmsRequiredBlockerScreen extends StatelessWidget {
  final bool permanentlyDenied;
  final VoidCallback onAllow;
  final VoidCallback onOpenSettings;

  const SmsRequiredBlockerScreen({
    super.key,
    required this.permanentlyDenied,
    required this.onAllow,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    return Scaffold(
      key: const Key('sms_required_blocker_screen'),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: c.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.borderHairline, width: 1),
                  ),
                  child: Icon(
                    Icons.sms_outlined,
                    size: 30,
                    color: c.accent,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Rautrex needs SMS to track payments',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Rautrex reads bank and payment alert SMS to track your spending automatically.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: c.textSecondary,
                  height: 1.45,
                ),
              ),
              if (permanentlyDenied) ...[
                const SizedBox(height: 14),
                Text(
                  'SMS permission was denied permanently. Enable SMS access in App info to continue.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.warning,
                    height: 1.4,
                  ),
                ),
              ],
              const Spacer(),
              FilledButton(
                key: const Key('sms_blocker_action_button'),
                onPressed: permanentlyDenied ? onOpenSettings : onAllow,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: Text(permanentlyDenied ? 'Open app settings' : 'Allow'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
