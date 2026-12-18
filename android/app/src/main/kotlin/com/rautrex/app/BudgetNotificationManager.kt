package com.rautrex.app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * Manages budget progress and alert notifications on Android and mirrors
 * SharedPreferences state used by closed-app receivers ([SmsReceiver],
 * [RautrexNotificationListener]).
 */
object BudgetNotificationManager {
    private const val TAG = "RautrexBudget"

    const val PREFS_NAME = "rautrex_budget_prefs"
    const val KEY_BUDGET_PAISE = "budget_paise"
    const val KEY_SPENT_PAISE = "spent_paise"
    const val KEY_PERIOD_START = "period_start"
    const val KEY_PERIOD_END = "period_end"
    const val KEY_ALERT_PERCENT = "alert_percent"
    const val KEY_WARNED_FIRED = "warned_fired"
    const val KEY_EXCEEDED_FIRED = "exceeded_fired"
    const val KEY_NOTIFICATIONS_ENABLED = "notifications_enabled"
    const val KEY_PERIOD_KEY = "period_key"
    const val KEY_MONTH_START_DAY = "month_start_day"

    const val CHANNEL_PROGRESS = "budget_progress"
    const val CHANNEL_ALERTS = "budget_alerts"

    const val NOTIF_ID_PROGRESS = 2001
    const val NOTIF_ID_ALERT_WARNING = 2002
    const val NOTIF_ID_ALERT_EXCEEDED = 2003

    @Synchronized
    fun syncFromDart(
        context: Context,
        budgetPaise: Long,
        spentPaise: Long,
        periodStartMillis: Long,
        periodEndMillis: Long,
        alertPercent: Int,
        warnedFired: Boolean,
        exceededFired: Boolean,
        notificationsEnabled: Boolean,
        periodKey: String,
        monthStartDay: Int
    ) {
        val state = BudgetMirrorState(
            budgetPaise = budgetPaise,
            spentPaise = spentPaise,
            periodStartMillis = periodStartMillis,
            periodEndMillis = periodEndMillis,
            alertPercent = alertPercent.coerceIn(1, 100),
            warnedFired = warnedFired,
            exceededFired = exceededFired,
            notificationsEnabled = notificationsEnabled,
            periodKey = periodKey,
            monthStartDay = monthStartDay.coerceIn(1, 31)
        )
        writeState(context, state)

        if (state.budgetPaise <= 0L || !state.notificationsEnabled) {
            cancelAllNotifications(context)
            return
        }

        postProgressNotification(context, state)
    }

    @Synchronized
    fun fireAlertFromDart(
        context: Context,
        type: String,
        spentPaise: Long,
        budgetPaise: Long,
        alertPercent: Int
    ) {
        if (budgetPaise <= 0L) return
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_NOTIFICATIONS_ENABLED, true)) return

        val alertType = when (type.lowercase()) {
            "exceeded" -> BudgetAlertType.EXCEEDED
            "warning" -> BudgetAlertType.WARNING
            else -> BudgetAlertType.NONE
        }
        if (alertType != BudgetAlertType.NONE) {
            postAlertNotification(
                context = context,
                alertType = alertType,
                spentPaise = spentPaise,
                budgetPaise = budgetPaise,
                alertPercent = alertPercent
            )
        }
    }

    @Synchronized
    fun onNativeDebitCaptured(
        context: Context,
        debitAmountPaise: Long,
        txnTimeMillis: Long
    ) {
        val current = readState(context)
        if (current.budgetPaise <= 0L) return

        val result = BudgetAlertEvaluator.evaluateNativeDebit(
            state = current,
            debitAmountPaise = debitAmountPaise,
            txnTimeMillis = txnTimeMillis,
            nowMillis = System.currentTimeMillis()
        )
        writeState(context, result.updatedState)

        if (!result.updatedState.notificationsEnabled) {
            cancelAllNotifications(context)
            return
        }

        postProgressNotification(context, result.updatedState)

        if (result.alertToFire != BudgetAlertType.NONE) {
            postAlertNotification(
                context = context,
                alertType = result.alertToFire,
                spentPaise = result.updatedState.spentPaise,
                budgetPaise = result.updatedState.budgetPaise,
                alertPercent = result.updatedState.alertPercent
            )
        }
    }

    @Synchronized
    fun readMirroredAlertFlags(context: Context): Map<String, Any> {
        val state = readState(context)
        return mapOf(
            "periodKey" to state.periodKey,
            "warnedFired" to state.warnedFired,
            "exceededFired" to state.exceededFired
        )
    }

    @Synchronized
    fun cancelAllNotifications(context: Context) {
        val manager = context.applicationContext
            .getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        manager.cancel(NOTIF_ID_PROGRESS)
        manager.cancel(NOTIF_ID_ALERT_WARNING)
        manager.cancel(NOTIF_ID_ALERT_EXCEEDED)
    }

    private fun readState(context: Context): BudgetMirrorState {
        val prefs = context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return BudgetMirrorState(
            budgetPaise = prefs.getLong(KEY_BUDGET_PAISE, -1L),
            spentPaise = prefs.getLong(KEY_SPENT_PAISE, 0L),
            periodStartMillis = prefs.getLong(KEY_PERIOD_START, 0L),
            periodEndMillis = prefs.getLong(KEY_PERIOD_END, 0L),
            alertPercent = prefs.getInt(KEY_ALERT_PERCENT, 80),
            warnedFired = prefs.getBoolean(KEY_WARNED_FIRED, false),
            exceededFired = prefs.getBoolean(KEY_EXCEEDED_FIRED, false),
            notificationsEnabled = prefs.getBoolean(KEY_NOTIFICATIONS_ENABLED, true),
            periodKey = prefs.getString(KEY_PERIOD_KEY, "") ?: "",
            monthStartDay = prefs.getInt(KEY_MONTH_START_DAY, 1)
        )
    }

    private fun writeState(context: Context, state: BudgetMirrorState) {
        val prefs = context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putLong(KEY_BUDGET_PAISE, state.budgetPaise)
            .putLong(KEY_SPENT_PAISE, state.spentPaise)
            .putLong(KEY_PERIOD_START, state.periodStartMillis)
            .putLong(KEY_PERIOD_END, state.periodEndMillis)
            .putInt(KEY_ALERT_PERCENT, state.alertPercent)
            .putBoolean(KEY_WARNED_FIRED, state.warnedFired)
            .putBoolean(KEY_EXCEEDED_FIRED, state.exceededFired)
            .putBoolean(KEY_NOTIFICATIONS_ENABLED, state.notificationsEnabled)
            .putString(KEY_PERIOD_KEY, state.periodKey)
            .putInt(KEY_MONTH_START_DAY, state.monthStartDay)
            .apply()
    }

    private fun postProgressNotification(context: Context, state: BudgetMirrorState) {
        if (!hasNotificationPermission(context)) return
        val appContext = context.applicationContext
        val manager = appContext
            .getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        ensureChannels(manager)

        val spentText = BudgetAlertEvaluator.formatRupees(state.spentPaise)
        val budgetText = BudgetAlertEvaluator.formatRupees(state.budgetPaise)
        val body = if (state.spentPaise > state.budgetPaise) {
            val overText = BudgetAlertEvaluator.formatRupees(state.spentPaise - state.budgetPaise)
            "$spentText of $budgetText spent · Over by $overText"
        } else {
            val leftText = BudgetAlertEvaluator.formatRupees(state.budgetPaise - state.spentPaise)
            "$spentText of $budgetText spent · $leftText left"
        }

        val maxProgress = 100
        val currentProgress = ((state.spentPaise * 100L) / state.budgetPaise)
            .toInt()
            .coerceIn(0, maxProgress)

        try {
            val notification = NotificationCompat.Builder(appContext, CHANNEL_PROGRESS)
                .setSmallIcon(smallIconRes(appContext))
                .setContentTitle("Monthly budget")
                .setContentText(body)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setCategory(NotificationCompat.CATEGORY_PROGRESS)
                .setProgress(maxProgress, currentProgress, false)
                .setContentIntent(launchAppIntent(appContext))
                .build()
            manager.notify(NOTIF_ID_PROGRESS, notification)
        } catch (e: Exception) {
            RautrexLog.w(TAG, "Failed to post progress notification (${e.javaClass.simpleName})")
        }
    }

    private fun postAlertNotification(
        context: Context,
        alertType: BudgetAlertType,
        spentPaise: Long,
        budgetPaise: Long,
        alertPercent: Int
    ) {
        if (!hasNotificationPermission(context)) return
        val appContext = context.applicationContext
        val manager = appContext
            .getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        ensureChannels(manager)

        val spentText = BudgetAlertEvaluator.formatRupees(spentPaise)
        val budgetText = BudgetAlertEvaluator.formatRupees(budgetPaise)
        val notifId: Int
        val title: String
        val body: String

        when (alertType) {
            BudgetAlertType.WARNING -> {
                notifId = NOTIF_ID_ALERT_WARNING
                title = "Budget alert"
                body = "You've used $alertPercent% of your $budgetText budget"
            }
            BudgetAlertType.EXCEEDED -> {
                notifId = NOTIF_ID_ALERT_EXCEEDED
                title = "Monthly budget exceeded"
                body = "Budget exceeded: you've spent $spentText of $budgetText"
            }
            BudgetAlertType.NONE -> return
        }

        try {
            val notification = NotificationCompat.Builder(appContext, CHANNEL_ALERTS)
                .setSmallIcon(smallIconRes(appContext))
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_STATUS)
                .setContentIntent(launchAppIntent(appContext))
                .build()
            manager.notify(notifId, notification)
        } catch (e: Exception) {
            RautrexLog.w(TAG, "Failed to post alert notification (${e.javaClass.simpleName})")
        }
    }

    private fun ensureChannels(manager: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

        val progressChannel = NotificationChannel(
            CHANNEL_PROGRESS,
            "Budget progress",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Persistent monthly budget progress tracker"
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        manager.createNotificationChannel(progressChannel)

        val alertsChannel = NotificationChannel(
            CHANNEL_ALERTS,
            "Budget alerts",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Alerts when spending approaches or exceeds your monthly budget"
        }
        manager.createNotificationChannel(alertsChannel)
    }

    private fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return ContextCompat.checkSelfPermission(
            context.applicationContext,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun smallIconRes(context: Context): Int {
        val icon = context.applicationInfo.icon
        return if (icon != 0) icon else android.R.drawable.ic_dialog_info
    }

    private fun launchAppIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getActivity(context, 0, intent, flags)
    }
}
