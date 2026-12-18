package com.rautrex.app

import android.content.Context
import android.content.SharedPreferences

/**
 * Shared consent store readable by both Kotlin background receivers
 * ([SmsReceiver], [RautrexNotificationListener]) and Flutter via MethodChannel.
 *
 * Background capture MUST drop all incoming SMS and notifications immediately
 * (storing nothing and logging nothing) whenever consent is missing or withdrawn.
 */
object ConsentGate {
    const val PREFS_NAME = "rautrex_consent_prefs"
    const val KEY_CONSENT_GRANTED = "consent_granted"
    const val KEY_CONSENT_VERSION = "consent_version"
    const val KEY_CONSENT_AT = "consent_at"
    const val KEY_AGE_CONFIRMED = "age_confirmed"

    fun hasConsent(context: Context): Boolean {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return hasConsent(prefs)
    }

    fun hasConsent(prefs: SharedPreferences): Boolean {
        return prefs.getBoolean(KEY_CONSENT_GRANTED, false) &&
            prefs.getBoolean(KEY_AGE_CONFIRMED, false)
    }

    fun setConsentState(
        context: Context,
        granted: Boolean,
        version: String,
        consentAt: String,
        ageConfirmed: Boolean
    ) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        setConsentState(prefs, granted, version, consentAt, ageConfirmed)
    }

    fun setConsentState(
        prefs: SharedPreferences,
        granted: Boolean,
        version: String,
        consentAt: String,
        ageConfirmed: Boolean
    ) {
        prefs.edit()
            .putBoolean(KEY_CONSENT_GRANTED, granted && ageConfirmed)
            .putString(KEY_CONSENT_VERSION, version)
            .putString(KEY_CONSENT_AT, consentAt)
            .putBoolean(KEY_AGE_CONFIRMED, ageConfirmed)
            .apply()
    }

    fun clearConsent(context: Context) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        clearConsent(prefs)
    }

    fun clearConsent(prefs: SharedPreferences) {
        prefs.edit().clear().apply()
    }

    fun <T> runIfConsented(prefs: SharedPreferences, block: () -> T): T? {
        if (!hasConsent(prefs)) return null
        return block()
    }
}
