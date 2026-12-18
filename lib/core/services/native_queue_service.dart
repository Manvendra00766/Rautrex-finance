import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:rautrex_test/core/parser/notification_parser.dart';
import 'package:rautrex_test/core/parser/sms_parser.dart';
import 'package:rautrex_test/core/rules/category_rule.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/rules/transfer_rule.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/utils/atm_utils.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/core/utils/hash_utils.dart';
import 'package:rautrex_test/core/utils/privacy_masker.dart';
import 'package:rautrex_test/data/datasources/app_database.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/permissions/data/capture_gap_detector.dart';

class NativeSyncResult {
  final int smsFetched;
  final int smsInserted;
  final int notificationsFetched;
  final int notificationsInserted;
  final int skippedDuplicates;

  const NativeSyncResult({
    required this.smsFetched,
    required this.smsInserted,
    required this.notificationsFetched,
    required this.notificationsInserted,
    required this.skippedDuplicates,
  });

  const NativeSyncResult.empty()
      : smsFetched = 0,
        smsInserted = 0,
        notificationsFetched = 0,
        notificationsInserted = 0,
        skippedDuplicates = 0;

  int get totalInserted => smsInserted + notificationsInserted;
}

/// Syncs durably stored native SMS and payment-notification rows from
/// `rautrex/native_queue` (`PendingSmsStore`) into Flutter's [TransactionRepository].
class NativeQueueService {
  static const MethodChannel _defaultChannel = MethodChannel('rautrex/native_queue');
  static const String metadataQueueCleanedKey = 'v8_native_queue_cleaned';

  final MethodChannel _channel;
  Future<NativeSyncResult>? _inFlight;

  NativeQueueService({MethodChannel? channel})
      : _channel = channel ?? _defaultChannel;

  Future<NativeSyncResult> syncNativeQueue({
    required TransactionRepository repository,
    NotificationService? notificationService,
    PromptStateStore? promptStateStore,
    DateTime Function()? nowProvider,
  }) {
    final active = _inFlight;
    if (active != null) return active;

    final future = _doSync(
      repository: repository,
      notificationService: notificationService,
      promptStateStore: promptStateStore,
      nowProvider: nowProvider,
    ).whenComplete(() => _inFlight = null);

    _inFlight = future;
    return future;
  }

  Future<void> _cleanupSyncedQueueRowsOnce(
    TransactionRepository repository,
  ) async {
    if (repository is! SqliteTransactionRepository) return;
    try {
      final db = await AppDatabase.instance.database;
      final existing = await db.query(
        AppDatabase.tableMetadata,
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [metadataQueueCleanedKey],
        limit: 1,
      );
      if (existing.isNotEmpty && existing.first['value'] == '1') {
        return;
      }

      try {
        await _channel.invokeMethod<dynamic>('deleteSyncedQueueRows');
      } on MissingPluginException {
        // Safe in non-Android environments
      } catch (_) {
        // Retry next launch if native call failed
        return;
      }

      await db.insert(
        AppDatabase.tableMetadata,
        {'key': metadataQueueCleanedKey, 'value': '1'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore gracefully in isolated test environments
    }
  }

  Future<NativeSyncResult> _doSync({
    required TransactionRepository repository,
    NotificationService? notificationService,
    PromptStateStore? promptStateStore,
    DateTime Function()? nowProvider,
  }) async {
    int smsFetched = 0;
    int smsInserted = 0;
    int notificationsFetched = 0;
    int notificationsInserted = 0;
    int skippedDuplicates = 0;
    DateTime? latestNotifSeenAt;

    await _cleanupSyncedQueueRowsOnce(repository);

    try {
      final rawSms =
          await _channel.invokeMethod<List<dynamic>>('getPendingSms') ??
              const <dynamic>[];
      smsFetched = rawSms.length;

      final processedSmsIds = <int>[];
      for (final item in rawSms) {
        if (item is! Map<dynamic, dynamic>) continue;
        final id = (item['id'] as num?)?.toInt();
        if (id == null) continue;

        final rawTx = _buildTransactionFromNativeSms(item);
        if (rawTx == null) {
          // Malformed / unconvertible row — remove from queue so it cannot loop forever.
          processedSmsIds.add(id);
          continue;
        }

        final unmaskedRaw = item['raw_body'] as String? ?? '';
        final tx = await _applyMerchantAlias(
          rawTx,
          repository,
          unmaskedVpa: rawTx.vpa ??
              MerchantNormaliser.extractVpa(
                item['merchant'] as String? ?? '',
                unmaskedRaw,
              ),
        );

        try {
          final upiRef = tx.upiRef;
          if (upiRef != null &&
              upiRef.isNotEmpty &&
              await repository.hasUpiRef(upiRef, direction: tx.direction)) {
            skippedDuplicates++;
            processedSmsIds.add(id);
            continue;
          }

          final insertedId = await SmsService.safeInsertOrThrow(repository, tx);
          if (insertedId != null) {
            smsInserted++;
          } else {
            skippedDuplicates++;
          }
          // Confirmed insert or confirmed dedupe match -> delete from native queue.
          processedSmsIds.add(id);
        } catch (_) {
          // Dart insert failed -> keep row in native queue for retry on next sync.
        }
      }

      if (processedSmsIds.isNotEmpty) {
        await _channel.invokeMethod<dynamic>(
          'markSynced',
          {'ids': processedSmsIds},
        );
      }
    } on MissingPluginException {
      return const NativeSyncResult.empty();
    } catch (_) {
      // Ignore native channel failures gracefully so UI initialization keeps working.
    }

    try {
      final rawNotifications = await _channel.invokeMethod<List<dynamic>>(
            'getPendingNotifications',
          ) ??
          const <dynamic>[];
      notificationsFetched = rawNotifications.length;

      final captureEnabled = notificationService != null
          ? await notificationService.getCaptureEnabled()
          : true;

      if (kDebugMode && notificationService != null && rawNotifications.isNotEmpty) {
        await notificationService.diagnostics.ensureLoaded();
      }

      final processedNotifIds = <int>[];
      for (final item in rawNotifications) {
        if (item is! Map<dynamic, dynamic>) continue;
        final id = (item['id'] as num?)?.toInt();
        if (id == null) continue;

        final packageName = (item['package'] as String? ?? '').trim();
        final title = item['title'] as String? ?? '';
        final text = item['text'] as String? ?? '';
        final bigText = item['bigText'] as String? ?? '';
        final ts = (item['timestamp'] as num?)?.toInt() ??
            (item['received_at'] as num?)?.toInt();
        final timestamp = ts != null
            ? DateTime.fromMillisecondsSinceEpoch(ts)
            : DateTime.now();
        final combinedBody = (bigText.isNotEmpty && bigText != text)
            ? (text.isEmpty ? bigText : '$text\n$bigText')
            : text;

        if (!captureEnabled) {
          if (kDebugMode) {
            notificationService.diagnostics.record(
              packageName: packageName,
              title: title,
              text: combinedBody,
              timestamp: timestamp,
              parsed: false,
              source: 'queue',
              reason: 'capture_disabled',
            );
          }
          processedNotifIds.add(id);
          continue;
        }

        final parsedTx = _buildTransactionFromNativeNotification(
          item: item,
          packageName: packageName,
          title: title,
          text: text,
          bigText: bigText,
          combinedBody: combinedBody,
          timestamp: timestamp,
        );

        if (kDebugMode && notificationService != null) {
          notificationService.diagnostics.record(
            packageName: packageName,
            title: title,
            text: combinedBody,
            timestamp: timestamp,
            parsed: parsedTx != null,
            source: 'queue',
            reason: parsedTx == null
                ? NotificationParser.diagnoseUnparsedReason(
                    package: packageName,
                    title: title,
                    text: text,
                    bigText: bigText,
                  )
                : null,
            parsedSummary: parsedTx != null
                ? '${parsedTx.direction.value.toUpperCase()} ${parsedTx.formattedAmount} • ${parsedTx.merchant}'
                : null,
          );
        }

        if (parsedTx != null) {
          if (NotificationParser.allowedPackages.contains(packageName)) {
            final receivedMs = (item['received_at'] as num?)?.toInt();
            final seenAt = receivedMs != null && receivedMs > 0
                ? DateTime.fromMillisecondsSinceEpoch(receivedMs)
                : (nowProvider?.call() ?? DateTime.now());
            if (latestNotifSeenAt == null || seenAt.isAfter(latestNotifSeenAt)) {
              latestNotifSeenAt = seenAt;
            }
          }
          try {
            final tx = await _applyMerchantAlias(
              parsedTx.copyWith(captureSource: TransactionCaptureSource.receiver),
              repository,
              unmaskedVpa: parsedTx.vpa ??
                  MerchantNormaliser.extractVpa(
                    parsedTx.merchant,
                    combinedBody,
                  ),
            );
            final insertedId =
                await SmsService.safeInsertOrThrow(repository, tx);
            if (insertedId != null) {
              notificationsInserted++;
            } else {
              skippedDuplicates++;
            }
            // Confirmed insert or confirmed dedupe match -> delete from native queue.
            processedNotifIds.add(id);
          } catch (_) {
            // Dart insert failed -> keep notification row in native queue for retry.
          }
        } else {
          // Non-transaction notification -> remove from queue.
          processedNotifIds.add(id);
        }
      }

      if (latestNotifSeenAt != null) {
        final store = promptStateStore ??
            (repository is SqliteTransactionRepository
                ? SqlitePromptStateStore()
                : null);
        await store?.setLastPaymentNotificationSeenAt(latestNotifSeenAt);
      }

      if (processedNotifIds.isNotEmpty) {
        await _channel.invokeMethod<dynamic>(
          'markNotificationsSynced',
          {'ids': processedNotifIds},
        );
      }
    } on MissingPluginException {
      // Safe on non-Android/test environments.
    } catch (_) {
      // Ignore native channel failures gracefully.
    }

    return NativeSyncResult(
      smsFetched: smsFetched,
      smsInserted: smsInserted,
      notificationsFetched: notificationsFetched,
      notificationsInserted: notificationsInserted,
      skippedDuplicates: skippedDuplicates,
    );
  }

  Transaction? _buildTransactionFromNativeNotification({
    required Map<dynamic, dynamic> item,
    required String packageName,
    required String title,
    required String text,
    required String bigText,
    required String combinedBody,
    required DateTime timestamp,
  }) {
    final isPreParsed = (item['parsed'] as num?)?.toInt() == 1;
    final nativeAmount = item['amount'];
    if (isPreParsed && nativeAmount is num && nativeAmount.isFinite && nativeAmount > 0) {
      if (!NotificationParser.allowedPackages.contains(packageName)) {
        return null;
      }
      final paise = CurrencyUtils.parseRupeesToPaise(nativeAmount.toStringAsFixed(2));
      if (paise == null || paise <= 0) return null;

      final dirStr = (item['direction'] as String? ?? '').trim().toUpperCase();
      final direction = dirStr == 'CREDIT'
          ? TransactionDirection.credit
          : TransactionDirection.debit;
      final merchant = MerchantNormaliser.normalise(item['merchant'] as String?);
      final upiRef = (item['upi_ref'] as String?)?.trim();
      final effectiveUpiRef =
          (upiRef != null && upiRef.isNotEmpty) ? upiRef : SmsParser.extractUpiRef(combinedBody);
      final unmaskedFull =
          [title, combinedBody].where((s) => s.trim().isNotEmpty).join('\n');
      final extractedVpa =
          MerchantNormaliser.extractVpa(merchant, unmaskedFull);
      final vpa = (extractedVpa != null && !extractedVpa.startsWith('•'))
          ? extractedVpa
          : null;
      final category = CategoryRule.categorise(merchant, unmaskedFull);
      final kind = TransferClassifier.hasTransferKeywords(merchant, unmaskedFull)
          ? TransactionKind.transfer
          : (direction == TransactionDirection.credit
              ? TransactionKind.income
              : TransactionKind.spend);
      final maskedText = PrivacyMasker.maskRawText(unmaskedFull);

      final rawNotifKey = (item['dedupe_key'] as String?)?.trim();
      final effectiveNotifKey = (rawNotifKey != null && rawNotifKey.isNotEmpty)
          ? rawNotifKey
          : '$packageName|${timestamp.millisecondsSinceEpoch}|${HashUtils.sha256Hex(maskedText)}';

      return Transaction(
        amount: paise,
        direction: direction,
        merchant: merchant,
        accountHint: null,
        timestamp: timestamp,
        rawText: maskedText,
        sourceType: TransactionSourceType.notification,
        category: category,
        upiRef: effectiveUpiRef,
        kind: kind,
        sourceApp: packageName,
        notificationKey: effectiveNotifKey,
        vpa: vpa,
      );
    }

    return NotificationParser.parse(
      package: packageName,
      title: title,
      text: text,
      bigText: bigText,
      timestamp: timestamp,
      notificationKey: item['dedupe_key'] as String?,
    );
  }

  Future<Transaction> _applyMerchantAlias(
    Transaction tx,
    TransactionRepository repository, {
    String? unmaskedVpa,
  }) async {
    final candidateVpa = (unmaskedVpa != null &&
            unmaskedVpa.isNotEmpty &&
            !unmaskedVpa.startsWith('•'))
        ? unmaskedVpa.trim().toLowerCase()
        : (tx.vpa ?? MerchantNormaliser.extractVpa(tx.merchant, tx.rawText));
    if (candidateVpa == null || candidateVpa.startsWith('•')) return tx;

    final alias = await repository.getMerchantAlias(candidateVpa);
    if (alias == null) {
      return tx.vpa == candidateVpa ? tx : tx.copyWith(vpa: candidateVpa);
    }

    return tx.copyWith(
      vpa: candidateVpa,
      merchant: alias.displayName,
      category: (alias.category != null && alias.category!.isNotEmpty)
          ? alias.category
          : tx.category,
    );
  }

  Transaction? _buildTransactionFromNativeSms(Map<dynamic, dynamic> row) {
    final rawBody = row['raw_body'] as String? ?? '';
    final sender = (row['sender'] as String? ?? '').trim();
    final txnMs = (row['txn_time_millis'] as num?)?.toInt() ??
        (row['received_at'] as num?)?.toInt();
    final timestamp = txnMs != null
        ? DateTime.fromMillisecondsSinceEpoch(txnMs)
        : DateTime.now();

    final dartParsed = rawBody.isNotEmpty
        ? SmsParser.parse(body: rawBody, sender: sender, timestamp: timestamp)
        : null;

    int? amountPaise;
    final rawAmount = row['amount'];
    if (rawAmount is num && rawAmount.isFinite && rawAmount > 0) {
      amountPaise =
          CurrencyUtils.parseRupeesToPaise(rawAmount.toStringAsFixed(2));
    } else if (rawAmount is String) {
      amountPaise = CurrencyUtils.parseRupeesToPaise(rawAmount);
    }
    amountPaise ??= dartParsed?.amount;
    if (amountPaise == null || amountPaise <= 0) return null;

    final dirStr = (row['direction'] as String? ?? '').trim().toUpperCase();
    final TransactionDirection direction;
    if (dirStr == 'CREDIT') {
      direction = TransactionDirection.credit;
    } else if (dirStr == 'DEBIT') {
      direction = TransactionDirection.debit;
    } else if (dartParsed != null) {
      direction = dartParsed.direction;
    } else {
      direction = TransactionDirection.debit;
    }

    final nativeUpiRef = (row['upi_ref'] as String?)?.trim();
    final upiRef = (nativeUpiRef != null && nativeUpiRef.isNotEmpty)
        ? nativeUpiRef
        : dartParsed?.upiRef;

    final nativeMerchant = (row['merchant'] as String?)?.trim();
    final chosenMerchant = (nativeMerchant != null && nativeMerchant.isNotEmpty)
        ? nativeMerchant
        : (dartParsed?.merchant ??
            (AtmUtils.isAtmWithdrawal(rawBody)
                ? 'ATM Cash Withdrawal'
                : (direction == TransactionDirection.credit
                    ? 'UPI Credit'
                    : 'UPI Transfer')));
    final merchant = MerchantNormaliser.normalise(chosenMerchant);

    final nativeBalance = row['balance'];
    int? balancePaise;
    if (nativeBalance is num && nativeBalance.isFinite && nativeBalance >= 0) {
      balancePaise =
          CurrencyUtils.parseRupeesToPaise(nativeBalance.toStringAsFixed(2));
    }
    balancePaise ??= dartParsed?.balancePaise ??
        (rawBody.isNotEmpty
            ? SmsParser.extractAvailableBalancePaise(rawBody)
            : null);

    final nativeSuffix = (row['account_suffix'] as String?)?.trim();
    final accountHint = (nativeSuffix != null && nativeSuffix.isNotEmpty)
        ? 'XX$nativeSuffix'
        : dartParsed?.accountHint;

    // Compute VPA, category, and transfer kind from parsed fields / unmasked body
    // BEFORE PrivacyMasker scrubs rawText.
    final extractedVpa = dartParsed?.vpa ??
        MerchantNormaliser.extractVpa(merchant, rawBody);
    final vpa = (extractedVpa != null && !extractedVpa.startsWith('•'))
        ? extractedVpa
        : null;
    final category = CategoryRule.categorise(merchant, rawBody);
    final preMaskCandidate = Transaction(
      amount: amountPaise,
      direction: direction,
      merchant: merchant,
      accountHint: accountHint,
      timestamp: timestamp,
      rawText: rawBody,
      sourceType: TransactionSourceType.sms,
      category: category,
      upiRef: upiRef,
      captureSource: TransactionCaptureSource.receiver,
      balancePaise: balancePaise,
      sender: sender.isEmpty ? null : sender,
      vpa: vpa,
    );
    final kind = TransferClassifier.classifySingle(preMaskCandidate);
    final maskedBody = PrivacyMasker.maskRawText(rawBody);
    return preMaskCandidate.copyWith(
      rawText: maskedBody,
      kind: kind,
    );
  }
}
