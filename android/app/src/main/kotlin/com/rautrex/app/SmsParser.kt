package com.rautrex.app

import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

data class ParsedSms(
    val amount: Double,
    val direction: String, // "DEBIT" or "CREDIT"
    val merchant: String?,
    val upiRef: String?,
    val balance: Double?,
    val txnTimeMillis: Long?,
    val accountSuffix: String? = null,
    val bankLabel: String? = null,
    val availableBalance: Double? = null
)

object SmsSkipReason {
    const val BAD_SENDER = "bad_sender"
    const val REJECTED_KEYWORD = "rejected_keyword"
    const val NO_DIRECTION = "no_direction"
    const val NO_AMOUNT = "no_amount"
}

data class SmsParseResult(
    val parsed: ParsedSms? = null,
    val skipReason: String? = null,
    val bankLabel: String? = null
)

/**
 * Pure Kotlin bank-agnostic parser for Indian bank and UPI SMS alerts.
 * Kept free of Android framework dependencies so it runs directly in fast JVM JUnit tests.
 */
object SmsParser {
    val BANK_LABEL_MAP: Map<String, String> = mapOf(
        "BOIIND" to "Bank of India",
        "BOISMS" to "Bank of India",
        "BOITXN" to "Bank of India",
        "HDFCBK" to "HDFC Bank",
        "HDFC" to "HDFC Bank",
        "PNBSMS" to "PNB",
        "PNB" to "PNB",
        "PUNBNK" to "PNB",
        "SBIINB" to "SBI",
        "SBIPSG" to "SBI",
        "SBIUPI" to "SBI",
        "SBICRD" to "SBI",
        "SBISMS" to "SBI",
        "SBI" to "SBI",
        "ICICIB" to "ICICI",
        "ICICIT" to "ICICI",
        "ICICI" to "ICICI",
        "AXISBK" to "Axis",
        "AXIS" to "Axis",
        "KOTAKB" to "Kotak",
        "KOTAK" to "Kotak",
        "CANBNK" to "Canara",
        "CANARA" to "Canara",
        "UNIONB" to "Union Bank",
        "UNION" to "Union Bank",
        "UBI" to "Union Bank",
        "BOBTXN" to "Bank of Baroda",
        "BOB" to "Bank of Baroda",
        "IDFCFB" to "IDFC First",
        "IDFC" to "IDFC First",
        "YESBNK" to "Yes Bank",
        "YESB" to "Yes Bank",
        "INDBNK" to "Indian Bank",
        "PAYTMB" to "Paytm Payments Bank",
        "PAYTM" to "Paytm Payments Bank",
        "INDUSB" to "IndusInd Bank",
        "FEDBNK" to "Federal Bank",
        "AUBANK" to "AU Small Finance Bank",
        "RBLBNK" to "RBL Bank",
        "SCBL" to "Standard Chartered",
        "SCISMS" to "Standard Chartered",
        "CITIBK" to "Citibank"
    )

    private val TRAI_HEADER_REGEX = Regex(
        """^[A-Z]{2}-([A-Z0-9]{3,10})(?:-[A-Z])?$""",
        RegexOption.IGNORE_CASE
    )
    private val BARE_SHORTCODE_REGEX = Regex("""^[A-Z0-9]{3,10}$""")
    private val NON_BANK_SENDER_REGEX = Regex(
        """(?i)(?:SWIGGY|ZOMATO|AMAZON|FLPKRT|FLIPKART|DOMINOS?|AIRTEL|VI-CARE|MYNTRA)"""
    )
    private val PURE_PHONE_REGEX = Regex("""^[+]?\d{6,15}$""")

    private val OTP_REGEX = Regex(
        """(?i)(?:\botp\b|one[\s-]+time\s+password|verification\s+code|security\s+code|do\s+not\s+share)"""
    )

    private val FAILED_REGEX = Regex(
        """(?i)\b(?:failed|declined|unsuccessful|reversed|rejected|bounced|cancelled)\b|reversal\s+pending|could\s+not\s+be\s+(?:completed|processed)|timed\s+out|insufficient\s+funds|transaction\s+limit\s+exceeded"""
    )

    private val PROMO_OR_LOAN_REGEX = Regex(
        """(?i)(?:pre[\s-]?approved|\bloan\b|apply\s+now|apply\s+for\s+loan|win\s+up\s+to|scratch\s+card|credit\s+limit|""" +
            """emi\s+(?:available|offer)|congratulations|\bcongrats\b|statement\s+is\s+ready|\bdue\s+date\b|""" +
            """payment\s+due|\boverdue\b|will\s+be\s+debited|scheduled\s+to\s+be|collect\s+request|""" +
            """\brequested\b|approve\s+this|bit\.ly|http|\bclick\b|""" +
            """\boffers?\b|e-?mandate|auto[\s-]?pay)"""
    )

    private val DEBIT_DIRECTION_REGEX = Regex(
        """(?i)\b(?:debited|spent|withdrawn|sent|paid|trf\s+to|transfer\s+to|dr)\b"""
    )
    private val CREDIT_DIRECTION_REGEX = Regex(
        """(?i)\b(?:credited|received|deposited|refunded|cr)\b"""
    )

    private val ACTION_THEN_AMOUNT_REGEX = Regex(
        """(?i)\b(?:debited|credited|paid|sent|received|spent|withdrawn|deposited|refunded)\s+""" +
            """(?:with\s+|by\s+|for\s+|of\s+|amt\.?\s+)?(?:INR|Rs\.?|₹)\s*([\d,]+(?:\.\d{1,2})?)"""
    )
    private val AMOUNT_THEN_ACTION_REGEX = Regex(
        """(?i)(?:INR|Rs\.?|₹)\s*([\d,]+(?:\.\d{1,2})?)\s+""" +
            """(?:has\s+been\s+|is\s+|was\s+)?(?:debited|credited|paid|sent|received|withdrawn|spent|deposited|refunded)\b"""
    )
    private val DEBIT_BARE_AMOUNT_REGEX = Regex(
        """(?i)\b(?:debited|credited|paid|sent|received|spent|withdrawn|deposited)\s+(?:by|for|with|of)\s+(\d[\d,]*(?:\.\d{1,2})?)"""
    )

    private val GENERIC_CURRENCY_REGEX = Regex(
        """(?i)(?:Rs\.?|INR|₹)\s*([\d,]+(?:\.\d{1,2})?)"""
    )

    private val AVAILABLE_BALANCE_REGEX = Regex(
        """(?i)(?:Avl\.?\s*Bal(?:ance)?|Available\s+Bal(?:ance)?)\s*(?:is|:|-)?\s*(?:(?:INR|Rs\.?|₹)\s*)?([\d,]+(?:\.\d{1,2})?)"""
    )

    private val BANK_BAL_WITH_CURRENCY_REGEX = Regex(
        """(?i)(?:^|[.\s])Bal\s+(?:INR|Rs\.?|₹)\s*([\d,]+(?:\.\d{1,2})?)"""
    )

    private val ACCOUNT_SUFFIX_REGEX = Regex(
        """(?i)(?:A/c|Ac|Account|Acct|Bank)\s*(?:no\.?|is)?\s*(?:ending(?:\s+with)?\s*)?(?:X+|\*+|•+)?(\d{3,18})\b"""
    )
    private val CARD_SUFFIX_REGEX = Regex(
        """(?i)Card\s+(?:ending(?:\s+with)?\s*)?(?:x|X|\*|•)?(\d{3,18})\b"""
    )

    private val UPI_REF_PATTERNS = listOf(
        Regex("""(?i)UPI:(?<!\d)(\d{9,14})(?!\d)"""),
        Regex("""(?i)(?:UPI\s*Ref\s*No\.?|UPI\s*Ref)\s*[:\-]?\s*(?<!\d)(\d{9,14})(?!\d)"""),
        Regex("""(?i)\bRef\s*No\.?\s*[:\-]?\s*(?<!\d)(\d{9,14})(?!\d)"""),
        Regex("""(?i)\bRef\s*[:\-]?\s*(?<!\d)(\d{9,14})(?!\d)"""),
        Regex("""(?i)\bUPI-(\d{9,14})\b"""),
        Regex("""(?i)Application\s+No\.?\s*(\d{9,14})\b"""),
        Regex("""(?i)\b(?:RRN|UTR|Refno)\s*[:\-/]?\s*(?<!\d)(\d{9,14})(?!\d)""")
    )

    private val DATE_TIME_YY_REGEX = Regex("""(\d{2}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2})""")
    private val DATE_TIME_YYYY_REGEX = Regex("""(\d{2}-\d{2}-\d{4})\s+(\d{2}:\d{2}:\d{2})""")
    private val DATE_MMM_YY_REGEX = Regex("""\b(\d{2})[-\s]?([A-Za-z]{3})[-\s]?(\d{2,4})\b""")
    private val DATE_NUM_REGEX = Regex("""\b(\d{2})[-/](\d{2})[-/](\d{2,4})\b""")

    private val MONTH_MAP = mapOf(
        "jan" to Calendar.JANUARY,
        "feb" to Calendar.FEBRUARY,
        "mar" to Calendar.MARCH,
        "apr" to Calendar.APRIL,
        "may" to Calendar.MAY,
        "jun" to Calendar.JUNE,
        "jul" to Calendar.JULY,
        "aug" to Calendar.AUGUST,
        "sep" to Calendar.SEPTEMBER,
        "oct" to Calendar.OCTOBER,
        "nov" to Calendar.NOVEMBER,
        "dec" to Calendar.DECEMBER
    )

    private val MERCHANT_CREDITED_TO_REGEX = Regex(
        """(?i)credited\s+to\s+(.+?)\s+(?:via|on)\b"""
    )
    private val MERCHANT_TOWARDS_ON_REGEX = Regex(
        """(?i)\btowards\s+([A-Za-z0-9@._\s&-]+?)\s+on\b"""
    )
    private val MERCHANT_TO_THRU_UPI_REGEX = Regex(
        """(?i)\bto\s+(.+?)\s+thru\s+UPI\b"""
    )
    private val MERCHANT_FROM_THRU_UPI_REGEX = Regex(
        """(?i)\bfrom\s+(.+?)\s+(?:thru|via)\s+UPI\b"""
    )
    private val MERCHANT_TO_LINE_REGEX = Regex(
        """(?im)^\s*To\s+([^\r\n]+)"""
    )
    private val MERCHANT_FROM_LINE_REGEX = Regex(
        """(?im)^\s*From\s+([^\r\n]+)"""
    )
    private val MERCHANT_VPA_REGEX = Regex(
        """(?i)(?:by\s+VPA|to\s+VPA|VPA)\s+([A-Za-z0-9@._-]+)"""
    )
    private val MERCHANT_GENERIC_REGEX = Regex(
        """(?i)\b(?:to|at|from)\s+([A-Za-z0-9@ &._'/-]{2,60}?)(?=\s+(?:to\b|at\b|on\s+\d|UPI\b|Ref\b|Refno\b|via\b|Avl\b|Bal\b)|\.(?:\s|$)|[,;\r\n]|$)"""
    )
    private val BY_UPI_CREDIT_REGEX = Regex("""(?i)\bby\s+UPI\b""")
    private val ACCOUNT_MASK_REGEX = Regex("""(?i)(?:^|\s)(?:XX+|\*+)\d{3,6}\b""")

    private val IGNORED_MERCHANT_REGEX = Regex(
        """(?i)^(?:your\s+a/?c|a/?c|account|upi|vpa|transfer|neft|imps|rtgs|bank|bal|inr)$"""
    )

    private val IST_TIMEZONE: TimeZone = TimeZone.getTimeZone("Asia/Kolkata")

    fun extractSenderToken(sender: String): String? {
        val upper = sender.trim().uppercase(Locale.US)
        if (upper.isEmpty()) return null
        TRAI_HEADER_REGEX.matchEntire(upper)?.let {
            return it.groupValues[1].uppercase(Locale.US)
        }
        if (BARE_SHORTCODE_REGEX.matches(upper)) {
            return upper
        }
        return null
    }

    fun extractBankLabel(sender: String): String? {
        val token = extractSenderToken(sender) ?: return null
        return BANK_LABEL_MAP[token] ?: token
    }

    /**
     * Bank-agnostic TRAI DLT header gate (`^[A-Z]{2}-[A-Z0-9]{3,10}(-[A-Z])?$`,
     * case-insensitive), rejecting `-P` (promo), `-G` (govt), personal phone numbers,
     * and non-financial consumer brands. Also accepts legacy bare bank shortcodes in
     * [BANK_LABEL_MAP] (e.g. `HDFCBK`, `PNBSMS`).
     */
    fun isBankSender(sender: String): Boolean {
        val trimmed = sender.trim()
        if (trimmed.isEmpty()) return false

        val compact = trimmed.replace(Regex("""[\s-]"""), "")
        if (PURE_PHONE_REGEX.matches(compact)) return false

        val upper = trimmed.uppercase(Locale.US)
        if (upper.endsWith("-P") || upper.endsWith("-G")) return false
        if (NON_BANK_SENDER_REGEX.containsMatchIn(upper)) return false

        if (TRAI_HEADER_REGEX.matches(upper)) return true
        return BANK_LABEL_MAP.containsKey(upper)
    }

    /**
     * Parses any transactional SMS into [ParsedSms], returning either the result or
     * a structured [SmsSkipReason].
     */
    fun parseDetailed(
        body: String,
        sender: String,
        receivedAtMillis: Long = System.currentTimeMillis()
    ): SmsParseResult {
        if (!isBankSender(sender)) {
            return SmsParseResult(skipReason = SmsSkipReason.BAD_SENDER)
        }

        val cleanBody = body.trim()
        if (cleanBody.isEmpty()) {
            return SmsParseResult(skipReason = SmsSkipReason.NO_DIRECTION)
        }

        if (OTP_REGEX.containsMatchIn(cleanBody) ||
            FAILED_REGEX.containsMatchIn(cleanBody) ||
            PROMO_OR_LOAN_REGEX.containsMatchIn(cleanBody)
        ) {
            return SmsParseResult(skipReason = SmsSkipReason.REJECTED_KEYWORD)
        }

        val direction = extractDirection(cleanBody)
            ?: return SmsParseResult(skipReason = SmsSkipReason.NO_DIRECTION)

        val amount = extractTransactionAmount(cleanBody)
        if (amount == null || amount <= 0.0) {
            return SmsParseResult(skipReason = SmsSkipReason.NO_AMOUNT)
        }

        val upiRef = extractUpiRef(cleanBody)
        val balance = extractBalance(cleanBody)
        val availableBalance = extractAvailableBalance(cleanBody)
        val accountSuffix = extractAccountSuffix(cleanBody)
        val bankLabel = extractBankLabel(sender)
        val txnTimeMillis = extractTimestampMillis(cleanBody) ?: receivedAtMillis
        val merchant = extractMerchant(cleanBody, direction)

        return SmsParseResult(
            parsed = ParsedSms(
                amount = amount,
                direction = direction,
                merchant = merchant,
                upiRef = upiRef,
                balance = balance,
                txnTimeMillis = txnTimeMillis,
                accountSuffix = accountSuffix,
                bankLabel = bankLabel,
                availableBalance = availableBalance
            ),
            bankLabel = bankLabel
        )
    }

    fun parse(
        body: String,
        sender: String,
        receivedAtMillis: Long = System.currentTimeMillis()
    ): ParsedSms? {
        return parseDetailed(body, sender, receivedAtMillis).parsed
    }

    fun isLikelyOtp(body: String): Boolean = OTP_REGEX.containsMatchIn(body)

    /**
     * Masks digit runs of 6+ digits keeping only the last 4 digits visible
     * for privacy-safe diagnostic logging.
     */
    fun maskForLog(body: String): String {
        if (body.isEmpty()) return ""
        return Regex("""\d{6,}""").replace(body) { match ->
            val raw = match.value
            val prefixLen = raw.length - 4
            "X".repeat(prefixLen) + raw.substring(prefixLen)
        }
    }

    fun extractAccountSuffix(body: String): String? {
        ACCOUNT_SUFFIX_REGEX.find(body)?.let { match ->
            val digits = match.groupValues[1]
            return if (digits.length > 6) digits.substring(digits.length - 4) else digits
        }
        CARD_SUFFIX_REGEX.find(body)?.let { match ->
            val digits = match.groupValues[1]
            return if (digits.length > 6) digits.substring(digits.length - 4) else digits
        }
        return null
    }

    fun extractInTextDateMillis(body: String): Long? {
        DATE_MMM_YY_REGEX.find(body)?.let { match ->
            val day = match.groupValues[1].toIntOrNull()
            val month = MONTH_MAP[match.groupValues[2].lowercase(Locale.US)]
            val rawYear = match.groupValues[3].toIntOrNull()
            if (day != null && month != null && rawYear != null && day in 1..31) {
                val year = if (rawYear < 100) 2000 + rawYear else rawYear
                return Calendar.getInstance(IST_TIMEZONE, Locale.US).apply {
                    clear()
                    set(year, month, day, 0, 0, 0)
                    set(Calendar.MILLISECOND, 0)
                }.timeInMillis
            }
        }
        DATE_NUM_REGEX.find(body)?.let { match ->
            val day = match.groupValues[1].toIntOrNull()
            val monthOneBased = match.groupValues[2].toIntOrNull()
            val rawYear = match.groupValues[3].toIntOrNull()
            if (day != null && monthOneBased != null && rawYear != null &&
                monthOneBased in 1..12 && day in 1..31
            ) {
                val year = if (rawYear < 100) 2000 + rawYear else rawYear
                return Calendar.getInstance(IST_TIMEZONE, Locale.US).apply {
                    clear()
                    set(year, monthOneBased - 1, day, 0, 0, 0)
                    set(Calendar.MILLISECOND, 0)
                }.timeInMillis
            }
        }
        return null
    }

    private fun extractDirection(body: String): String? {
        val debitMatch = DEBIT_DIRECTION_REGEX.find(body)
        val creditMatch = CREDIT_DIRECTION_REGEX.find(body)
        return when {
            debitMatch != null && creditMatch == null -> "DEBIT"
            creditMatch != null && debitMatch == null -> "CREDIT"
            debitMatch != null && creditMatch != null -> {
                if (debitMatch.range.first <= creditMatch.range.first) "DEBIT" else "CREDIT"
            }
            else -> null
        }
    }

    private fun extractTransactionAmount(body: String): Double? {
        ACTION_THEN_AMOUNT_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
            parseNumber(raw)?.let { return it }
        }
        AMOUNT_THEN_ACTION_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
            parseNumber(raw)?.let { return it }
        }
        DEBIT_BARE_AMOUNT_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
            parseNumber(raw)?.let { return it }
        }

        for (match in GENERIC_CURRENCY_REGEX.findAll(body)) {
            val startIndex = match.range.first
            val prefixStart = (startIndex - 25).coerceAtLeast(0)
            val preceding = body.substring(prefixStart, startIndex).lowercase(Locale.US)
            if (preceding.contains("bal") ||
                preceding.contains("balance") ||
                preceding.contains("lmt") ||
                preceding.contains("limit")
            ) {
                continue
            }
            parseNumber(match.groupValues[1])?.let { return it }
        }
        return null
    }

    fun extractUpiRefPublic(body: String): String? = extractUpiRef(body)

    private fun extractUpiRef(body: String): String? {
        for (pattern in UPI_REF_PATTERNS) {
            val match = pattern.find(body) ?: continue
            val value = match.groupValues.getOrNull(1)
            if (!value.isNullOrEmpty()) return value
        }
        return null
    }

    fun extractAvailableBalance(body: String): Double? {
        val raw = AVAILABLE_BALANCE_REGEX.find(body)?.groupValues?.getOrNull(1) ?: return null
        return parseNumber(raw)
    }

    private fun extractBalance(body: String): Double? {
        extractAvailableBalance(body)?.let { return it }
        val raw = BANK_BAL_WITH_CURRENCY_REGEX.find(body)?.groupValues?.getOrNull(1) ?: return null
        return parseNumber(raw)
    }

    private fun parseNumber(raw: String): Double? {
        val cleaned = raw.replace(",", "").trim()
        return cleaned.toDoubleOrNull()?.takeIf { it.isFinite() }
    }

    private fun extractTimestampMillis(body: String): Long? {
        DATE_TIME_YYYY_REGEX.find(body)?.let { match ->
            val candidate = "${match.groupValues[1]} ${match.groupValues[2]}"
            parseWithPattern(candidate, "dd-MM-yyyy HH:mm:ss")?.let { return it }
        }
        DATE_TIME_YY_REGEX.find(body)?.let { match ->
            val candidate = "${match.groupValues[1]} ${match.groupValues[2]}"
            parseWithPattern(candidate, "dd-MM-yy HH:mm:ss")?.let { return it }
        }
        return null
    }

    private fun parseWithPattern(text: String, pattern: String): Long? {
        return try {
            val sdf = SimpleDateFormat(pattern, Locale.US).apply {
                timeZone = IST_TIMEZONE
                isLenient = false
            }
            sdf.parse(text)?.time
        } catch (_: Exception) {
            null
        }
    }

    private fun extractMerchant(body: String, direction: String): String? {
        if (direction == "DEBIT") {
            MERCHANT_CREDITED_TO_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
                cleanMerchant(raw)?.let { return it }
            }
        }
        MERCHANT_TOWARDS_ON_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
            cleanMerchant(raw)?.let { return it }
        }
        MERCHANT_TO_THRU_UPI_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
            cleanMerchant(raw)?.let { return it }
        }
        if (direction == "CREDIT") {
            MERCHANT_FROM_THRU_UPI_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
                cleanMerchant(raw)?.let { return it }
            }
        }
        if (direction == "DEBIT") {
            MERCHANT_TO_LINE_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
                val candidate = cleanMerchant(raw)
                if (candidate != null && !candidate.startsWith("vpa", ignoreCase = true)) {
                    return candidate
                }
            }
        }
        if (direction == "CREDIT") {
            MERCHANT_FROM_LINE_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
                val candidate = cleanMerchant(raw)
                if (candidate != null &&
                    !candidate.contains("bank", ignoreCase = true) &&
                    !candidate.startsWith("a/c", ignoreCase = true)
                ) {
                    return candidate
                }
            }
        }
        MERCHANT_VPA_REGEX.find(body)?.groupValues?.getOrNull(1)?.let { raw ->
            cleanMerchant(raw)?.let { return it }
        }

        for (match in MERCHANT_GENERIC_REGEX.findAll(body)) {
            val candidate = cleanMerchant(match.groupValues[1]) ?: continue
            if (candidate.contains("A/c", ignoreCase = true) ||
                candidate.contains("Ac ", ignoreCase = true) ||
                candidate.contains("Account", ignoreCase = true) ||
                candidate.startsWith("XX", ignoreCase = true) ||
                ACCOUNT_MASK_REGEX.containsMatchIn(candidate) ||
                candidate.all { it.isDigit() }
            ) {
                continue
            }
            return candidate
        }

        if (direction == "CREDIT" && BY_UPI_CREDIT_REGEX.containsMatchIn(body)) {
            return "UPI credit"
        }

        return null
    }

    private fun cleanMerchant(raw: String): String? {
        val cleaned = raw
            .replace(Regex("""\s+"""), " ")
            .trim()
            .trimEnd('.', ',', ';', ':')
            .trim()
        if (cleaned.length < 2) return null
        if (IGNORED_MERCHANT_REGEX.matches(cleaned)) return null
        return cleaned
    }
}
