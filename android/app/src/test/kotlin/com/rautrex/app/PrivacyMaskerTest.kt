package com.rautrex.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PrivacyMaskerTest {

    @Test
    fun `masks full account numbers keeping last 4 digits and replaces UPI refs with bullet`() {
        val raw =
            "HDFC Bank: Rs 450.00 debited from A/c 123456789012 via UPI:634023586564 on 06-12-26."
        val masked = PrivacyMasker.maskRawText(raw)

        assertFalse(masked.contains("12345678"))
        assertTrue(masked.contains("A/c •9012"))
        assertFalse(masked.contains("634023586564"))
        assertTrue(masked.contains("UPI:•"))
        assertTrue(masked.contains("HDFC Bank"))
    }

    @Test
    fun `masks VPA local parts and drops phone numbers while preserving keywords`() {
        val raw =
            "Paid to anamika.store@okicici (or 9876543210@ybl). Not You? Call 18001031906 or +91 98765 43210. SMS BLOCK UPI to 7308080808. -BOI"
        val masked = PrivacyMasker.maskRawText(raw)

        assertFalse(masked.contains("anamika"))
        assertFalse(masked.contains("9876543210"))
        assertFalse(masked.contains("18001031906"))
        assertFalse(masked.contains("98765"))
        assertFalse(masked.contains("7308080808"))
        assertTrue(masked.contains("•••@okicici"))
        assertTrue(masked.contains("•••@ybl"))
        assertTrue(masked.contains("-BOI"))
    }

    @Test
    fun `SmsParser extracts strict availableBalance from Avl Bal only`() {
        val withAvl = SmsParser.parse(
            body = "BOI - Rs.700.00 Credited to your Ac XX5873 on 09-12-26 by UPI ref No.634310574857.Avl Bal 2157.49",
            sender = "JM-BOIIND-S"
        )
        assertNotNull(withAvl)
        assertEquals(2157.49, withAvl!!.availableBalance!!, 0.001)

        val withMinBalOnly = SmsParser.parse(
            body = "A/c XX1234 debited Rs.700.00 to Store. Min Bal Rs. 10000.00. Card Limit Rs. 50000.00",
            sender = "VM-HDFCBK"
        )
        assertNotNull(withMinBalOnly)
        assertNull(withMinBalOnly!!.availableBalance)
    }

    @Test
    fun `NotificationParser parses allowlisted payment app notifications before masking`() {
        val gpay = NotificationParser.parse(
            packageName = "com.google.android.apps.nbu.paisa.user",
            title = "Paid ₹49.00",
            text = "Paid ₹49.00 to Chai Stall UPI Ref 998877665544"
        )
        assertNotNull(gpay)
        assertEquals(49.0, gpay!!.amount, 0.001)
        assertEquals("DEBIT", gpay.direction)
        assertEquals("Chai Stall", gpay.merchant)
        assertEquals("998877665544", gpay.upiRef)

        val promo = NotificationParser.parse(
            packageName = "net.one97.paytm",
            title = "Paytm Offer",
            text = "Earn ₹50 cashback voucher"
        )
        assertNull(promo)

        assertEquals("5873", SmsParser.extractAccountSuffix("Rs.32 debited A/cXX5873"))
        assertEquals("4589", SmsParser.extractAccountSuffix("BOI Rs.700 Credited Ac XX4589"))
        assertEquals("9012", SmsParser.extractAccountSuffix("Debited from A/c 123456789012"))
    }
}
