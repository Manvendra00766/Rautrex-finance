package com.rautrex.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone

class SmsParserTest {

    private fun istMillis(dateTime: String): Long {
        val sdf = SimpleDateFormat("dd-MM-yy HH:mm:ss", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("Asia/Kolkata")
            isLenient = false
        }
        return sdf.parse(dateTime)!!.time
    }

    @Test
    fun `parses PNB debit SMS with merchant and thru UPI`() {
        val body =
            "A/c XXXXX4222 debited with INR 89.00, 06-12-26 11:32:54 thru UPI:634023586564 to Anamika general thru UPI. Bal INR 13423.50"

        val parsed = SmsParser.parse(body = body, sender = "VM-PNBSMS")

        assertNotNull(parsed)
        parsed!!
        assertEquals("DEBIT", parsed.direction)
        assertEquals(89.00, parsed.amount, 0.001)
        assertEquals("634023586564", parsed.upiRef)
        assertEquals("Anamika general", parsed.merchant)
        assertEquals(13423.50, parsed.balance!!, 0.001)
        assertEquals(istMillis("06-12-26 11:32:54"), parsed.txnTimeMillis)
    }

    @Test
    fun `parses PNB debit SMS without merchant and preserves real txn amount not balance`() {
        val body =
            "A/c XXXXX4222 debited with INR 50.00, 06-12-26 14:21:44 thru UPI:634026247104. Bal INR 13373.50"

        val parsed = SmsParser.parse(body = body, sender = "PNBSMS")

        assertNotNull(parsed)
        parsed!!
        assertEquals("DEBIT", parsed.direction)
        assertEquals(50.00, parsed.amount, 0.001)
        assertEquals("634026247104", parsed.upiRef)
        assertEquals(13373.50, parsed.balance!!, 0.001)
        assertEquals(istMillis("06-12-26 14:21:44"), parsed.txnTimeMillis)
        assertNull(parsed.merchant)
    }

    @Test
    fun `parses credit SMS accurately`() {
        val body =
            "A/c XXXXX4222 credited with INR 2,500.00, 06-12-26 18:05:10 thru UPI:634099887766 from Rahul Sharma thru UPI. Bal INR 15,873.50"

        val parsed = SmsParser.parse(body = body, sender = "AD-PNBSMS-S")

        assertNotNull(parsed)
        parsed!!
        assertEquals("CREDIT", parsed.direction)
        assertEquals(2500.00, parsed.amount, 0.001)
        assertEquals("634099887766", parsed.upiRef)
        assertEquals("Rahul Sharma", parsed.merchant)
        assertEquals(15873.50, parsed.balance!!, 0.001)
        assertEquals(istMillis("06-12-26 18:05:10"), parsed.txnTimeMillis)
    }

    @Test
    fun `parses HDFC style debit SMS with Ref and VPA or payee name`() {
        val bodyWithVpa =
            "Sent Rs.1.00 From HDFC Bank A/c *1234 To anamika.store@okicici On 06/12/26 Ref 634011223344"

        val parsedVpa = SmsParser.parse(body = bodyWithVpa, sender = "HDFCBK")
        assertNotNull(parsedVpa)
        parsedVpa!!
        assertEquals("DEBIT", parsedVpa.direction)
        assertEquals(1.00, parsedVpa.amount, 0.001)
        assertEquals("634011223344", parsedVpa.upiRef)
        assertEquals("anamika.store@okicici", parsedVpa.merchant)

        val bodyWithName =
            "Sent Rs.1.00\nFrom HDFC Bank A/c *1234\nTo Anamika General\nOn 06/12/26\nRef 634011223345"
        val parsedName = SmsParser.parse(body = bodyWithName, sender = "VM-HDFCBK")
        assertNotNull(parsedName)
        parsedName!!
        assertEquals("DEBIT", parsedName.direction)
        assertEquals(1.00, parsedName.amount, 0.001)
        assertEquals("634011223345", parsedName.upiRef)
        assertEquals("Anamika General", parsedName.merchant)
    }

    @Test
    fun `parses UPI Ref No variants in priority order`() {
        val upiRefNoBody =
            "HDFC Bank: Rs 250.00 debited from A/c XX4589 to Swiggy UPI Ref No 634055667788 on 06-12-26."
        val parsedNo = SmsParser.parse(body = upiRefNoBody, sender = "AD-HDFCBK")
        assertNotNull(parsedNo)
        assertEquals("634055667788", parsedNo!!.upiRef)

        val upiRefColonBody =
            "HDFC Bank: Rs 300.00 debited from A/c XX4589 to Zomato UPI Ref No: 634055667799."
        val parsedColon = SmsParser.parse(body = upiRefColonBody, sender = "HDFCBK")
        assertNotNull(parsedColon)
        assertEquals("634055667799", parsedColon!!.upiRef)

        // Priority order: UPI:<12> wins over UPI Ref and Ref
        val multiBody =
            "A/c XX4222 debited with INR 10.00 Ref 111111111111 UPI Ref No 222222222222 UPI:333333333333"
        val parsedMulti = SmsParser.parse(body = multiBody, sender = "PNBSMS")
        assertNotNull(parsedMulti)
        assertEquals("333333333333", parsedMulti!!.upiRef)
    }

    @Test
    fun `returns null for promo loan OTP failed and personal sender SMS`() {
        val otpSms =
            "482910 is your OTP for UPI transaction of INR 500.00 on A/c XX4222. Do not share."
        val loanSms =
            "Congrats! Pre-approved Personal Loan of INR 5,00,000 available on your PNB A/c. Apply now!"
        val failedSms =
            "Your txn of INR 89.00 on A/c XX4222 debited thru UPI failed due to technical error."
        val personalSms =
            "A/c XXXXX4222 debited with INR 89.00, 06-12-26 11:32:54 thru UPI:634023586564 to Anamika general thru UPI. Bal INR 13423.50"

        assertNull(SmsParser.parse(body = otpSms, sender = "PNBSMS"))
        assertNull(SmsParser.parse(body = loanSms, sender = "VM-PNBSMS"))
        assertNull(SmsParser.parse(body = failedSms, sender = "PNBSMS"))
        assertNull(SmsParser.parse(body = personalSms, sender = "+919876543210"))
    }

    @Test
    fun `bank sender recognition handles PNB and rejects phone numbers`() {
        assertTrue(SmsParser.isBankSender("PNBSMS"))
        assertTrue(SmsParser.isBankSender("VM-PNBSMS"))
        assertTrue(SmsParser.isBankSender("AD-HDFCBK-S"))
        assertTrue(SmsParser.isBankSender("SBIINB"))
        assertFalse(SmsParser.isBankSender("+919876543210"))
        assertFalse(SmsParser.isBankSender("9876543210"))
        assertFalse(SmsParser.isBankSender(""))
    }

    @Test
    fun `parses Bank of India debit and credit SMS cleanly including double spaces and Avl Bal`() {
        val sms1 =
            "Rs.32.00 debited A/cXX5873 and credited to Delhi Metro via UPI Ref No 222387256713 on 08Dec26. Call 18001031906, if not done by you. -BOI"
        val p1 = SmsParser.parse(body = sms1, sender = "JD-BOIIND-S")
        assertNotNull(p1)
        p1!!
        assertEquals("DEBIT", p1.direction)
        assertEquals(32.00, p1.amount, 0.001)
        assertEquals("222387256713", p1.upiRef)
        assertEquals("Delhi Metro", p1.merchant)
        assertEquals("5873", p1.accountSuffix)
        assertEquals("Bank of India", p1.bankLabel)

        val sms2 =
            "Rs.75.00 debited A/cXX5873 and credited to RAMESH  KUMAR via UPI Ref No 222389740267 on 08Dec26. Call 18001031906, if not done by you. -BOI"
        val p2 = SmsParser.parse(body = sms2, sender = "JM-BOIIND-S")
        assertNotNull(p2)
        p2!!
        assertEquals("DEBIT", p2.direction)
        assertEquals(75.00, p2.amount, 0.001)
        assertEquals("RAMESH KUMAR", p2.merchant)
        assertEquals("222389740267", p2.upiRef)
        assertEquals("5873", p2.accountSuffix)

        val sms3 =
            "Rs.253.00 debited A/cXX5873 and credited to Zepto via UPI Ref No 618981578314 on 26Nov26. Call 18001031906, if not done by you. -BOI"
        val p3 = SmsParser.parse(body = sms3, sender = "JK-BOIIND-S")
        assertNotNull(p3)
        p3!!
        assertEquals(253.00, p3.amount, 0.001)
        assertEquals("Zepto", p3.merchant)
        assertEquals("618981578314", p3.upiRef)

        val sms4 =
            "BOI -  Rs.700.00 Credited to your Ac XX5873 on 09-12-26 by UPI ref No.634310574857.Avl Bal 2157.49"
        val p4 = SmsParser.parse(body = sms4, sender = "JM-BOIIND-S")
        assertNotNull(p4)
        p4!!
        assertEquals("CREDIT", p4.direction)
        assertEquals(700.00, p4.amount, 0.001)
        assertEquals("634310574857", p4.upiRef)
        assertEquals("5873", p4.accountSuffix)
        assertEquals("UPI credit", p4.merchant)
        assertEquals(2157.49, p4.balance!!, 0.001)

        val sms5 =
            "BOI -  Rs.1.00 Credited to your Ac XX5873 on 08-12-26 by UPI ref No.634269881683.Avl Bal 2493.49"
        val p5 = SmsParser.parse(body = sms5, sender = "JK-BOIIND-S")
        assertNotNull(p5)
        p5!!
        assertEquals("CREDIT", p5.direction)
        assertEquals(1.00, p5.amount, 0.001)
        assertEquals("634269881683", p5.upiRef)
        assertEquals("5873", p5.accountSuffix)
    }

    @Test
    fun `accepts TRAI headers bank-agnostically and rejects promo govt OTP and helpline misparses`() {
        for (prefix in listOf("JM", "JD", "JK", "JX")) {
            assertTrue(SmsParser.isBankSender("$prefix-BOIIND-S"))
            assertTrue(SmsParser.isBankSender("$prefix-KVBBNK-T"))
        }
        assertEquals("Bank of India", SmsParser.extractBankLabel("JD-BOIIND-S"))
        assertEquals("KVBBNK", SmsParser.extractBankLabel("JX-KVBBNK-T"))

        val otpRes = SmsParser.parseDetailed(
            body = "810877 is your OTP to log on to Delhivery",
            sender = "JD-DLHVRY-S"
        )
        assertNull(otpRes.parsed)
        assertEquals(SmsSkipReason.REJECTED_KEYWORD, otpRes.skipReason)

        val promoRes = SmsParser.parseDetailed(
            body = "45% Offer on Shein Get flat 25% off",
            sender = "JX-SHEINI-P"
        )
        assertNull(promoRes.parsed)
        assertEquals(SmsSkipReason.BAD_SENDER, promoRes.skipReason)

        val govtRes = SmsParser.parseDetailed(
            body = "TRAI DND notice Rs.0",
            sender = "JE-TRAIND-G"
        )
        assertNull(govtRes.parsed)
        assertEquals(SmsSkipReason.BAD_SENDER, govtRes.skipReason)

        val noAmountRes = SmsParser.parseDetailed(
            body = "Your A/c XX5873 was debited today. Call 18001031906.",
            sender = "JD-BOIIND-S"
        )
        assertNull(noAmountRes.parsed)
        assertEquals(SmsSkipReason.NO_AMOUNT, noAmountRes.skipReason)

        val noRefTx = SmsParser.parse(
            body = "Rs.50.00 debited A/cXX5873 on 08Dec26. Call 18001031906, if not done by you. -BOI",
            sender = "JD-BOIIND-S"
        )
        assertNotNull(noRefTx)
        assertEquals(50.0, noRefTx!!.amount, 0.001)
        assertNull(noRefTx.upiRef)
        assertEquals(
            "UPI Ref No XXXXXXXX6713. Call XXXXXXX1906.",
            SmsParser.maskForLog("UPI Ref No 222387256713. Call 18001031906.")
        )
    }
}
