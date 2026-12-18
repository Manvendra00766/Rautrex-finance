import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/domain/lock_policy.dart';
import 'package:rautrex_test/features/profile/domain/pin_hasher.dart';

/// Full-screen gate blocking all tabs until the user unlocks with biometrics or PIN.
class LockScreen extends StatefulWidget {
  final AppLockService appLockService;
  final VoidCallback onUnlocked;
  final ValueChanged<bool>? onBiometricPromptStateChanged;
  final bool autoTriggerBiometric;

  const LockScreen({
    super.key,
    required this.appLockService,
    required this.onUnlocked,
    this.onBiometricPromptStateChanged,
    this.autoTriggerBiometric = true,
  });

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final TextEditingController _pinController = TextEditingController();
  final PinAttemptTracker _attemptTracker = PinAttemptTracker();

  Timer? _cooldownTimer;
  bool _biometricAvailable = false;
  bool _isCheckingBiometric = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _initLockOptions();
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _initLockOptions() async {
    final supported = await widget.appLockService.isBiometricSupported();
    final enabled = await widget.appLockService.isBiometricEnabled();
    if (!mounted) return;
    setState(() {
      _biometricAvailable = supported && enabled;
    });
    if (_biometricAvailable && widget.autoTriggerBiometric) {
      await _tryBiometricUnlock();
    }
  }

  Future<void> _tryBiometricUnlock() async {
    if (_isCheckingBiometric) return;
    setState(() => _isCheckingBiometric = true);
    widget.onBiometricPromptStateChanged?.call(true);

    try {
      final success = await widget.appLockService.authenticateWithBiometrics();
      if (!mounted) return;
      if (success) {
        _attemptTracker.recordSuccess();
        widget.onUnlocked();
      }
    } finally {
      widget.onBiometricPromptStateChanged?.call(false);
      if (mounted) {
        setState(() => _isCheckingBiometric = false);
      }
    }
  }

  Future<void> _submitPin() async {
    final now = DateTime.now();
    if (_attemptTracker.isInCooldown(now)) {
      _startCooldownTimer();
      setState(() {});
      return;
    }

    final pin = _pinController.text;
    if (!PinHasher.isValidPin(pin)) {
      setState(() => _errorMessage = 'Enter your 4-6 digit PIN');
      return;
    }

    final ok = await widget.appLockService.verifyPin(pin);
    if (!mounted) return;

    if (ok) {
      _attemptTracker.recordSuccess();
      _cooldownTimer?.cancel();
      widget.onUnlocked();
    } else {
      final status = _attemptTracker.recordFailure(now);
      _pinController.clear();
      if (status.isLockedOut) {
        _startCooldownTimer();
      }
      setState(() {
        _errorMessage = status.isLockedOut
            ? 'Too many attempts. Try again in ${status.cooldownSecondsRemaining}s.'
            : 'Incorrect PIN (${status.remainingAttempts} attempts left)';
      });
    }
  }

  void _startCooldownTimer() {
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final status = _attemptTracker.statusAt(DateTime.now());
      if (!status.isLockedOut) {
        timer.cancel();
        setState(() => _errorMessage = null);
      } else {
        setState(() {
          _errorMessage =
              'Too many attempts. Try again in ${status.cooldownSecondsRemaining}s.';
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final status = _attemptTracker.statusAt(DateTime.now());

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: context.colors.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: context.colors.borderHairline,
                          width: 1,
                        ),
                      ),
                      child: Icon(
                        Icons.lock_outlined,
                        size: 32,
                        color: context.colors.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '${AppConstants.appName} Locked',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Enter your PIN to view your finances.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _pinController,
                    obscureText: true,
                    enabled: !status.isLockedOut,
                    maxLength: PinHasher.maxPinLength,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    onSubmitted: (_) => _submitPin(),
                    decoration: InputDecoration(
                      labelText: 'PIN',
                      counterText: '',
                      errorText: _errorMessage,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: status.isLockedOut ? null : _submitPin,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(
                      status.isLockedOut
                          ? 'Locked (${status.cooldownSecondsRemaining}s)'
                          : 'Unlock',
                    ),
                  ),
                  if (_biometricAvailable) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed:
                          _isCheckingBiometric ? null : _tryBiometricUnlock,
                      icon: const Icon(Icons.fingerprint_rounded),
                      label: const Text('Use Biometrics'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
