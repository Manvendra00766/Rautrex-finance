package com.rautrex.app

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.provider.Telephony
import android.view.WindowManager
import java.util.Locale
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    private val CHANNEL = "com.rautrex.app/sms_channel"
    private val NOTIFICATION_CHANNEL = "com.rautrex.app/notification_channel"
    private val SECURITY_CHANNEL = "com.rautrex.app/security_channel"
    private val NATIVE_QUEUE_CHANNEL = "rautrex/native_queue"
    private val BUDGET_CHANNEL = "com.rautrex.app/budget_channel"
    private val queueExecutor = Executors.newSingleThreadExecutor()
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private val SMS_PERMISSION_REQUEST_CODE = 101
    private val NOTIFICATION_PERMISSION_REQUEST_CODE = 102

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!BuildConfig.DEBUG) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        val notificationChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIFICATION_CHANNEL)
        val securityChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_CHANNEL)
        val nativeQueueChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NATIVE_QUEUE_CHANNEL)
        val budgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BUDGET_CHANNEL)

        budgetChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "syncBudgetState" -> {
                    val budgetPaise = (call.argument<Number>("budgetPaise"))?.toLong() ?: -1L
                    val spentPaise = (call.argument<Number>("spentPaise"))?.toLong() ?: 0L
                    val periodStartMillis = (call.argument<Number>("periodStartMillis"))?.toLong() ?: 0L
                    val periodEndMillis = (call.argument<Number>("periodEndMillis"))?.toLong() ?: 0L
                    val alertPercent = (call.argument<Number>("alertPercent"))?.toInt() ?: 80
                    val warnedFired = call.argument<Boolean>("warnedFired") ?: false
                    val exceededFired = call.argument<Boolean>("exceededFired") ?: false
                    val notificationsEnabled = call.argument<Boolean>("notificationsEnabled") ?: true
                    val periodKey = call.argument<String>("periodKey") ?: ""
                    val monthStartDay = (call.argument<Number>("monthStartDay"))?.toInt() ?: 1

                    BudgetNotificationManager.syncFromDart(
                        context = applicationContext,
                        budgetPaise = budgetPaise,
                        spentPaise = spentPaise,
                        periodStartMillis = periodStartMillis,
                        periodEndMillis = periodEndMillis,
                        alertPercent = alertPercent,
                        warnedFired = warnedFired,
                        exceededFired = exceededFired,
                        notificationsEnabled = notificationsEnabled,
                        periodKey = periodKey,
                        monthStartDay = monthStartDay
                    )
                    result.success(true)
                }
                "fireBudgetAlert" -> {
                    val type = call.argument<String>("type") ?: ""
                    val spentPaise = (call.argument<Number>("spentPaise"))?.toLong() ?: 0L
                    val budgetPaise = (call.argument<Number>("budgetPaise"))?.toLong() ?: 0L
                    val alertPercent = (call.argument<Number>("alertPercent"))?.toInt() ?: 80

                    BudgetNotificationManager.fireAlertFromDart(
                        context = applicationContext,
                        type = type,
                        spentPaise = spentPaise,
                        budgetPaise = budgetPaise,
                        alertPercent = alertPercent
                    )
                    result.success(true)
                }
                "cancelAllBudgetNotifications" -> {
                    BudgetNotificationManager.cancelAllNotifications(applicationContext)
                    result.success(true)
                }
                "readMirroredAlertFlags" -> {
                    result.success(
                        BudgetNotificationManager.readMirroredAlertFlags(applicationContext)
                    )
                }
                else -> result.notImplemented()
            }
        }

        nativeQueueChannel.setMethodCallHandler { call, result ->
            val store = PendingSmsStore.getInstance(applicationContext)
            when (call.method) {
                "getPendingSms" -> {
                    queueExecutor.execute {
                        try {
                            val rows = store.getPendingSms()
                            runOnUiThread { result.success(rows) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("QUEUE_ERROR", e.message, null) }
                        }
                    }
                }
                "markSynced" -> {
                    val rawIds = call.argument<List<*>>("ids") ?: (call.arguments as? List<*>) ?: emptyList<Any>()
                    val ids = rawIds.mapNotNull { (it as? Number)?.toLong() }
                    queueExecutor.execute {
                        try {
                            val count = store.markSmsSynced(ids)
                            runOnUiThread { result.success(count) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("QUEUE_ERROR", e.message, null) }
                        }
                    }
                }
                "getPendingNotifications" -> {
                    queueExecutor.execute {
                        try {
                            val rows = store.getPendingNotifications()
                            runOnUiThread { result.success(rows) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("QUEUE_ERROR", e.message, null) }
                        }
                    }
                }
                "markNotificationsSynced" -> {
                    val rawIds = call.argument<List<*>>("ids") ?: (call.arguments as? List<*>) ?: emptyList<Any>()
                    val ids = rawIds.mapNotNull { (it as? Number)?.toLong() }
                    queueExecutor.execute {
                        try {
                            val count = store.markNotificationsSynced(ids)
                            runOnUiThread { result.success(count) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("QUEUE_ERROR", e.message, null) }
                        }
                    }
                }
                "deleteSyncedQueueRows" -> {
                    queueExecutor.execute {
                        try {
                            val count = store.deleteSyncedRows()
                            clearDebugSharedPreferences()
                            runOnUiThread { result.success(count) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("QUEUE_ERROR", e.message, null) }
                        }
                    }
                }
                "setConsentState" -> {
                    val granted = call.argument<Boolean>("granted") ?: false
                    val version = call.argument<String>("version") ?: ""
                    val consentAt = call.argument<String>("consentAt") ?: ""
                    val ageConfirmed = call.argument<Boolean>("ageConfirmed") ?: false
                    ConsentGate.setConsentState(
                        context = applicationContext,
                        granted = granted,
                        version = version,
                        consentAt = consentAt,
                        ageConfirmed = ageConfirmed
                    )
                    result.success(true)
                }
                "getConsentState" -> {
                    result.success(
                        mapOf(
                            "granted" to ConsentGate.hasConsent(applicationContext)
                        )
                    )
                }
                "clearNativeQueue" -> {
                    queueExecutor.execute {
                        try {
                            val count = store.clearAllTables()
                            runOnUiThread { result.success(count) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("QUEUE_ERROR", e.message, null) }
                        }
                    }
                }
                "clearNativePrefs" -> {
                    clearAllNativeSharedPreferences()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Attach live foreground payment-app notification callback
        RautrexNotificationListener.onNotificationListener = { payload ->
            runOnUiThread {
                notificationChannel.invokeMethod("onNotificationReceived", payload)
            }
        }

        notificationChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationListenerEnabled" -> {
                    val enabledPackages = NotificationManagerCompat.getEnabledListenerPackages(this)
                    result.success(enabledPackages.contains(packageName))
                }
                "openNotificationListenerSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SETTINGS_ERROR", e.message, null)
                    }
                }
                "setNotificationCaptureEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    val prefs = getSharedPreferences(
                        RautrexNotificationListener.PREFS_NAME,
                        Context.MODE_PRIVATE
                    )
                    prefs.edit()
                        .putBoolean(RautrexNotificationListener.KEY_CAPTURE_ENABLED, enabled)
                        .apply()
                    result.success(true)
                }
                "getNotificationCaptureEnabled" -> {
                    val prefs = getSharedPreferences(
                        RautrexNotificationListener.PREFS_NAME,
                        Context.MODE_PRIVATE
                    )
                    result.success(prefs.getBoolean(RautrexNotificationListener.KEY_CAPTURE_ENABLED, true))
                }
                "getLastPaymentNotificationSeenAt" -> {
                    val prefs = getSharedPreferences(
                        RautrexNotificationListener.PREFS_NAME,
                        Context.MODE_PRIVATE
                    )
                    if (prefs.contains(RautrexNotificationListener.KEY_LAST_PAYMENT_NOTIFICATION_SEEN_AT)) {
                        result.success(
                            prefs.getLong(
                                RautrexNotificationListener.KEY_LAST_PAYMENT_NOTIFICATION_SEEN_AT,
                                0L
                            )
                        )
                    } else {
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        securityChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setFlagSecure" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        if (!BuildConfig.DEBUG || enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Attach live foreground SMS callback
        SmsReceiver.onSmsListener = { sender, body, timestamp ->
            runOnUiThread {
                channel.invokeMethod(
                    "onSmsReceived",
                    mapOf(
                        "sender" to sender,
                        "body" to body,
                        "timestamp" to timestamp
                    )
                )
            }
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkSmsPermissions" -> {
                    val readGranted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.READ_SMS
                    ) == PackageManager.PERMISSION_GRANTED

                    val receiveGranted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECEIVE_SMS
                    ) == PackageManager.PERMISSION_GRANTED

                    // If not granted, check if permanently denied ("Don't ask again")
                    val isPermanentlyDenied = (!readGranted && !ActivityCompat.shouldShowRequestPermissionRationale(this, Manifest.permission.READ_SMS)) ||
                            (!receiveGranted && !ActivityCompat.shouldShowRequestPermissionRationale(this, Manifest.permission.RECEIVE_SMS))

                    result.success(
                        mapOf(
                            "granted" to (readGranted && receiveGranted),
                            "read" to readGranted,
                            "receive" to receiveGranted,
                            "permanentlyDenied" to isPermanentlyDenied
                        )
                    )
                }

                "requestSmsPermissions" -> {
                    val readGranted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.READ_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    val receiveGranted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECEIVE_SMS
                    ) == PackageManager.PERMISSION_GRANTED

                    if (readGranted && receiveGranted) {
                        result.success(true)
                    } else {
                        pendingPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.READ_SMS, Manifest.permission.RECEIVE_SMS),
                            SMS_PERMISSION_REQUEST_CODE
                        )
                    }
                }

                "checkNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        result.success(
                            mapOf(
                                "granted" to true,
                                "permanentlyDenied" to false
                            )
                        )
                    } else {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.POST_NOTIFICATIONS
                        ) == PackageManager.PERMISSION_GRANTED
                        val permanentlyDenied = !granted &&
                            !ActivityCompat.shouldShowRequestPermissionRationale(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS
                            )
                        result.success(
                            mapOf(
                                "granted" to granted,
                                "permanentlyDenied" to permanentlyDenied
                            )
                        )
                    }
                }

                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        result.success(true)
                    } else {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.POST_NOTIFICATIONS
                        ) == PackageManager.PERMISSION_GRANTED
                        if (granted) {
                            result.success(true)
                        } else {
                            pendingNotificationPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                NOTIFICATION_PERMISSION_REQUEST_CODE
                            )
                        }
                    }
                }

                "openAppSettings" -> {
                    if (openAppDetailsSettings()) {
                        result.success(true)
                    } else {
                        result.error("SETTINGS_ERROR", "Unable to open app settings", null)
                    }
                }

                "getDeviceManufacturer" -> {
                    result.success(Build.MANUFACTURER ?: "")
                }

                "openOemBackgroundSettings" -> {
                    val intents = buildOemBackgroundIntents(Build.MANUFACTURER ?: "")
                    result.success(launchFirstIntentOrFallback(intents))
                }

                "openBatteryOptimizationSettings" -> {
                    val candidates = buildList {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            add(
                                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                            )
                        }
                    }
                    result.success(launchFirstIntentOrFallback(candidates))
                }

                "getInboxSms" -> {
                    if (!ConsentGate.hasConsent(applicationContext)) {
                        result.success(emptyList<Map<String, Any>>())
                        return@setMethodCallHandler
                    }
                    val hasReadPermission = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.READ_SMS
                    ) == PackageManager.PERMISSION_GRANTED

                    if (!hasReadPermission) {
                        result.error("PERMISSION_DENIED", "READ_SMS permission not granted", null)
                        return@setMethodCallHandler
                    }

                    val sinceTimestamp = call.argument<Number>("sinceTimestamp")?.toLong()
                    val days = (call.argument<Int>("days") ?: 180).toLong()
                    val cutoffTimestamp = if (sinceTimestamp != null && sinceTimestamp > 0L) {
                        sinceTimestamp
                    } else {
                        System.currentTimeMillis() - (days * 24L * 60L * 60L * 1000L)
                    }

                    val messages = ArrayList<Map<String, Any>>()
                    try {
                        val projection = arrayOf(
                            Telephony.Sms.Inbox.BODY,
                            Telephony.Sms.Inbox.ADDRESS,
                            Telephony.Sms.Inbox.DATE
                        )
                        val selection = "${Telephony.Sms.Inbox.DATE} >= ?"
                        val selectionArgs = arrayOf(cutoffTimestamp.toString())
                        val sortOrder = "${Telephony.Sms.Inbox.DATE} DESC"

                        val cursor = contentResolver.query(
                            Telephony.Sms.Inbox.CONTENT_URI,
                            projection,
                            selection,
                            selectionArgs,
                            sortOrder
                        )

                        cursor?.use {
                            val bodyIndex = it.getColumnIndex(Telephony.Sms.Inbox.BODY)
                            val addressIndex = it.getColumnIndex(Telephony.Sms.Inbox.ADDRESS)
                            val dateIndex = it.getColumnIndex(Telephony.Sms.Inbox.DATE)

                            while (it.moveToNext()) {
                                val body = if (bodyIndex != -1) it.getString(bodyIndex) ?: "" else ""
                                val address = if (addressIndex != -1) it.getString(addressIndex) ?: "" else ""
                                val date = if (dateIndex != -1) it.getLong(dateIndex) else 0L

                                messages.add(
                                    mapOf(
                                        "body" to body,
                                        "sender" to address,
                                        "timestamp" to date
                                    )
                                )
                            }
                        }
                        result.success(messages)
                    } catch (e: Exception) {
                        result.error("QUERY_ERROR", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SMS_PERMISSION_REQUEST_CODE) {
            val allGranted = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingPermissionResult?.success(allGranted)
            pendingPermissionResult = null
        } else if (requestCode == NOTIFICATION_PERMISSION_REQUEST_CODE) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotificationPermissionResult?.success(granted)
            pendingNotificationPermissionResult = null
        }
    }

    private fun openAppDetailsSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", packageName, null)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun launchFirstIntentOrFallback(candidates: List<Intent>): Boolean {
        for (intent in candidates) {
            try {
                startActivity(intent)
                return true
            } catch (_: Exception) {
                // Try next OEM/system intent
            }
        }
        return openAppDetailsSettings()
    }

    private fun buildOemBackgroundIntents(manufacturer: String): List<Intent> {
        val m = manufacturer.trim().lowercase(Locale.US)
        val components = when {
            m.contains("xiaomi") || m.contains("redmi") || m.contains("poco") -> listOf(
                ComponentName(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.autostart.AutoStartManagementActivity"
                ),
                ComponentName(
                    "com.miui.securitycenter",
                    "com.miui.powercenter.PowerSettings"
                )
            )
            m.contains("oppo") || m.contains("realme") || m.contains("oneplus") -> listOf(
                ComponentName(
                    "com.coloros.safecenter",
                    "com.coloros.safecenter.permission.startup.StartupAppListActivity"
                ),
                ComponentName(
                    "com.oplus.battery",
                    "com.oplus.powermanager.fuelgaue.PowerControlActivity"
                ),
                ComponentName(
                    "com.coloros.safecenter",
                    "com.coloros.safecenter.startupapp.StartupAppListActivity"
                ),
                ComponentName(
                    "com.oneplus.security",
                    "com.oneplus.security.chainlaunch.view.ChainLaunchAppListActivity"
                )
            )
            m.contains("vivo") || m.contains("iqoo") -> listOf(
                ComponentName(
                    "com.iqoo.secure",
                    "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"
                ),
                ComponentName(
                    "com.vivo.permissionmanager",
                    "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"
                )
            )
            m.contains("huawei") || m.contains("honor") -> listOf(
                ComponentName(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"
                ),
                ComponentName(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.optimize.process.ProtectActivity"
                )
            )
            m.contains("samsung") -> listOf(
                ComponentName(
                    "com.samsung.android.lool",
                    "com.samsung.android.sm.ui.battery.BatteryActivity"
                ),
                ComponentName(
                    "com.samsung.android.sm",
                    "com.samsung.android.sm.ui.battery.BatteryActivity"
                )
            )
            else -> emptyList()
        }

        return components.map { component ->
            Intent().apply {
                this.component = component
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        }
    }

    private fun clearAllNativeSharedPreferences() {
        val prefFiles = listOf(
            ConsentGate.PREFS_NAME,
            RautrexNotificationListener.PREFS_NAME,
            BudgetNotificationManager.PREFS_NAME,
            "FlutterSharedPreferences",
            "${packageName}_preferences"
        )
        for (name in prefFiles) {
            getSharedPreferences(name, Context.MODE_PRIVATE).edit().clear().apply()
        }
    }

    private fun clearDebugSharedPreferences() {
        val prefFiles = listOf(
            RautrexNotificationListener.PREFS_NAME,
            BudgetNotificationManager.PREFS_NAME,
            "FlutterSharedPreferences"
        )
        for (name in prefFiles) {
            val prefs = getSharedPreferences(name, Context.MODE_PRIVATE)
            val debugKeys = prefs.all.keys.filter {
                it.startsWith("debug_") || it.contains("diagnostics", ignoreCase = true)
            }
            if (debugKeys.isNotEmpty()) {
                val editor = prefs.edit()
                for (k in debugKeys) editor.remove(k)
                editor.apply()
            }
        }
    }

    override fun onDestroy() {
        SmsReceiver.onSmsListener = null
        RautrexNotificationListener.onNotificationListener = null
        super.onDestroy()
    }
}
