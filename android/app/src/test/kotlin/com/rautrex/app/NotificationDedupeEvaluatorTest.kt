package com.rautrex.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class NotificationDedupeEvaluatorTest {
    private val baseTime = 1_765_800_000_000L

    @Test
    fun `notification-only Rs 49 payment creates one row`() {
        val debitPaise = BudgetAlertEvaluator.extractPaymentAppDebitPaise(
            packageName = "com.google.android.apps.nbu.paisa.user",
            title = "Paid ₹49.00",
            text = "Paid ₹49 to Local Chai",
            bigText = ""
        )
        assertEquals(4900L, debitPaise)

        val rows = NotificationDedupeEvaluator.mergeDuplicates(
            listOf(
                NotificationDedupeEvaluator.TxRecord(
                    id = 1L,
                    amountPaise = debitPaise!!,
                    direction = "DEBIT",
                    merchant = "Local Chai",
                    timestampMillis = baseTime,
                    sourceType = NotificationDedupeEvaluator.SourceType.NOTIFICATION,
                    sourceApp = "com.google.android.apps.nbu.paisa.user",
                    notificationKey = "gpay|1"
                )
            )
        )
        assertEquals(1, rows.size)
        assertEquals(4900L, rows.single().amountPaise)
        assertNull(rows.single().upiRef)
    }

    @Test
    fun `SMS and notification for Rs 800 within 60s merge to one row with SMS ref and notification payee`() {
        val merged = NotificationDedupeEvaluator.mergeDuplicates(
            listOf(
                NotificationDedupeEvaluator.TxRecord(
                    id = 1L,
                    amountPaise = 80000L,
                    direction = "DEBIT",
                    merchant = "Roastery Coffee",
                    timestampMillis = baseTime,
                    sourceType = NotificationDedupeEvaluator.SourceType.NOTIFICATION,
                    sourceApp = "com.google.android.apps.nbu.paisa.user",
                    notificationKey = "gpay|800"
                ),
                NotificationDedupeEvaluator.TxRecord(
                    id = 2L,
                    amountPaise = 80000L,
                    direction = "DEBIT",
                    merchant = "Unknown payee",
                    timestampMillis = baseTime + 45_000L,
                    sourceType = NotificationDedupeEvaluator.SourceType.SMS,
                    upiRef = "634099881122",
                    accountSuffix = "1234"
                )
            )
        )

        assertEquals(1, merged.size)
        assertEquals("634099881122", merged.single().upiRef)
        assertEquals("Roastery Coffee", merged.single().merchant)
        assertEquals(NotificationDedupeEvaluator.SourceType.SMS, merged.single().sourceType)
    }

    @Test
    fun `two identical Rs 1 notifications 20 seconds apart from same app stay two rows`() {
        val merged = NotificationDedupeEvaluator.mergeDuplicates(
            listOf(
                NotificationDedupeEvaluator.TxRecord(
                    id = 1L,
                    amountPaise = 100L,
                    direction = "DEBIT",
                    merchant = "Tea Shop",
                    timestampMillis = baseTime,
                    sourceType = NotificationDedupeEvaluator.SourceType.NOTIFICATION,
                    sourceApp = "com.phonepe.app",
                    notificationKey = "phonepe|1"
                ),
                NotificationDedupeEvaluator.TxRecord(
                    id = 2L,
                    amountPaise = 100L,
                    direction = "DEBIT",
                    merchant = "Tea Shop",
                    timestampMillis = baseTime + 20_000L,
                    sourceType = NotificationDedupeEvaluator.SourceType.NOTIFICATION,
                    sourceApp = "com.phonepe.app",
                    notificationKey = "phonepe|2"
                )
            )
        )

        assertEquals(2, merged.size)
    }

    @Test
    fun `SMS already matched to one notification cannot swallow a second notification within 120s`() {
        val merged = NotificationDedupeEvaluator.mergeDuplicates(
            listOf(
                NotificationDedupeEvaluator.TxRecord(
                    id = 1L,
                    amountPaise = 80000L,
                    direction = "DEBIT",
                    merchant = "Cafe A",
                    timestampMillis = baseTime,
                    sourceType = NotificationDedupeEvaluator.SourceType.NOTIFICATION,
                    sourceApp = "com.google.android.apps.nbu.paisa.user",
                    notificationKey = "gpay|1"
                ),
                NotificationDedupeEvaluator.TxRecord(
                    id = 2L,
                    amountPaise = 80000L,
                    direction = "DEBIT",
                    merchant = "Unknown payee",
                    timestampMillis = baseTime + 10_000L,
                    sourceType = NotificationDedupeEvaluator.SourceType.SMS,
                    upiRef = "634011112222",
                    accountSuffix = "1234"
                ),
                NotificationDedupeEvaluator.TxRecord(
                    id = 3L,
                    amountPaise = 80000L,
                    direction = "DEBIT",
                    merchant = "Cafe A",
                    timestampMillis = baseTime + 30_000L,
                    sourceType = NotificationDedupeEvaluator.SourceType.NOTIFICATION,
                    sourceApp = "com.google.android.apps.nbu.paisa.user",
                    notificationKey = "gpay|2"
                )
            )
        )

        assertEquals(2, merged.size)
    }

    @Test
    fun `SMS first then notification merges and prefers real notification payee over UPI credit or VPA`() {
        val merged = NotificationDedupeEvaluator.mergeDuplicates(
            listOf(
                NotificationDedupeEvaluator.TxRecord(
                    id = 10L,
                    amountPaise = 25000L,
                    direction = "DEBIT",
                    merchant = "UPI · tea@okhdfcbank",
                    timestampMillis = baseTime,
                    sourceType = NotificationDedupeEvaluator.SourceType.SMS,
                    upiRef = "634099887766",
                    accountSuffix = "4321"
                ),
                NotificationDedupeEvaluator.TxRecord(
                    id = 11L,
                    amountPaise = 25000L,
                    direction = "DEBIT",
                    merchant = "Chai Corner",
                    timestampMillis = baseTime + 25_000L,
                    sourceType = NotificationDedupeEvaluator.SourceType.NOTIFICATION,
                    sourceApp = "com.phonepe.app",
                    notificationKey = "phonepe|250"
                )
            )
        )

        assertEquals(1, merged.size)
        assertEquals("Chai Corner", merged.single().merchant)
        assertEquals("634099887766", merged.single().upiRef)
        assertEquals("4321", merged.single().accountSuffix)
        assertEquals("com.phonepe.app", merged.single().sourceApp)
    }
}
