import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/rules/duplicate_rule.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/features/permissions/data/capture_gap_detector.dart';

void main() {
  Transaction makeSmsTx({
    required DateTime timestamp,
    TransactionCaptureSource? captureSource,
    TransactionSourceType sourceType = TransactionSourceType.sms,
  }) {
    return Transaction(
      id: timestamp.millisecondsSinceEpoch,
      amount: 10000,
      direction: TransactionDirection.debit,
      merchant: 'Test Merchant',
      timestamp: timestamp,
      rawText: 'Rs.100 debited via UPI Ref No 123456789012',
      sourceType: sourceType,
      captureSource: captureSource,
    );
  }

  group('CaptureGapDetector.evaluate', () {
    test('returns false on fresh install with no live captures yet', () {
      final t0 = DateTime(2026, 12, 14, 10, 0);
      final result = CaptureGapDetector.evaluate(
        lastLiveCaptureAt: null,
        newestBackfillSmsAt: t0,
        newestInboxBankSmsAt: t0.add(const Duration(hours: 2)),
      );

      expect(result.captureGapDetected, isFalse);
      expect(result.latestGapSmsAt, isNull);
    });

    test('returns false when last live capture is newer than backfill and within 30m of inbox', () {
      final t0 = DateTime(2026, 12, 14, 10, 0);
      final result = CaptureGapDetector.evaluate(
        lastLiveCaptureAt: t0,
        newestBackfillSmsAt: t0.subtract(const Duration(minutes: 5)),
        newestInboxBankSmsAt: t0.add(const Duration(minutes: 30)),
      );

      expect(result.captureGapDetected, isFalse);
      expect(result.latestGapSmsAt, isNull);
    });

    test('detects gap when a backfill SMS transaction is newer than last live capture', () {
      final liveAt = DateTime(2026, 12, 14, 10, 0);
      final backfillAt = DateTime(2026, 12, 14, 10, 5);
      final result = CaptureGapDetector.evaluate(
        lastLiveCaptureAt: liveAt,
        newestBackfillSmsAt: backfillAt,
        newestInboxBankSmsAt: backfillAt,
      );

      expect(result.captureGapDetected, isTrue);
      expect(result.latestGapSmsAt, backfillAt);
    });

    test('detects gap when inbox newest bank SMS is more than 30 minutes newer than last live capture', () {
      final liveAt = DateTime(2026, 12, 14, 10, 0);
      final inboxAt = DateTime(2026, 12, 14, 10, 31);
      final result = CaptureGapDetector.evaluate(
        lastLiveCaptureAt: liveAt,
        newestBackfillSmsAt: null,
        newestInboxBankSmsAt: inboxAt,
      );

      expect(result.captureGapDetected, isTrue);
      expect(result.latestGapSmsAt, inboxAt);
    });

    test('evaluateFromTransactions distinguishes receiver vs backfill bank SMS rows', () {
      final t1 = DateTime(2026, 12, 14, 9, 0);
      final t2 = DateTime(2026, 12, 14, 11, 0);
      final result = CaptureGapDetector.evaluateFromTransactions(
        transactions: [
          makeSmsTx(timestamp: t1, captureSource: TransactionCaptureSource.receiver),
          makeSmsTx(timestamp: t2, captureSource: TransactionCaptureSource.backfill),
          // Notification row does not trigger SMS capture gap if ignored
          makeSmsTx(
            timestamp: t2.add(const Duration(hours: 1)),
            captureSource: TransactionCaptureSource.backfill,
            sourceType: TransactionSourceType.notification,
          ),
        ],
      );

      expect(result.captureGapDetected, isTrue);
      expect(result.latestGapSmsAt, t2);
    });

    test('merged receiver row counts as a live capture and causes no false gap', () {
      final tLive = DateTime(2026, 12, 14, 12, 0);
      final mergedLive = DuplicateMergeRule.mergePair(
        makeSmsTx(
          timestamp: tLive,
          captureSource: TransactionCaptureSource.backfill,
        ),
        makeSmsTx(
          timestamp: tLive.add(const Duration(seconds: 15)),
          captureSource: TransactionCaptureSource.receiver,
          sourceType: TransactionSourceType.notification,
        ),
      );

      expect(mergedLive.captureSource, TransactionCaptureSource.receiver);
      expect(mergedLive.sourceType, TransactionSourceType.sms);

      final result = CaptureGapDetector.evaluateFromTransactions(
        transactions: [
          makeSmsTx(
            timestamp: tLive.subtract(const Duration(minutes: 10)),
            captureSource: TransactionCaptureSource.backfill,
          ),
          mergedLive,
        ],
        newestInboxBankSmsAt: tLive.add(const Duration(minutes: 5)),
      );

      expect(result.captureGapDetected, isFalse);
      expect(result.latestGapSmsAt, isNull);
    });
  });

  group('CaptureGapDetector.shouldShowCard (7-day frequency cap)', () {
    final gap1 = DateTime(2026, 12, 1, 10, 0);
    final gap2 = DateTime(2026, 12, 10, 10, 0);
    final dismissedAt = DateTime(2026, 12, 1, 12, 0);

    test('shows when gap detected and never dismissed', () {
      expect(
        CaptureGapDetector.shouldShowCard(
          captureGapDetected: true,
          latestGapSmsAt: gap1,
          lastDismissedAt: null,
          dismissedGapSmsAt: null,
          now: dismissedAt,
        ),
        isTrue,
      );
    });

    test('suppresses within 7 days of dismissal even if a newer gap arrives', () {
      expect(
        CaptureGapDetector.shouldShowCard(
          captureGapDetected: true,
          latestGapSmsAt: gap2,
          lastDismissedAt: dismissedAt,
          dismissedGapSmsAt: gap1,
          now: dismissedAt.add(const Duration(days: 6)),
        ),
        isFalse,
      );
    });

    test('suppresses after 7 days if no new gap occurred since dismissal', () {
      expect(
        CaptureGapDetector.shouldShowCard(
          captureGapDetected: true,
          latestGapSmsAt: gap1,
          lastDismissedAt: dismissedAt,
          dismissedGapSmsAt: gap1,
          now: dismissedAt.add(const Duration(days: 8)),
        ),
        isFalse,
      );
    });

    test('re-shows after 7 days only when a newer gap occurred', () {
      expect(
        CaptureGapDetector.shouldShowCard(
          captureGapDetected: true,
          latestGapSmsAt: gap2,
          lastDismissedAt: dismissedAt,
          dismissedGapSmsAt: gap1,
          now: dismissedAt.add(const Duration(days: 7)),
        ),
        isTrue,
      );
    });
  });

  group('ListenerPromptPolicy.shouldShowCard (14-day frequency cap)', () {
    final dismissedAt = DateTime(2026, 12, 1, 12, 0);

    test('never shows when listener is required or already enabled', () {
      expect(
        ListenerPromptPolicy.shouldShowCard(
          listenerEnabled: false,
          listenerRequired: true,
          lastDismissedAt: null,
          now: dismissedAt,
        ),
        isFalse,
      );
      expect(
        ListenerPromptPolicy.shouldShowCard(
          listenerEnabled: true,
          listenerRequired: false,
          lastDismissedAt: null,
          now: dismissedAt,
        ),
        isFalse,
      );
    });

    test('shows once until dismissed, then suppresses for 14 days', () {
      expect(
        ListenerPromptPolicy.shouldShowCard(
          listenerEnabled: false,
          listenerRequired: false,
          lastDismissedAt: null,
          now: dismissedAt,
        ),
        isTrue,
      );
      expect(
        ListenerPromptPolicy.shouldShowCard(
          listenerEnabled: false,
          listenerRequired: false,
          lastDismissedAt: dismissedAt,
          now: dismissedAt.add(const Duration(days: 13)),
        ),
        isFalse,
      );
      expect(
        ListenerPromptPolicy.shouldShowCard(
          listenerEnabled: false,
          listenerRequired: false,
          lastDismissedAt: dismissedAt,
          now: dismissedAt.add(const Duration(days: 14)),
        ),
        isTrue,
      );
    });
  });
}
