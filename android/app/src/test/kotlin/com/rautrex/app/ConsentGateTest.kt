package com.rautrex.app

import android.content.SharedPreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Proxy

class ConsentGateTest {

    private class InMemoryPrefs {
        val data = mutableMapOf<String, Any?>()

        fun asSharedPreferences(): SharedPreferences {
            lateinit var editorProxy: SharedPreferences.Editor
            editorProxy = Proxy.newProxyInstance(
                SharedPreferences.Editor::class.java.classLoader,
                arrayOf(SharedPreferences.Editor::class.java)
            ) { _, method, args ->
                when (method.name) {
                    "putBoolean" -> {
                        data[args[0] as String] = args[1] as Boolean
                        editorProxy
                    }
                    "putString" -> {
                        data[args[0] as String] = args[1] as String?
                        editorProxy
                    }
                    "clear" -> {
                        data.clear()
                        editorProxy
                    }
                    "apply" -> null
                    "commit" -> true
                    else -> null
                }
            } as SharedPreferences.Editor

            return Proxy.newProxyInstance(
                SharedPreferences::class.java.classLoader,
                arrayOf(SharedPreferences::class.java)
            ) { _, method, args ->
                when (method.name) {
                    "getBoolean" -> (data[args[0] as String] as? Boolean) ?: (args[1] as Boolean)
                    "getString" -> (data[args[0] as String] as? String) ?: (args[1] as String?)
                    "contains" -> data.containsKey(args[0] as String)
                    "edit" -> editorProxy
                    else -> null
                }
            } as SharedPreferences
        }
    }

    @Test
    fun `missing consent defaults to false and drops background capture`() {
        val prefs = InMemoryPrefs().asSharedPreferences()
        assertFalse(ConsentGate.hasConsent(prefs))

        var executed = false
        val result = ConsentGate.runIfConsented(prefs) {
            executed = true
            "parsed"
        }
        assertFalse(executed)
        assertNull(result)
    }

    @Test
    fun `granted consent without age confirmation still denies capture`() {
        val prefs = InMemoryPrefs().asSharedPreferences()
        ConsentGate.setConsentState(
            prefs = prefs,
            granted = true,
            version = "1.0",
            consentAt = "2026-12-16T12:00:00Z",
            ageConfirmed = false
        )
        assertFalse(ConsentGate.hasConsent(prefs))
    }

    @Test
    fun `granted consent with age confirmation allows capture and withdraw drops it again`() {
        val backing = InMemoryPrefs()
        val prefs = backing.asSharedPreferences()

        ConsentGate.setConsentState(
            prefs = prefs,
            granted = true,
            version = "1.0",
            consentAt = "2026-12-16T12:00:00Z",
            ageConfirmed = true
        )
        assertTrue(ConsentGate.hasConsent(prefs))

        val allowed = ConsentGate.runIfConsented(prefs) {
            SmsParser.parse(
                body = "A/c X1682 debited INR 89.00 Dt 06-12-26 12:12:10 to Anamika general thru UPI:634023586564.Bal INR 13423.50 -PNB",
                sender = "JM-PNBSMS-S",
                receivedAtMillis = 1796559130000L
            )
        }
        assertEquals(89.00, allowed!!.amount, 0.001)

        // Withdraw consent -> immediately clears and blocks capture
        ConsentGate.clearConsent(prefs)
        assertFalse(ConsentGate.hasConsent(prefs))
        assertTrue(backing.data.isEmpty())

        val dropped = ConsentGate.runIfConsented(prefs) {
            SmsParser.parse(
                body = "A/c X1682 debited INR 50.00 Dt 06-12-26 12:15:10 to Tea Shop thru UPI:634026247104.Bal INR 13373.50 -PNB",
                sender = "JM-PNBSMS-S",
                receivedAtMillis = 1796559310000L
            )
        }
        assertNull(dropped)
    }
}
