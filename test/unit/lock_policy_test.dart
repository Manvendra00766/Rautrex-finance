import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/features/profile/domain/lock_policy.dart';

void main() {
  group('LockPolicy and PinAttemptTracker unit tests', () {
    test('shouldLockAfterBackground enforces > 30 second rule when enabled', () {
      final t0 = DateTime(2026, 11, 10, 12, 0, 0);

      expect(
        LockPolicy.shouldLockAfterBackground(
          t0,
          t0.add(const Duration(seconds: 15)),
          appLockEnabled: true,
        ),
        isFalse,
      );
      expect(
        LockPolicy.shouldLockAfterBackground(
          t0,
          t0.add(const Duration(seconds: 30)),
          appLockEnabled: true,
        ),
        isFalse,
      );
      expect(
        LockPolicy.shouldLockAfterBackground(
          t0,
          t0.add(const Duration(seconds: 31)),
          appLockEnabled: true,
        ),
        isTrue,
      );
      expect(
        LockPolicy.shouldLockAfterBackground(
          t0,
          t0.add(const Duration(minutes: 5)),
          appLockEnabled: false,
        ),
        isFalse,
      );
      expect(
        LockPolicy.shouldLockAfterBackground(
          null,
          t0,
          appLockEnabled: true,
        ),
        isFalse,
      );
    });

    test('PinAttemptTracker enforces 30s cooldown after 5 wrong attempts and resets after expiry/success', () {
      final tracker = PinAttemptTracker();
      final t0 = DateTime(2026, 11, 10, 12, 0, 0);

      for (int i = 1; i <= 4; i++) {
        final status = tracker.recordFailure(t0.add(Duration(seconds: i)));
        expect(status.isLockedOut, isFalse);
        expect(status.remainingAttempts, 5 - i);
      }

      // 5th failure triggers 30s cooldown
      final lockedStatus = tracker.recordFailure(t0.add(const Duration(seconds: 5)));
      expect(lockedStatus.isLockedOut, isTrue);
      expect(lockedStatus.cooldownSecondsRemaining, 30);

      // Still locked at +20s (at t0 + 25s)
      expect(tracker.isInCooldown(t0.add(const Duration(seconds: 25))), isTrue);

      // Unlocked after 30s (at t0 + 35s)
      expect(tracker.isInCooldown(t0.add(const Duration(seconds: 35))), isFalse);

      // Success resets counter
      tracker.recordFailure(t0.add(const Duration(seconds: 40)));
      expect(tracker.failedAttempts, 1);
      tracker.recordSuccess();
      expect(tracker.failedAttempts, 0);
    });
  });
}
