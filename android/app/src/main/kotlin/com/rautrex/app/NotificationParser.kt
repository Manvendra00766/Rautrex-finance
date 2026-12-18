package com.rautrex.app

import java.util.Locale

data class ParsedNotification(
    val amount: Double,
    val direction: String, // "DEBIT" or "CREDIT"
    val merchant: String?,
    val upiRef: String?
)

/**
 * Pure Kotlin parser for notifications from the 5 allowlisted payment apps
 * (GPay, PhonePe, Paytm, super.money, BHIM), matching Dart's `NotificationParser`
 * so native capture queues structured fields before masking notification text.
 */
object NotificationParser {
    val ALLOWED_PACKAGES = setOf(
        "com.google.android.apps.nbu.paisa.user",
        "com.phonepe.app",
        "net.one97.paytm",
        "money.super.payments",
        "in.org.npci.upiapp"
    )

    private val WON_OR_EARNED_REGEX = Regex("""\b(?:won|earned)\s+(?:rs\.?|inr|₹)""")
    private val BONUS_COINS_REGEX = Regex("""\b(?:bonus|supercoins|coins)\b""")
    private val TRAILING_META_REGEX = Regex(
        """(?i)\s+(?:is\s+successful|successful|successfully|via\s+upi|using\s+.*|upi\s*(?:ref|rrn|id).*|ref\s*(?:no)?.*)$"""
    )

    private val GPAY_RECEIVED = Regex(
        """(?i)(?:you\s+)?(?:received|credited)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+from\s+([^\n.,]+))?"""
    )
    private val GPAY_PAID_YOU = Regex(
        """(?i)([^\n]+?)\s+paid\s+you\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)"""
    )
    private val GPAY_SENT_TO = Regex(
        """(?i)(?:you\s+)?(?:paid|sent)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+(?:to|at)\s+([^\n.,]+))?"""
    )
    private val GPAY_PAID_NAME_AMT = Regex(
        """(?i)(?:you\s+)?(?:paid|sent\s+to)\s+([A-Za-z0-9@._&\s-]+?)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)"""
    )

    private val PHONEPE_RECEIVED = Regex(
        """(?i)(?:money\s+)?(?:received|credited)(?:\s+of)?\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+from\s+([^\n.,]+))?"""
    )
    private val PAYMENT_OF_TO = Regex(
        """(?i)(?:payment|transfer)\s+of\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+(?:to|at)\s+([^\n.,]+?)(?:\s+(?:is\s+)?successful|\s+via|\s+UPI|\n|$)"""
    )
    private val PHONEPE_SENT = Regex(
        """(?i)(?:paid|sent)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+(?:to|at)\s+([^\n.,]+))?"""
    )
    private val PHONEPE_MONEY_SENT = Regex(
        """(?i)money\s+sent\s+to\s+([A-Za-z0-9@._&\s-]+?)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)"""
    )

    private val PAYTM_RECEIVED = Regex(
        """(?i)(?:you\s+)?(?:received|credited)(?:\s+of)?\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+from\s+([^\n.,]+))?"""
    )
    private val SUPER_RECEIVED = Regex(
        """(?i)(?:you\s+)?(?:received|credited)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+from\s+([^\n,]+?))?(?:\.\s|\.\s*$|\n|$)"""
    )
    private val SUPER_PAYMENT_OF = Regex(
        """(?i)payment\s+of\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+(?:to|at)\s+([^\n,]+?)(?:\s+(?:is\s+)?successful|\s+via|\s+UPI|\.\s|\.\s*$|\n|$)"""
    )
    private val AMT_PAID_TO = Regex(
        """(?i)(?:^|\s)(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+paid\s+(?:to|at)\s+([^\n,]+?)(?:\.\s|\.\s*$|\n|$)"""
    )
    private val SUPER_PAID_TO = Regex(
        """(?i)(?:you\s+)?(?:paid|sent)\s+(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)(?:\s+(?:to|at)\s+([^\n,]+?))?(?:\.\s|\.\s*$|\n|$)"""
    )
    private val BHIM_AMT_RECEIVED = Regex(
        """(?i)(?:^|\s)(?:Rs\.?|INR|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s+(?:received|credited)(?:\s+from\s+([^\n,]+?))?(?:\.\s|\.\s*$|\n|$)"""
    )

    fun parse(
        packageName: String,
        title: String,
        text: String,
        bigText: String = ""
    ): ParsedNotification? {
        val pkg = packageName.trim()
        if (!ALLOWED_PACKAGES.contains(pkg)) return null

        val cleanTitle = title.trim()
        val cleanText = text.trim()
        val cleanBigText = bigText.trim()
        val parts = ArrayList<String>(3).apply {
            if (cleanTitle.isNotEmpty()) add(cleanTitle)
            if (cleanText.isNotEmpty()) add(cleanText)
            if (cleanBigText.isNotEmpty() && cleanBigText != cleanText) add(cleanBigText)
        }
        if (parts.isEmpty()) return null

        val combined = parts.joinToString("\n")
        val lower = combined.lowercase(Locale.US)
        if (shouldIgnore(lower)) return null

        return when (pkg) {
            "com.google.android.apps.nbu.paisa.user" -> parseGPay(cleanTitle, combined)
            "com.phonepe.app" -> parsePhonePe(cleanTitle, combined)
            "net.one97.paytm" -> parsePaytm(cleanTitle, combined)
            "money.super.payments" -> parseSuperMoney(cleanTitle, combined)
            "in.org.npci.upiapp" -> parseBhim(cleanTitle, combined)
            else -> null
        }
    }

    private fun shouldIgnore(lower: String): Boolean {
        val failedOrPending = listOf(
            "failed", "declined", "unsuccessful", "cancelled", "canceled",
            "pending", "processing", "awaiting", "timed out", "expired"
        )
        if (failedOrPending.any { lower.contains(it) }) return true

        val promo = listOf(
            "cashback", "cash back", "cash-back", "reward", "scratch card",
            "offer", "promo", "voucher", "discount", "refer", "invite",
            "reminder", "due on", "bill due", "autopay", "mandate",
            "requested", "request money", "payment request", "asking for",
            "collect request", "otp", "verification code"
        )
        if (promo.any { lower.contains(it) }) return true
        if (WON_OR_EARNED_REGEX.containsMatchIn(lower)) return true
        if (BONUS_COINS_REGEX.containsMatchIn(lower)) return true
        return false
    }

    private fun parseGPay(title: String, body: String): ParsedNotification? {
        firstMatchPreferringGroup2(GPAY_RECEIVED, body)?.let { m ->
            return build(m.groupValues[1], "CREDIT", m.groupValues.getOrNull(2), body)
        }
        GPAY_PAID_YOU.find(body)?.let { m ->
            return build(m.groupValues[2], "CREDIT", m.groupValues[1], body)
        }
        firstMatchPreferringGroup2(GPAY_SENT_TO, body)?.let { m ->
            val rawPayee = m.groupValues.getOrNull(2)?.takeIf { it.isNotBlank() }
                ?: fallbackPayeeFromTitle(title)
            return build(m.groupValues[1], "DEBIT", rawPayee, body)
        }
        GPAY_PAID_NAME_AMT.find(body)?.let { m ->
            return build(m.groupValues[2], "DEBIT", m.groupValues[1], body)
        }
        return null
    }

    private fun parsePhonePe(title: String, body: String): ParsedNotification? {
        firstMatchPreferringGroup2(PHONEPE_RECEIVED, body)?.let { m ->
            return build(m.groupValues[1], "CREDIT", m.groupValues.getOrNull(2), body)
        }
        PAYMENT_OF_TO.find(body)?.let { m ->
            return build(m.groupValues[1], "DEBIT", m.groupValues[2], body)
        }
        firstMatchPreferringGroup2(PHONEPE_SENT, body)?.let { m ->
            val rawPayee = m.groupValues.getOrNull(2)?.takeIf { it.isNotBlank() }
                ?: fallbackPayeeFromTitle(title)
            return build(m.groupValues[1], "DEBIT", rawPayee, body)
        }
        PHONEPE_MONEY_SENT.find(body)?.let { m ->
            return build(m.groupValues[2], "DEBIT", m.groupValues[1], body)
        }
        return null
    }

    private fun parsePaytm(title: String, body: String): ParsedNotification? {
        firstMatchPreferringGroup2(PAYTM_RECEIVED, body)?.let { m ->
            return build(m.groupValues[1], "CREDIT", m.groupValues.getOrNull(2), body)
        }
        PAYMENT_OF_TO.find(body)?.let { m ->
            return build(m.groupValues[1], "DEBIT", m.groupValues[2], body)
        }
        firstMatchPreferringGroup2(GPAY_SENT_TO, body)?.let { m ->
            val rawPayee = m.groupValues.getOrNull(2)?.takeIf { it.isNotBlank() }
                ?: fallbackPayeeFromTitle(title)
            return build(m.groupValues[1], "DEBIT", rawPayee, body)
        }
        return null
    }

    private fun parseSuperMoney(title: String, body: String): ParsedNotification? {
        firstMatchPreferringGroup2(SUPER_RECEIVED, body)?.let { m ->
            return build(m.groupValues[1], "CREDIT", m.groupValues.getOrNull(2), body)
        }
        SUPER_PAYMENT_OF.find(body)?.let { m ->
            return build(m.groupValues[1], "DEBIT", m.groupValues[2], body)
        }
        AMT_PAID_TO.find(body)?.let { m ->
            return build(m.groupValues[1], "DEBIT", m.groupValues[2], body)
        }
        firstMatchPreferringGroup2(SUPER_PAID_TO, body)?.let { m ->
            val rawPayee = m.groupValues.getOrNull(2)?.takeIf { it.isNotBlank() }
                ?: fallbackPayeeFromTitle(title)
            return build(m.groupValues[1], "DEBIT", rawPayee, body)
        }
        return null
    }

    private fun parseBhim(title: String, body: String): ParsedNotification? {
        firstMatchPreferringGroup2(BHIM_AMT_RECEIVED, body)?.let { m ->
            return build(m.groupValues[1], "CREDIT", m.groupValues.getOrNull(2), body)
        }
        firstMatchPreferringGroup2(SUPER_RECEIVED, body)?.let { m ->
            return build(m.groupValues[1], "CREDIT", m.groupValues.getOrNull(2), body)
        }
        AMT_PAID_TO.find(body)?.let { m ->
            return build(m.groupValues[1], "DEBIT", m.groupValues[2], body)
        }
        firstMatchPreferringGroup2(SUPER_PAID_TO, body)?.let { m ->
            val rawPayee = m.groupValues.getOrNull(2)?.takeIf { it.isNotBlank() }
                ?: fallbackPayeeFromTitle(title)
            return build(m.groupValues[1], "DEBIT", rawPayee, body)
        }
        return null
    }

    private fun firstMatchPreferringGroup2(pattern: Regex, body: String): MatchResult? {
        var fallback: MatchResult? = null
        for (match in pattern.findAll(body)) {
            if (fallback == null) fallback = match
            val payee = match.groupValues.getOrNull(2)?.trim()
            if (!payee.isNullOrEmpty()) return match
        }
        return fallback
    }

    private fun build(
        amountStr: String?,
        direction: String,
        rawPayee: String?,
        rawBody: String
    ): ParsedNotification? {
        val cleanedAmt = amountStr?.replace(",", "")?.trim() ?: return null
        val amount = cleanedAmt.toDoubleOrNull()?.takeIf { it.isFinite() && it > 0.0 } ?: return null
        val cleanedPayee = rawPayee
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?.let { TRAILING_META_REGEX.replace(it, "").trim() }
            ?.takeIf { it.isNotEmpty() }
        val upiRef = SmsParser.extractUpiRefPublic(rawBody)
        return ParsedNotification(
            amount = amount,
            direction = direction,
            merchant = cleanedPayee,
            upiRef = upiRef
        )
    }

    private fun fallbackPayeeFromTitle(title: String): String? {
        val lower = title.lowercase(Locale.US)
        val stopWords = listOf(
            "paid", "sent", "received", "google pay", "gpay",
            "phonepe", "paytm", "super.money", "supermoney", "bhim",
            "payment", "₹", "rs"
        )
        if (lower.isEmpty() || stopWords.any { lower.contains(it) }) return null
        return title.trim().takeIf { it.isNotEmpty() }
    }
}
