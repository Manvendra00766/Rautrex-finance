package com.rautrex.app

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.util.concurrent.Executors

/**
 * Listens for allowlisted UPI payment-app notifications and durably queues them into
 * [PendingSmsStore] natively before optionally notifying an active Flutter UI.
 */
class RautrexNotificationListener : NotificationListenerService() {
    companion object {
        private const val TAG = "RautrexSms"
        private val executor = Executors.newSingleThreadExecutor()

        // ALLOWLIST ONLY: Only payment-app notifications from these packages are inspected.
        val ALLOWED_PACKAGES = setOf(
            "com.google.android.apps.nbu.paisa.user", // Google Pay
            "com.phonepe.app",                        // PhonePe
            "net.one97.paytm",                        // Paytm
            "money.super.payments",                   // super.money
            "in.org.npci.upiapp"                      // BHIM
        )

        const val PREFS_NAME = "rautrex_notification_prefs"
        const val KEY_CAPTURE_ENABLED = "notification_capture_enabled"
        const val KEY_LAST_PAYMENT_NOTIFICATION_SEEN_AT = "last_payment_notification_seen_at"

        var onNotificationListener: ((Map<String, Any>) -> Unit)? = null

        fun recordLastPaymentNotificationSeenAt(context: Context, seenAtMillis: Long) {
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val prev = prefs.getLong(KEY_LAST_PAYMENT_NOTIFICATION_SEEN_AT, 0L)
            if (seenAtMillis > prev) {
                prefs.edit().putLong(KEY_LAST_PAYMENT_NOTIFICATION_SEEN_AT, seenAtMillis).apply()
            }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (!ConsentGate.hasConsent(this)) return

        // 1. Allowlist check first — ignore everything else immediately without reading content.
        val packageName = sbn.packageName ?: return
        if (!ALLOWED_PACKAGES.contains(packageName)) return

        // 2. Respect Settings pause toggle without revoking system listener access.
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_CAPTURE_ENABLED, true)) return

        val notification = sbn.notification ?: return

        // 3. Ignore ongoing notifications and group summaries.
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: ""
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString() ?: ""

        if (title.isBlank() && text.isBlank() && bigText.isBlank()) return

        val parsedNotif = NotificationParser.parse(
            packageName = packageName,
            title = title,
            text = text,
            bigText = bigText
        )
        // In release builds, ignore unparsed notifications completely (no diagnostics recording).
        if (parsedNotif == null && !BuildConfig.DEBUG) return

        val postTime = sbn.postTime
        val appContext = applicationContext
        if (parsedNotif != null) {
            recordLastPaymentNotificationSeenAt(appContext, System.currentTimeMillis())
        }
        val notificationKey = PendingSmsStore.buildNotificationDedupeKey(
            packageName = packageName,
            postTimeMillis = postTime,
            title = title,
            text = text,
            bigText = bigText
        )
        val payload = mapOf<String, Any>(
            "package" to packageName,
            "timestamp" to postTime,
            "title" to title,
            "text" to text,
            "bigText" to bigText,
            "notificationKey" to notificationKey
        )

        // Persist parsed fields + masked text natively first so killed-process notifications are never dropped.
        executor.execute {
            try {
                val rowId = PendingSmsStore.getInstance(appContext).insertNotification(
                    packageName = packageName,
                    title = title,
                    text = text,
                    bigText = bigText,
                    postTimeMillis = postTime,
                    receivedAtMillis = System.currentTimeMillis(),
                    parsed = parsedNotif
                )
                if (rowId >= 0L) {
                    RautrexLog.d(TAG, "notif-inserted id=$rowId pkg=$packageName")
                    val debitPaise = if (parsedNotif != null && parsedNotif.direction == "DEBIT") {
                        BudgetAlertEvaluator.rupeesToPaise(parsedNotif.amount)
                    } else {
                        BudgetAlertEvaluator.extractPaymentAppDebitPaise(
                            packageName = packageName,
                            title = title,
                            text = text,
                            bigText = bigText
                        )
                    }
                    if (debitPaise != null && debitPaise > 0L) {
                        BudgetNotificationManager.onNativeDebitCaptured(
                            context = appContext,
                            debitAmountPaise = debitPaise,
                            txnTimeMillis = postTime
                        )
                    }
                } else {
                    RautrexLog.d(TAG, "notif-dup-ignored pkg=$packageName")
                }
            } catch (e: Exception) {
                RautrexLog.e(TAG, "notif-store error", e)
            }
        }

        val liveListener = onNotificationListener
        if (liveListener != null) {
            Handler(Looper.getMainLooper()).post {
                onNotificationListener?.invoke(payload)
            }
        }
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            RautrexLog.w(TAG, "NotificationListener disconnected; requesting rebind")
            requestRebind(ComponentName(this, RautrexNotificationListener::class.java))
        }
    }
}
