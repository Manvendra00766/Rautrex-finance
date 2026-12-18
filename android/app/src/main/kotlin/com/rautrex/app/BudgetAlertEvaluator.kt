package com.rautrex.app

import java.math.BigDecimal
import java.math.BigInteger
import java.math.RoundingMode
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

enum class BudgetAlertType {
    NONE,
    WARNING,
    EXCEEDED
}

data class BudgetMirrorState(
    val budgetPaise: Long,
    val spentPaise: Long,
    val periodStartMillis: Long,
    val periodEndMillis: Long,
    val alertPercent: Int,
    val warnedFired: Boolean,
    val exceededFired: Boolean,
    val notificationsEnabled: Boolean,
    val periodKey: String = "",
    val monthStartDay: Int = 1
)

data class BudgetUpdateResult(
    val updatedState: BudgetMirrorState,
    val alertToFire: BudgetAlertType,
    val periodRolledOver: Boolean
)

data class BudgetPeriodWindow(
    val startMillis: Long,
    val endMillis: Long,
    val periodKey: String
)

/**
 * Pure Kotlin budget period, INR formatting, and threshold crossing evaluator.
 * Kept free of Android framework dependencies so it runs directly in JVM JUnit tests.
 */
object BudgetAlertEvaluator {
    private val NON_DEBIT_WORDS = listOf(
        "received",
        "credited",
        "refund",
        "refunded",
        "cashback",
        "reversed",
        "failed",
        "declined",
        "pending",
        "requested",
        "requesting",
        "collect request",
        "wants you to pay"
    )

    private val DEBIT_ACTION_WORDS = listOf(
        "paid",
        "sent",
        "debited",
        "payment of",
        "you paid",
        "money sent",
        "paid to"
    )

    private val AMOUNT_REGEX = Regex(
        """(?:₹|rs\.?|inr)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)""",
        RegexOption.IGNORE_CASE
    )

    fun rupeesToPaise(amountRupees: Double): Long {
        if (!amountRupees.isFinite() || amountRupees <= 0.0) return 0L
        return BigDecimal.valueOf(amountRupees)
            .movePointRight(2)
            .setScale(0, RoundingMode.HALF_UP)
            .toLong()
    }

    /**
     * Formats integer paise using Indian grouping, omitting `.00` for whole rupee
     * amounts while preserving exact paise when non-zero (e.g. `₹3,200`, `₹3,200.50`).
     */
    fun formatRupees(paise: Long): String {
        val negative = paise < 0L
        val absPaise = kotlin.math.abs(paise)
        val rupees = absPaise / 100L
        val remainder = absPaise % 100L
        val grouped = formatIndianGrouping(rupees)
        val prefix = if (negative) "-₹" else "₹"
        return if (remainder == 0L) {
            "$prefix$grouped"
        } else {
            val decimals = remainder.toString().padStart(2, '0')
            "$prefix$grouped.$decimals"
        }
    }

    private fun formatIndianGrouping(rupees: Long): String {
        val raw = rupees.toString()
        if (raw.length <= 3) return raw
        val last3 = raw.substring(raw.length - 3)
        var rem = raw.substring(0, raw.length - 3)
        val chunks = ArrayList<String>()
        while (rem.length > 2) {
            chunks.add(rem.substring(rem.length - 2))
            rem = rem.substring(0, rem.length - 2)
        }
        if (rem.isNotEmpty()) {
            chunks.add(rem)
        }
        return chunks.reversed().joinToString(",") + "," + last3
    }

    /**
     * Computes `[startMillis, endMillis)` for [timeMillis] using [monthStartDay] (1-31)
     * in [timeZone], clamping days 29-31 to each month's length.
     */
    fun periodWindowFor(
        timeMillis: Long,
        monthStartDay: Int,
        timeZone: TimeZone = TimeZone.getDefault()
    ): BudgetPeriodWindow {
        val targetDay = monthStartDay.coerceIn(1, 31)
        val cal = Calendar.getInstance(timeZone, Locale.US).apply {
            this.timeInMillis = timeMillis
        }
        val year = cal.get(Calendar.YEAR)
        val month = cal.get(Calendar.MONTH)
        val day = cal.get(Calendar.DAY_OF_MONTH)

        val thisMax = daysInMonth(year, month, timeZone)
        val thisBoundary = targetDay.coerceIn(1, thisMax)

        val startCal = Calendar.getInstance(timeZone, Locale.US).apply {
            clear()
        }
        val endCal = Calendar.getInstance(timeZone, Locale.US).apply {
            clear()
        }

        if (day >= thisBoundary) {
            startCal.set(year, month, thisBoundary, 0, 0, 0)
            startCal.set(Calendar.MILLISECOND, 0)

            val nextYearMonth = addMonths(year, month, 1)
            val nextBoundary = targetDay.coerceIn(
                1,
                daysInMonth(nextYearMonth.first, nextYearMonth.second, timeZone)
            )
            endCal.set(nextYearMonth.first, nextYearMonth.second, nextBoundary, 0, 0, 0)
            endCal.set(Calendar.MILLISECOND, 0)
        } else {
            val prevYearMonth = addMonths(year, month, -1)
            val prevBoundary = targetDay.coerceIn(
                1,
                daysInMonth(prevYearMonth.first, prevYearMonth.second, timeZone)
            )
            startCal.set(prevYearMonth.first, prevYearMonth.second, prevBoundary, 0, 0, 0)
            startCal.set(Calendar.MILLISECOND, 0)

            endCal.set(year, month, thisBoundary, 0, 0, 0)
            endCal.set(Calendar.MILLISECOND, 0)
        }

        val startYear = startCal.get(Calendar.YEAR)
        val startMonthOneBased = startCal.get(Calendar.MONTH) + 1
        val key = String.format(Locale.US, "%04d-%02d", startYear, startMonthOneBased)
        return BudgetPeriodWindow(
            startMillis = startCal.timeInMillis,
            endMillis = endCal.timeInMillis,
            periodKey = key
        )
    }

    private fun daysInMonth(year: Int, zeroBasedMonth: Int, timeZone: TimeZone): Int {
        val cal = Calendar.getInstance(timeZone, Locale.US).apply {
            clear()
            set(year, zeroBasedMonth, 1)
        }
        return cal.getActualMaximum(Calendar.DAY_OF_MONTH)
    }

    private fun addMonths(year: Int, zeroBasedMonth: Int, delta: Int): Pair<Int, Int> {
        val total = (year * 12) + zeroBasedMonth + delta
        val newYear = Math.floorDiv(total, 12)
        val newMonth = Math.floorMod(total, 12)
        return Pair(newYear, newMonth)
    }

    /**
     * Evaluates period rollover, debit inclusion inside `[periodStart, periodEnd)`,
     * and once-per-period threshold/exceeded notification triggers.
     */
    fun evaluateNativeDebit(
        state: BudgetMirrorState,
        debitAmountPaise: Long,
        txnTimeMillis: Long,
        nowMillis: Long,
        timeZone: TimeZone = TimeZone.getDefault()
    ): BudgetUpdateResult {
        if (state.budgetPaise <= 0L) {
            return BudgetUpdateResult(
                updatedState = state,
                alertToFire = BudgetAlertType.NONE,
                periodRolledOver = false
            )
        }

        var working = state
        var rolledOver = false

        if (working.periodEndMillis > 0L && nowMillis >= working.periodEndMillis) {
            val nextWindow = periodWindowFor(nowMillis, working.monthStartDay, timeZone)
            working = working.copy(
                spentPaise = 0L,
                periodStartMillis = nextWindow.startMillis,
                periodEndMillis = nextWindow.endMillis,
                periodKey = nextWindow.periodKey,
                warnedFired = false,
                exceededFired = false
            )
            rolledOver = true
        }

        val inPeriod = txnTimeMillis >= working.periodStartMillis &&
            (working.periodEndMillis <= 0L || txnTimeMillis < working.periodEndMillis)
        if (!inPeriod || debitAmountPaise <= 0L) {
            return BudgetUpdateResult(
                updatedState = working,
                alertToFire = BudgetAlertType.NONE,
                periodRolledOver = rolledOver
            )
        }

        val newSpent = working.spentPaise + debitAmountPaise
        val alertPct = working.alertPercent.coerceIn(1, 100)
        val exceededNow = newSpent >= working.budgetPaise
        val warnedNow = !exceededNow &&
            BigInteger.valueOf(newSpent).multiply(BigInteger.valueOf(100L)) >=
                BigInteger.valueOf(working.budgetPaise).multiply(BigInteger.valueOf(alertPct.toLong()))

        var alertToFire = BudgetAlertType.NONE
        var nextWarned = working.warnedFired
        var nextExceeded = working.exceededFired

        if (exceededNow) {
            if (!working.exceededFired) {
                alertToFire = BudgetAlertType.EXCEEDED
                nextWarned = true
                nextExceeded = true
            }
        } else if (warnedNow && !working.warnedFired) {
            alertToFire = BudgetAlertType.WARNING
            nextWarned = true
        }

        return BudgetUpdateResult(
            updatedState = working.copy(
                spentPaise = newSpent,
                warnedFired = nextWarned,
                exceededFired = nextExceeded
            ),
            alertToFire = alertToFire,
            periodRolledOver = rolledOver
        )
    }

    /**
     * Best-effort native extractor for allowlisted payment app debit notifications so
     * closed-app budget updates respond immediately before Dart sync reconciles.
     */
    fun extractPaymentAppDebitPaise(
        packageName: String,
        title: String,
        text: String,
        bigText: String
    ): Long? {
        if (packageName.isBlank()) return null
        val combined = listOf(title.trim(), text.trim(), bigText.trim())
            .filter { it.isNotEmpty() }
            .distinct()
            .joinToString("\n")
        if (combined.isBlank()) return null

        val lower = combined.lowercase(Locale.US)
        if (NON_DEBIT_WORDS.any { lower.contains(it) }) {
            return null
        }
        if (DEBIT_ACTION_WORDS.none { lower.contains(it) }) {
            return null
        }

        val match = AMOUNT_REGEX.find(combined) ?: return null
        val rawNum = match.groupValues[1].replace(",", "")
        return try {
            BigDecimal(rawNum)
                .movePointRight(2)
                .setScale(0, RoundingMode.HALF_UP)
                .toLong()
                .takeIf { it > 0L }
        } catch (_: Exception) {
            null
        }
    }
}
