package com.rautrex.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import java.util.concurrent.Executors

/**
 * Receives incoming SMS broadcasts (`android.provider.Telephony.SMS_RECEIVED`).
 *
 * Uses `goAsync()` + a background worker thread so bank SMS parsing and durable native
 * SQLite persistence (`PendingSmsStore`) ALWAYS finish reliably even when the Flutter
 * engine/process is not running.
 */
class SmsReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "RautrexSms"
        private val executor = Executors.newSingleThreadExecutor()
        var onSmsListener: ((String, String, Long) -> Unit)? = null
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!ConsentGate.hasConsent(context)) return

        val pendingResult = goAsync()
        val appContext = context.applicationContext

        executor.execute {
            try {
                val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
                if (messages.isNullOrEmpty()) {
                    RautrexLog.w(TAG, "onReceive empty PDU messages")
                    return@execute
                }

                // Join multipart SMS segments in order
                val sender = messages.firstOrNull()?.displayOriginatingAddress
                    ?: messages.firstOrNull()?.originatingAddress
                    ?: ""
                val body = messages.joinToString(separator = "") { it.messageBody ?: "" }
                val timestamp = messages.firstOrNull()?.timestampMillis ?: System.currentTimeMillis()

                RautrexLog.d(TAG, "onReceive sender=$sender parts=${messages.size}")

                val outcome = SmsParser.parseDetailed(
                    body = body,
                    sender = sender,
                    receivedAtMillis = timestamp
                )
                val parsed = outcome.parsed
                if (parsed == null) {
                    val maskedBody = PrivacyMasker.maskRawText(body)
                    RautrexLog.d(
                        TAG,
                        "skip reason=${outcome.skipReason} sender=$sender body=$maskedBody"
                    )
                    return@execute
                }

                val rowId = PendingSmsStore.getInstance(appContext).insertSms(
                    parsed = parsed,
                    sender = sender,
                    rawBody = body,
                    receivedAtMillis = timestamp
                )
                if (rowId >= 0L) {
                    RautrexLog.d(
                        TAG,
                        "inserted id=$rowId upiRef=${parsed.upiRef ?: "none"} amount=${parsed.amount} dir=${parsed.direction}"
                    )
                    if (parsed.direction.equals("DEBIT", ignoreCase = true)) {
                        val debitPaise = BudgetAlertEvaluator.rupeesToPaise(parsed.amount)
                        val txnTime = parsed.txnTimeMillis ?: timestamp
                        BudgetNotificationManager.onNativeDebitCaptured(
                            context = appContext,
                            debitAmountPaise = debitPaise,
                            txnTimeMillis = txnTime
                        )
                    }
                } else {
                    RautrexLog.d(TAG, "dup-ignored upiRef=${parsed.upiRef ?: "none"}")
                }

                // Optional foreground wake if Dart UI is alive; persistence does not depend on it.
                val liveListener = onSmsListener
                if (liveListener != null) {
                    Handler(Looper.getMainLooper()).post {
                        onSmsListener?.invoke(sender, body, timestamp)
                    }
                }
            } catch (e: Exception) {
                RautrexLog.e(TAG, "onReceive error", e)
            } finally {
                pendingResult.finish()
            }
        }
    }
}
