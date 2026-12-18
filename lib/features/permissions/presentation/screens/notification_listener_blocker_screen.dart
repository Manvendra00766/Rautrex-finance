import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';

/// Full-screen gate shown during onboarding when payment-app notification access
/// is required (`kNotificationListenerRequired`) and the user did not enable it.
class NotificationListenerBlockerScreen extends StatelessWidget {
  final VoidCallback onAllow;
  final VoidCallback onOpenAppInfo;

  const NotificationListenerBlockerScreen({
    super.key,
    required this.onAllow,
    required this.onOpenAppInfo,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);

    return Scaffold(
      key: const Key('listener_required_blocker_screen'),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),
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
                    Icons.notifications_active_outlined,
                    size: 30,
                    color: c.accent,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Rautrex needs payment app access',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Catches small payments your bank no longer sends SMS for.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: c.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.warningBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'If the toggle is greyed out on sideloaded installs, open App info -> top-right menu -> "Allow restricted settings" first.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.textPrimary,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 28),
              OutlinedButton(
                key: const Key('listener_blocker_app_info_button'),
                onPressed: onOpenAppInfo,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                child: const Text('Open App Info (Restricted Settings)'),
              ),
              const SizedBox(height: 10),
              FilledButton(
                key: const Key('listener_blocker_allow_button'),
                onPressed: onAllow,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Allow Notification Access'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
