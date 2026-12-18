package com.rautrex.app

/**
 * Privacy scrubber matching Dart's `PrivacyMasker.maskRawText`.
 * Keeps sender/bank/transaction keywords and the last 4 digits of account/card
 * numbers, masks VPA local parts as `•••@handle`, drops phone numbers, and
 * replaces all other digit runs of 6 or more digits with `•`.
 */
object PrivacyMasker {
    private val ACCOUNT_LONG_DIGITS_REGEX = Regex(
        """(?i)\b(A/?c(?:\s*No\.?)?|Ac(?:\s*No\.?)?|Account(?:\s*(?:No\.?|ending(?:\s+with)?))?|Acct(?:\s*No\.?)?|Card(?:\s*ending(?:\s+with)?)?)(\s*[:\-]?\s*)([X*•]*)(\d{6,})\b"""
    )
    private val VPA_REGEX = Regex("""\b[A-Za-z0-9._-]+@([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*)\b""")
    private val INTL_PHONE_REGEX = Regex(
        """(?:\+91[\s-]?\d{5}[\s-]?\d{5}|\+91[\s-]?\d{10}|\+\d{1,3}[\s-]?\d{6,12})\b"""
    )
    private val CONTEXT_PHONE_REGEX = Regex(
        """(?i)(\b(?:call|helpline|contact|phone|mob(?:ile)?|dial|sms(?:\s+[A-Za-z]+){0,3}\s+to)\s+(?:(?:us|at|on)\s+)*)(\+?91[\s-]?)?(?:\d{3,5}[\s-]?\d{3,5}(?:[\s-]?\d{3,5})?|\d{8,12})\b"""
    )
    private val TOLL_FREE_REGEX = Regex("""\b(?:1800|1860)(?:[\s-]?\d{2,5}){1,3}\b""")
    private val SPACED_MOBILE_REGEX = Regex("""\b[6-9]\d{4}[\s-]\d{5}\b""")
    private val REF_PREFIX_10_DIGITS_REGEX = Regex(
        """(?i)\b(?:UPI|Ref|RRN|UTR|Txn|IMPS|NEFT)(?:\s*No\.?)?\s*[:\-]?\s*([6-9]\d{9})\b"""
    )
    private val BARE_MOBILE_REGEX = Regex("""\b[6-9]\d{9}\b""")
    private val LONG_DIGIT_RUN_REGEX = Regex("""\d{6,}""")
    private val MULTI_SPACE_REGEX = Regex("""[ \t]{2,}""")

    fun maskRawText(input: String?): String {
        if (input.isNullOrEmpty()) return ""

        var result = ACCOUNT_LONG_DIGITS_REGEX.replace(input) { m ->
            val label = m.groupValues[1]
            val sep = m.groupValues[2]
            val digits = m.groupValues[4]
            val last4 = digits.substring(digits.length - 4)
            "$label$sep•$last4"
        }

        result = VPA_REGEX.replace(result) { m ->
            "•••@${m.groupValues[1]}"
        }

        val protectedRefs = ArrayList<String>()
        result = REF_PREFIX_10_DIGITS_REGEX.replace(result) { m ->
            val token = "__RAUTREX_REF_${protectedRefs.size}__"
            protectedRefs.add(m.value)
            token
        }

        result = INTL_PHONE_REGEX.replace(result, "")
        result = CONTEXT_PHONE_REGEX.replace(result) { m ->
            m.groupValues[1].trimEnd()
        }
        result = TOLL_FREE_REGEX.replace(result, "")
        result = SPACED_MOBILE_REGEX.replace(result, "")
        result = BARE_MOBILE_REGEX.replace(result, "")

        for (i in protectedRefs.indices) {
            result = result.replace("__RAUTREX_REF_${i}__", protectedRefs[i])
        }

        result = LONG_DIGIT_RUN_REGEX.replace(result, "•")

        return result
            .split('\n')
            .map { line ->
                var cleaned = MULTI_SPACE_REGEX.replace(line, " ")
                cleaned = Regex("""\s+([,;:.!?])""").replace(cleaned, "$1")
                cleaned = Regex("""/\s+""").replace(cleaned, "/")
                cleaned = Regex("""\s+/""").replace(cleaned, "/")
                cleaned.trim()
            }
            .filter { it.isNotEmpty() }
            .joinToString("\n")
            .trim()
    }
}
