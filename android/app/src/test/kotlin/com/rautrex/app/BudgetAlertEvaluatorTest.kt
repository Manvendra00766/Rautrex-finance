package com.rautrex.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

class BudgetAlertEvaluatorTest {
    private val ist = TimeZone.getTimeZone("Asia/Kolkata")

    private fun localMillis(year: Int, monthOneBased: Int, day: Int, hour: Int = 12): Long {
        return Calendar.getInstance(ist, Locale.US).apply {
            clear()
            set(year, monthOneBased - 1, day, hour, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
    }

    @Test
    fun `formatRupees uses Indian grouping and strips trailing dot-zero-zero`() {
        assertEquals("₹3,200", BudgetAlertEvaluator.formatRupees(320000L))
        assertEquals("₹10,000", BudgetAlertEvaluator.formatRupees(1000000L))
        assertEquals("₹10,450", BudgetAlertEvaluator.formatRupees(1045000L))
        assertEquals("₹1,23,456.75", BudgetAlertEvaluator.formatRupees(12345675L))
    }

    @Test
    fun `periodWindowFor clamps monthStartDay 31 to February length`() {
        val midFeb = localMillis(2026, 2, 15)
        val window = BudgetAlertEvaluator.periodWindowFor(midFeb, 31, ist)
        assertEquals(localMillis(2026, 1, 31, 0), window.startMillis)
        assertEquals(localMillis(2026, 2, 28, 0), window.endMillis)
        assertEquals("2026-01", window.periodKey)

        val feb28 = localMillis(2026, 2, 28, 10)
        val nextWindow = BudgetAlertEvaluator.periodWindowFor(feb28, 31, ist)
        assertEquals(localMillis(2026, 2, 28, 0), nextWindow.startMillis)
        assertEquals(localMillis(2026, 3, 31, 0), nextWindow.endMillis)
        assertEquals("2026-02", nextWindow.periodKey)
    }

    @Test
    fun `evaluateNativeDebit fires warning once and exceeded once per period`() {
        val start = localMillis(2026, 12, 1, 0)
        val end = localMillis(2027, 1, 1, 0)
        val initial = BudgetMirrorState(
            budgetPaise = 1000000L, // ₹10,000
            spentPaise = 750000L,   // ₹7,500
            periodStartMillis = start,
            periodEndMillis = end,
            alertPercent = 80,
            warnedFired = false,
            exceededFired = false,
            notificationsEnabled = true,
            periodKey = "2026-12",
            monthStartDay = 1
        )

        // +₹700 -> ₹8,200 (82%): fires WARNING once
        val r1 = BudgetAlertEvaluator.evaluateNativeDebit(
            state = initial,
            debitAmountPaise = 70000L,
            txnTimeMillis = localMillis(2026, 12, 10),
            nowMillis = localMillis(2026, 12, 10),
            timeZone = ist
        )
        assertEquals(BudgetAlertType.WARNING, r1.alertToFire)
        assertEquals(820000L, r1.updatedState.spentPaise)
        assertTrue(r1.updatedState.warnedFired)
        assertFalse(r1.updatedState.exceededFired)

        // +₹500 -> ₹8,700 (87%): does NOT repeat WARNING
        val r2 = BudgetAlertEvaluator.evaluateNativeDebit(
            state = r1.updatedState,
            debitAmountPaise = 50000L,
            txnTimeMillis = localMillis(2026, 12, 11),
            nowMillis = localMillis(2026, 12, 11),
            timeZone = ist
        )
        assertEquals(BudgetAlertType.NONE, r2.alertToFire)
        assertEquals(870000L, r2.updatedState.spentPaise)

        // +₹1,750 -> ₹10,450 (104.5%): fires EXCEEDED once
        val r3 = BudgetAlertEvaluator.evaluateNativeDebit(
            state = r2.updatedState,
            debitAmountPaise = 175000L,
            txnTimeMillis = localMillis(2026, 12, 12),
            nowMillis = localMillis(2026, 12, 12),
            timeZone = ist
        )
        assertEquals(BudgetAlertType.EXCEEDED, r3.alertToFire)
        assertEquals(1045000L, r3.updatedState.spentPaise)
        assertTrue(r3.updatedState.warnedFired)
        assertTrue(r3.updatedState.exceededFired)

        // +₹100 -> ₹10,550: does NOT repeat EXCEEDED
        val r4 = BudgetAlertEvaluator.evaluateNativeDebit(
            state = r3.updatedState,
            debitAmountPaise = 10000L,
            txnTimeMillis = localMillis(2026, 12, 13),
            nowMillis = localMillis(2026, 12, 13),
            timeZone = ist
        )
        assertEquals(BudgetAlertType.NONE, r4.alertToFire)
    }

    @Test
    fun `evaluateNativeDebit resets state and fired flags on period rollover`() {
        val state = BudgetMirrorState(
            budgetPaise = 1000000L,
            spentPaise = 1045000L,
            periodStartMillis = localMillis(2026, 12, 1, 0),
            periodEndMillis = localMillis(2027, 1, 1, 0),
            alertPercent = 80,
            warnedFired = true,
            exceededFired = true,
            notificationsEnabled = true,
            periodKey = "2026-12",
            monthStartDay = 1
        )

        val janTxTime = localMillis(2027, 1, 2, 14)
        val res = BudgetAlertEvaluator.evaluateNativeDebit(
            state = state,
            debitAmountPaise = 50000L,
            txnTimeMillis = janTxTime,
            nowMillis = janTxTime,
            timeZone = ist
        )

        assertTrue(res.periodRolledOver)
        assertEquals(50000L, res.updatedState.spentPaise)
        assertEquals("2027-01", res.updatedState.periodKey)
        assertFalse(res.updatedState.warnedFired)
        assertFalse(res.updatedState.exceededFired)
        assertEquals(BudgetAlertType.NONE, res.alertToFire)
    }

    @Test
    fun `extractPaymentAppDebitPaise captures debits and ignores credits or failures`() {
        assertEquals(
            45000L,
            BudgetAlertEvaluator.extractPaymentAppDebitPaise(
                packageName = "com.google.android.apps.nbu.paisa.user",
                title = "Swiggy",
                text = "Paid ₹450.00",
                bigText = ""
            )
        )
        assertNull(
            BudgetAlertEvaluator.extractPaymentAppDebitPaise(
                packageName = "com.phonepe.app",
                title = "Received ₹500",
                text = "Credited to your bank account",
                bigText = ""
            )
        )
        assertNull(
            BudgetAlertEvaluator.extractPaymentAppDebitPaise(
                packageName = "com.google.android.apps.nbu.paisa.user",
                title = "Payment failed",
                text = "Paid ₹450 failed",
                bigText = ""
            )
        )
    }
}
