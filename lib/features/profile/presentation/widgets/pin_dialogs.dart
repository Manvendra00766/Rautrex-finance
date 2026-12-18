import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/domain/lock_policy.dart';
import 'package:rautrex_test/features/profile/domain/pin_hasher.dart';

class PinSetupResult {
  final String pin;
  final bool enableBiometrics;

  const PinSetupResult({
    required this.pin,
    required this.enableBiometrics,
  });
}

/// Dialogs for creating/confirming a 4-6 digit PIN and verifying an existing PIN.
class PinDialogs {
  PinDialogs._();

  static Future<PinSetupResult?> showPinSetupDialog(
    BuildContext context, {
    required bool biometricSupported,
    bool initialBiometricChoice = false,
  }) {
    final formKey = GlobalKey<FormState>();
    final pinController = TextEditingController();
    final confirmController = TextEditingController();
    bool enableBiometrics = initialBiometricChoice && biometricSupported;

    return showDialog<PinSetupResult>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Set App Lock PIN'),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Choose a 4 to 6 digit PIN.'),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: pinController,
                        obscureText: true,
                        maxLength: PinHasher.maxPinLength,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Enter PIN',
                          counterText: '',
                        ),
                        validator: (val) {
                          if (val == null || !PinHasher.isValidPin(val)) {
                            return 'Enter 4 to 6 digits';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: confirmController,
                        obscureText: true,
                        maxLength: PinHasher.maxPinLength,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Confirm PIN',
                          counterText: '',
                        ),
                        validator: (val) {
                          if (val != pinController.text) {
                            return 'PINs do not match';
                          }
                          return null;
                        },
                      ),
                      if (biometricSupported) ...[
                        const SizedBox(height: 12),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Enable biometric unlock'),
                          value: enableBiometrics,
                          onChanged: (val) {
                            setDialogState(() => enableBiometrics = val);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    if (!formKey.currentState!.validate()) return;
                    Navigator.pop(
                      ctx,
                      PinSetupResult(
                        pin: pinController.text,
                        enableBiometrics: enableBiometrics,
                      ),
                    );
                  },
                  child: const Text('Save PIN'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  static Future<bool> showVerifyCurrentPinDialog(
    BuildContext context, {
    required AppLockService appLockService,
    String title = 'Enter Current PIN',
    String subtitle = 'Confirm your PIN to disable App Lock.',
  }) async {
    final pinController = TextEditingController();
    final tracker = PinAttemptTracker();
    String? errorMessage;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final status = tracker.statusAt(DateTime.now());
            return AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(subtitle),
                    const SizedBox(height: 12),
                    TextField(
                      controller: pinController,
                      obscureText: true,
                      maxLength: PinHasher.maxPinLength,
                      enabled: !status.isLockedOut,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: InputDecoration(
                        labelText: 'PIN',
                        counterText: '',
                        errorText: status.isLockedOut
                            ? 'Too many attempts. Wait ${status.cooldownSecondsRemaining}s'
                            : errorMessage,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: status.isLockedOut
                      ? null
                      : () async {
                          final now = DateTime.now();
                          if (tracker.isInCooldown(now)) {
                            setDialogState(() {});
                            return;
                          }
                          final valid = await appLockService
                              .verifyPin(pinController.text);
                          if (!ctx.mounted) return;
                          if (valid) {
                            tracker.recordSuccess();
                            Navigator.pop(ctx, true);
                          } else {
                            final next = tracker.recordFailure(now);
                            pinController.clear();
                            setDialogState(() {
                              errorMessage = next.isLockedOut
                                  ? 'Too many wrong attempts. Try again in ${next.cooldownSecondsRemaining}s.'
                                  : 'Incorrect PIN (${next.remainingAttempts} attempts left)';
                            });
                          }
                        },
                  child: const Text('Verify'),
                ),
              ],
            );
          },
        );
      },
    );

    return result ?? false;
  }
}
