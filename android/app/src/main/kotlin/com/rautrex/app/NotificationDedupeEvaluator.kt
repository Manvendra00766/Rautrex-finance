package com.rautrex.app

import kotlin.math.abs

/**
 * Pure Kotlin mirror of Dart's `DuplicateMergeRule` for notification-only rows,
 * repeated small payments, and 120-second SMS <-> notification cross-source merging.
 * Kept Android-free for JVM JUnit tests.
 */
object NotificationDedupeEvaluator {
    const val SAME_APP_NOTIFICATION_WINDOW_MS = 30_000L
    const val SAME_SOURCE_SMS_WINDOW_MS = 60_000L
    const val CROSS_SOURCE_WINDOW_MS = 120_000L

    enum class SourceType {
        SMS,
        NOTIFICATION
    }

    data class TxRecord(
        val id: Long = 0L,
        val amountPaise: Long,
        val direction: String,
        val merchant: String,
        val timestampMillis: Long,
        val sourceType: SourceType,
        val upiRef: String? = null,
        val accountSuffix: String? = null,
        val sourceApp: String? = null,
        val notificationKey: String? = null,
        val hasMergedCrossSource: Boolean = false
    )

    fun isDuplicatePair(a: TxRecord, b: TxRecord): Boolean {
        if (a.amountPaise != b.amountPaise) return false
        if (!a.direction.equals(b.direction, ignoreCase = true)) return false

        val refA = a.upiRef?.trim()?.uppercase()
        val refB = b.upiRef?.trim()?.uppercase()
        if (!refA.isNullOrEmpty() && !refB.isNullOrEmpty() && refA != refB) {
            return false
        }

        if (!a.accountSuffix.isNullOrEmpty() &&
            !b.accountSuffix.isNullOrEmpty() &&
            a.accountSuffix != b.accountSuffix
        ) {
            return false
        }

        val diffMs = abs(a.timestampMillis - b.timestampMillis)

        // Cross-source (SMS <-> notification): 120s window, only if SMS not already matched.
        if (a.sourceType != b.sourceType) {
            if (a.hasMergedCrossSource || b.hasMergedCrossSource) {
                return false
            }
            return diffMs <= CROSS_SOURCE_WINDOW_MS
        }

        // Two notification rows:
        // - Never merge across different payment apps.
        // - Never merge if > 30s apart.
        // - Separate notification events (distinct notificationKey or timestamp) stay separate rows.
        if (a.sourceType == SourceType.NOTIFICATION) {
            if (!a.sourceApp.isNullOrEmpty() &&
                !b.sourceApp.isNullOrEmpty() &&
                a.sourceApp != b.sourceApp
            ) {
                return false
            }
            if (diffMs > SAME_APP_NOTIFICATION_WINDOW_MS) {
                return false
            }
            val keyA = a.notificationKey ?: "${a.sourceApp ?: ""}|${a.timestampMillis}"
            val keyB = b.notificationKey ?: "${b.sourceApp ?: ""}|${b.timestampMillis}"
            return keyA == keyB
        }

        return diffMs <= SAME_SOURCE_SMS_WINDOW_MS
    }

    fun mergeDuplicates(rows: List<TxRecord>): List<TxRecord> {
        if (rows.size < 2) return rows
        val sorted = rows.sortedBy { it.timestampMillis }
        val consumed = HashSet<Int>()
        val result = ArrayList<TxRecord>()

        for (i in sorted.indices) {
            if (consumed.contains(i)) continue
            var current = sorted[i]
            for (j in i + 1 until sorted.size) {
                if (consumed.contains(j)) continue
                val candidate = sorted[j]
                if (abs(candidate.timestampMillis - current.timestampMillis) > CROSS_SOURCE_WINDOW_MS) {
                    break
                }
                if (isDuplicatePair(current, candidate)) {
                    current = mergePair(current, candidate)
                    consumed.add(j)
                }
            }
            result.add(current)
        }
        return result
    }

    fun mergePair(primary: TxRecord, secondary: TxRecord): TxRecord {
        val isCrossSource = primary.sourceType != secondary.sourceType
        val smsRow = if (isCrossSource) {
            if (primary.sourceType == SourceType.SMS) primary else secondary
        } else null
        val notifRow = if (isCrossSource) {
            if (primary.sourceType == SourceType.NOTIFICATION) primary else secondary
        } else null

        val chosenPayee = when {
            smsRow != null && notifRow != null &&
                _isGeneric(smsRow.merchant) &&
                !_isGeneric(notifRow.merchant) -> notifRow.merchant
            _isGeneric(primary.merchant) && !_isGeneric(secondary.merchant) ->
                secondary.merchant
            else -> primary.merchant
        }

        val chosenRef = smsRow?.upiRef?.takeIf { it.isNotBlank() }
            ?: primary.upiRef?.takeIf { it.isNotBlank() }
            ?: secondary.upiRef

        val chosenSuffix = smsRow?.accountSuffix?.takeIf { it.isNotBlank() }
            ?: primary.accountSuffix?.takeIf { it.isNotBlank() }
            ?: secondary.accountSuffix

        return TxRecord(
            id = if (primary.id != 0L) primary.id else secondary.id,
            amountPaise = primary.amountPaise,
            direction = primary.direction,
            merchant = chosenPayee,
            timestampMillis = smsRow?.timestampMillis ?: primary.timestampMillis,
            sourceType = smsRow?.sourceType ?: primary.sourceType,
            upiRef = chosenRef,
            accountSuffix = chosenSuffix,
            sourceApp = notifRow?.sourceApp ?: primary.sourceApp ?: secondary.sourceApp,
            notificationKey = notifRow?.notificationKey ?: primary.notificationKey ?: secondary.notificationKey,
            hasMergedCrossSource = isCrossSource || primary.hasMergedCrossSource || secondary.hasMergedCrossSource
        )
    }

    private val VPA_REGEX = Regex("""^[\w.\-]+@\w+$""")

    private fun _isGeneric(name: String): Boolean {
        val trimmed = name.trim()
        val lower = trimmed.lowercase()
        return lower.isEmpty() ||
            VPA_REGEX.matches(trimmed) ||
            lower == "unknown payee" ||
            lower == "unknown" ||
            lower == "upi payment" ||
            lower == "upi credit" ||
            lower == "bank credit" ||
            lower.startsWith("upi ·") ||
            lower.startsWith("upi-")
    }
}
