/// Pure Dart policies for background auto-lock timing and failed PIN attempt cooldowns.
class LockPolicy {
  LockPolicy._();

  static const Duration defaultBackgroundThreshold = Duration(seconds: 30);
  static const int maxFailedAttempts = 5;
  static const Duration defaultCooldown = Duration(seconds: 30);

  /// Returns `true` when [appLockEnabled] is true, [backgroundedAt] is recorded,
  /// and elapsed background duration exceeds [threshold] (default > 30 seconds).
  static bool shouldLockAfterBackground(
    DateTime? backgroundedAt,
    DateTime resumedAt, {
    bool appLockEnabled = true,
    Duration threshold = defaultBackgroundThreshold,
  }) {
    if (!appLockEnabled || backgroundedAt == null) {
      return false;
    }
    final elapsed = resumedAt.difference(backgroundedAt);
    return elapsed > threshold;
  }
}

class PinAttemptStatus {
  final bool isLockedOut;
  final int failedAttempts;
  final int remainingAttempts;
  final int cooldownSecondsRemaining;

  const PinAttemptStatus({
    required this.isLockedOut,
    required this.failedAttempts,
    required this.remainingAttempts,
    required this.cooldownSecondsRemaining,
  });
}

/// In-memory attempt counter enforcing a 30-second cooldown after 5 wrong PIN attempts.
class PinAttemptTracker {
  final int maxAttempts;
  final Duration cooldownDuration;

  int _failedAttempts = 0;
  DateTime? _lockedUntil;

  PinAttemptTracker({
    this.maxAttempts = LockPolicy.maxFailedAttempts,
    this.cooldownDuration = LockPolicy.defaultCooldown,
  });

  int get failedAttempts => _failedAttempts;

  bool isInCooldown(DateTime now) {
    if (_lockedUntil == null) return false;
    if (!now.isBefore(_lockedUntil!)) {
      _lockedUntil = null;
      _failedAttempts = 0;
      return false;
    }
    return true;
  }

  int remainingCooldownSeconds(DateTime now) {
    if (!isInCooldown(now)) return 0;
    final diffMs = _lockedUntil!.difference(now).inMilliseconds;
    return (diffMs / 1000).ceil().clamp(1, cooldownDuration.inSeconds);
  }

  PinAttemptStatus statusAt(DateTime now) {
    final locked = isInCooldown(now);
    final remainingSec = remainingCooldownSeconds(now);
    return PinAttemptStatus(
      isLockedOut: locked,
      failedAttempts: _failedAttempts,
      remainingAttempts: (maxAttempts - _failedAttempts).clamp(0, maxAttempts),
      cooldownSecondsRemaining: remainingSec,
    );
  }

  PinAttemptStatus recordFailure(DateTime now) {
    if (isInCooldown(now)) {
      return statusAt(now);
    }

    _failedAttempts++;
    if (_failedAttempts >= maxAttempts) {
      _lockedUntil = now.add(cooldownDuration);
    }
    return statusAt(now);
  }

  void recordSuccess() {
    _failedAttempts = 0;
    _lockedUntil = null;
  }
}
