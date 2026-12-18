package com.rautrex.app

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import java.security.MessageDigest
import java.util.Locale

/**
 * Native SQLite queue storing parsed bank SMS and allowlisted payment-app
 * notifications before Dart/Flutter syncs them into the main app database.
 *
 * Uses its own dedicated database file (`rautrex_native_queue.db`) so it never
 * contends with or modifies Flutter's `sqflite` database (`rautrex.db`).
 *
 * Privacy guarantees (v2+):
 * - Raw SMS / notification text is NEVER persisted unmasked; parsed fields and
 *   masked text (`PrivacyMasker.maskRawText`) are stored instead.
 * - Rows are DELETED upon confirmed Dart sync/dedupe instead of kept marked synced.
 */
class PendingSmsStore private constructor(context: Context) :
    SQLiteOpenHelper(context.applicationContext, DATABASE_NAME, null, DATABASE_VERSION) {

    companion object {
        const val DATABASE_NAME = "rautrex_native_queue.db"
        const val DATABASE_VERSION = 2

        const val TABLE_PENDING_SMS = "pending_sms"
        const val TABLE_PENDING_NOTIFICATIONS = "pending_notifications"

        @Volatile
        private var instance: PendingSmsStore? = null

        fun getInstance(context: Context): PendingSmsStore {
            return instance ?: synchronized(this) {
                instance ?: PendingSmsStore(context.applicationContext).also { instance = it }
            }
        }

        fun computeSha1Hex(input: String): String {
            val digest = MessageDigest.getInstance("SHA-1")
            val bytes = digest.digest(input.toByteArray(Charsets.UTF_8))
            return bytes.joinToString(separator = "") { b ->
                "%02x".format(Locale.US, b.toInt() and 0xFF)
            }
        }

        fun buildSmsFallbackDedupeKey(sender: String, amount: Double, txnTimeMillis: Long): String {
            val formattedAmount = String.format(Locale.US, "%.2f", amount)
            return computeSha1Hex("${sender.trim().uppercase(Locale.US)}|$formattedAmount|$txnTimeMillis")
        }

        fun buildNotificationDedupeKey(
            packageName: String,
            postTimeMillis: Long,
            title: String,
            text: String,
            bigText: String
        ): String {
            return computeSha1Hex("$packageName|$postTimeMillis|$title|$text|$bigText")
        }
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE $TABLE_PENDING_SMS (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                upi_ref TEXT UNIQUE,
                dedupe_key TEXT UNIQUE,
                amount REAL,
                direction TEXT,
                merchant TEXT,
                balance REAL,
                account_suffix TEXT,
                txn_time_millis INTEGER,
                raw_body TEXT,
                sender TEXT,
                received_at INTEGER,
                synced INTEGER DEFAULT 0
            )
            """.trimIndent()
        )
        db.execSQL(
            "CREATE INDEX idx_pending_sms_synced ON $TABLE_PENDING_SMS (synced)"
        )

        db.execSQL(
            """
            CREATE TABLE $TABLE_PENDING_NOTIFICATIONS (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                dedupe_key TEXT UNIQUE,
                package_name TEXT,
                title TEXT,
                text TEXT,
                big_text TEXT,
                amount REAL,
                direction TEXT,
                merchant TEXT,
                upi_ref TEXT,
                parsed INTEGER DEFAULT 0,
                post_time_millis INTEGER,
                received_at INTEGER,
                synced INTEGER DEFAULT 0
            )
            """.trimIndent()
        )
        db.execSQL(
            "CREATE INDEX idx_pending_notif_synced ON $TABLE_PENDING_NOTIFICATIONS (synced)"
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion < 2) {
            db.delete(TABLE_PENDING_SMS, "synced = 1", null)
            db.delete(TABLE_PENDING_NOTIFICATIONS, "synced = 1", null)

            ensureColumn(db, TABLE_PENDING_SMS, "account_suffix", "TEXT")
            ensureColumn(db, TABLE_PENDING_NOTIFICATIONS, "amount", "REAL")
            ensureColumn(db, TABLE_PENDING_NOTIFICATIONS, "direction", "TEXT")
            ensureColumn(db, TABLE_PENDING_NOTIFICATIONS, "merchant", "TEXT")
            ensureColumn(db, TABLE_PENDING_NOTIFICATIONS, "upi_ref", "TEXT")
            ensureColumn(db, TABLE_PENDING_NOTIFICATIONS, "parsed", "INTEGER DEFAULT 0")

            // Backfill strict fields & mask any lingering unsynced SMS rows
            val smsCursor = db.query(
                TABLE_PENDING_SMS,
                arrayOf("id", "raw_body", "account_suffix", "balance"),
                null,
                null,
                null,
                null,
                null
            )
            smsCursor.use { c ->
                val idIdx = c.getColumnIndexOrThrow("id")
                val rawIdx = c.getColumnIndexOrThrow("raw_body")
                val suffixIdx = c.getColumnIndexOrThrow("account_suffix")
                while (c.moveToNext()) {
                    val id = c.getLong(idIdx)
                    val rawBody = if (c.isNull(rawIdx)) "" else c.getString(rawIdx)
                    val existingSuffix = if (c.isNull(suffixIdx)) null else c.getString(suffixIdx)
                    val strictBal = if (rawBody.isNotEmpty()) SmsParser.extractAvailableBalance(rawBody) else null
                    val suffix = existingSuffix ?: SmsParser.extractAccountSuffix(rawBody)
                    val maskedBody = PrivacyMasker.maskRawText(rawBody)

                    val cv = ContentValues().apply {
                        put("raw_body", maskedBody)
                        if (strictBal != null) put("balance", strictBal) else putNull("balance")
                        if (!suffix.isNullOrBlank()) put("account_suffix", suffix)
                    }
                    db.update(TABLE_PENDING_SMS, cv, "id = ?", arrayOf(id.toString()))
                }
            }

            // Parse & mask any lingering unsynced notification rows
            val notifCursor = db.query(
                TABLE_PENDING_NOTIFICATIONS,
                arrayOf("id", "package_name", "title", "text", "big_text"),
                null,
                null,
                null,
                null,
                null
            )
            notifCursor.use { c ->
                val idIdx = c.getColumnIndexOrThrow("id")
                val pkgIdx = c.getColumnIndexOrThrow("package_name")
                val titleIdx = c.getColumnIndexOrThrow("title")
                val textIdx = c.getColumnIndexOrThrow("text")
                val bigIdx = c.getColumnIndexOrThrow("big_text")
                while (c.moveToNext()) {
                    val id = c.getLong(idIdx)
                    val pkg = if (c.isNull(pkgIdx)) "" else c.getString(pkgIdx)
                    val title = if (c.isNull(titleIdx)) "" else c.getString(titleIdx)
                    val text = if (c.isNull(textIdx)) "" else c.getString(textIdx)
                    val bigText = if (c.isNull(bigIdx)) "" else c.getString(bigIdx)
                    val parsedNotif = NotificationParser.parse(pkg, title, text, bigText)
                    if (parsedNotif == null && !BuildConfig.DEBUG) {
                        db.delete(TABLE_PENDING_NOTIFICATIONS, "id = ?", arrayOf(id.toString()))
                        continue
                    }
                    val cv = ContentValues().apply {
                        put("title", PrivacyMasker.maskRawText(title))
                        put("text", PrivacyMasker.maskRawText(text))
                        put("big_text", PrivacyMasker.maskRawText(bigText))
                        if (parsedNotif != null) {
                            put("amount", parsedNotif.amount)
                            put("direction", parsedNotif.direction)
                            if (parsedNotif.merchant != null) put("merchant", parsedNotif.merchant)
                            if (parsedNotif.upiRef != null) put("upi_ref", parsedNotif.upiRef)
                            put("parsed", 1)
                        } else {
                            put("parsed", 0)
                        }
                    }
                    db.update(TABLE_PENDING_NOTIFICATIONS, cv, "id = ?", arrayOf(id.toString()))
                }
            }
        }
    }

    private fun ensureColumn(db: SQLiteDatabase, table: String, column: String, sqlType: String) {
        val cursor = db.rawQuery("PRAGMA table_info($table)", null)
        var exists = false
        cursor.use { c ->
            val nameIdx = c.getColumnIndex("name")
            while (c.moveToNext()) {
                if (nameIdx != -1 && c.getString(nameIdx).equals(column, ignoreCase = true)) {
                    exists = true
                    break
                }
            }
        }
        if (!exists) {
            db.execSQL("ALTER TABLE $table ADD COLUMN $column $sqlType")
        }
    }

    /**
     * Inserts parsed SMS fields and masked SMS body into [TABLE_PENDING_SMS]
     * using CONFLICT_IGNORE. Returns the inserted row id, or -1 if ignored as a duplicate.
     */
    fun insertSms(
        parsed: ParsedSms,
        sender: String,
        rawBody: String,
        receivedAtMillis: Long
    ): Long {
        val effectiveTxnTime = parsed.txnTimeMillis ?: receivedAtMillis
        val upiRef = parsed.upiRef?.trim()?.takeIf { it.isNotEmpty() }
        val dedupeKey = upiRef ?: buildSmsFallbackDedupeKey(sender, parsed.amount, effectiveTxnTime)
        val maskedBody = PrivacyMasker.maskRawText(rawBody)

        val values = ContentValues().apply {
            if (upiRef != null) {
                put("upi_ref", upiRef)
            } else {
                putNull("upi_ref")
            }
            put("dedupe_key", dedupeKey)
            put("amount", parsed.amount)
            put("direction", parsed.direction)
            if (!parsed.merchant.isNullOrBlank()) {
                put("merchant", parsed.merchant.trim())
            } else {
                putNull("merchant")
            }
            if (parsed.availableBalance != null) {
                put("balance", parsed.availableBalance)
            } else {
                putNull("balance")
            }
            if (!parsed.accountSuffix.isNullOrBlank()) {
                put("account_suffix", parsed.accountSuffix.trim())
            } else {
                putNull("account_suffix")
            }
            put("txn_time_millis", effectiveTxnTime)
            put("raw_body", maskedBody)
            put("sender", sender)
            put("received_at", receivedAtMillis)
            put("synced", 0)
        }

        return writableDatabase.insertWithOnConflict(
            TABLE_PENDING_SMS,
            null,
            values,
            SQLiteDatabase.CONFLICT_IGNORE
        )
    }

    /**
     * Inserts parsed notification fields and masked notification text into [TABLE_PENDING_NOTIFICATIONS].
     * Returns the inserted row id, or -1 if ignored as a duplicate or unparsed in release.
     */
    fun insertNotification(
        packageName: String,
        title: String,
        text: String,
        bigText: String,
        postTimeMillis: Long,
        receivedAtMillis: Long,
        parsed: ParsedNotification? = NotificationParser.parse(packageName, title, text, bigText)
    ): Long {
        if (parsed == null && !BuildConfig.DEBUG) {
            return -1L
        }

        val dedupeKey = buildNotificationDedupeKey(
            packageName = packageName,
            postTimeMillis = postTimeMillis,
            title = title,
            text = text,
            bigText = bigText
        )

        val values = ContentValues().apply {
            put("dedupe_key", dedupeKey)
            put("package_name", packageName)
            put("title", PrivacyMasker.maskRawText(title))
            put("text", PrivacyMasker.maskRawText(text))
            put("big_text", PrivacyMasker.maskRawText(bigText))
            if (parsed != null) {
                put("amount", parsed.amount)
                put("direction", parsed.direction)
                if (!parsed.merchant.isNullOrBlank()) {
                    put("merchant", parsed.merchant)
                } else {
                    putNull("merchant")
                }
                if (!parsed.upiRef.isNullOrBlank()) {
                    put("upi_ref", parsed.upiRef)
                } else {
                    putNull("upi_ref")
                }
                put("parsed", 1)
            } else {
                putNull("amount")
                putNull("direction")
                putNull("merchant")
                putNull("upi_ref")
                put("parsed", 0)
            }
            put("post_time_millis", postTimeMillis)
            put("received_at", receivedAtMillis)
            put("synced", 0)
        }

        return writableDatabase.insertWithOnConflict(
            TABLE_PENDING_NOTIFICATIONS,
            null,
            values,
            SQLiteDatabase.CONFLICT_IGNORE
        )
    }

    fun getPendingSms(): List<Map<String, Any?>> {
        val rows = ArrayList<Map<String, Any?>>()
        val cursor = readableDatabase.query(
            TABLE_PENDING_SMS,
            arrayOf(
                "id",
                "upi_ref",
                "amount",
                "direction",
                "merchant",
                "balance",
                "account_suffix",
                "txn_time_millis",
                "raw_body",
                "sender",
                "received_at"
            ),
            "synced = 0",
            null,
            null,
            null,
            "txn_time_millis ASC, id ASC"
        )

        cursor.use { c ->
            val idIdx = c.getColumnIndexOrThrow("id")
            val upiRefIdx = c.getColumnIndexOrThrow("upi_ref")
            val amountIdx = c.getColumnIndexOrThrow("amount")
            val dirIdx = c.getColumnIndexOrThrow("direction")
            val merchantIdx = c.getColumnIndexOrThrow("merchant")
            val balanceIdx = c.getColumnIndexOrThrow("balance")
            val suffixIdx = c.getColumnIndexOrThrow("account_suffix")
            val txnTimeIdx = c.getColumnIndexOrThrow("txn_time_millis")
            val rawBodyIdx = c.getColumnIndexOrThrow("raw_body")
            val senderIdx = c.getColumnIndexOrThrow("sender")
            val receivedAtIdx = c.getColumnIndexOrThrow("received_at")

            while (c.moveToNext()) {
                rows.add(
                    mapOf(
                        "id" to c.getLong(idIdx),
                        "upi_ref" to if (c.isNull(upiRefIdx)) null else c.getString(upiRefIdx),
                        "amount" to if (c.isNull(amountIdx)) null else c.getDouble(amountIdx),
                        "direction" to if (c.isNull(dirIdx)) null else c.getString(dirIdx),
                        "merchant" to if (c.isNull(merchantIdx)) null else c.getString(merchantIdx),
                        "balance" to if (c.isNull(balanceIdx)) null else c.getDouble(balanceIdx),
                        "account_suffix" to if (c.isNull(suffixIdx)) null else c.getString(suffixIdx),
                        "txn_time_millis" to if (c.isNull(txnTimeIdx)) null else c.getLong(txnTimeIdx),
                        "raw_body" to if (c.isNull(rawBodyIdx)) null else c.getString(rawBodyIdx),
                        "sender" to if (c.isNull(senderIdx)) null else c.getString(senderIdx),
                        "received_at" to if (c.isNull(receivedAtIdx)) null else c.getLong(receivedAtIdx)
                    )
                )
            }
        }
        return rows
    }

    fun getPendingNotifications(): List<Map<String, Any?>> {
        val rows = ArrayList<Map<String, Any?>>()
        val cursor = readableDatabase.query(
            TABLE_PENDING_NOTIFICATIONS,
            arrayOf(
                "id",
                "dedupe_key",
                "package_name",
                "title",
                "text",
                "big_text",
                "amount",
                "direction",
                "merchant",
                "upi_ref",
                "parsed",
                "post_time_millis",
                "received_at"
            ),
            "synced = 0",
            null,
            null,
            null,
            "post_time_millis ASC, id ASC"
        )

        cursor.use { c ->
            val idIdx = c.getColumnIndexOrThrow("id")
            val dedupeKeyIdx = c.getColumnIndexOrThrow("dedupe_key")
            val pkgIdx = c.getColumnIndexOrThrow("package_name")
            val titleIdx = c.getColumnIndexOrThrow("title")
            val textIdx = c.getColumnIndexOrThrow("text")
            val bigTextIdx = c.getColumnIndexOrThrow("big_text")
            val amountIdx = c.getColumnIndexOrThrow("amount")
            val dirIdx = c.getColumnIndexOrThrow("direction")
            val merchantIdx = c.getColumnIndexOrThrow("merchant")
            val upiRefIdx = c.getColumnIndexOrThrow("upi_ref")
            val parsedIdx = c.getColumnIndexOrThrow("parsed")
            val postTimeIdx = c.getColumnIndexOrThrow("post_time_millis")
            val receivedAtIdx = c.getColumnIndexOrThrow("received_at")

            while (c.moveToNext()) {
                rows.add(
                    mapOf(
                        "id" to c.getLong(idIdx),
                        "dedupe_key" to (if (c.isNull(dedupeKeyIdx)) "" else c.getString(dedupeKeyIdx)),
                        "package" to c.getString(pkgIdx),
                        "title" to (if (c.isNull(titleIdx)) "" else c.getString(titleIdx)),
                        "text" to (if (c.isNull(textIdx)) "" else c.getString(textIdx)),
                        "bigText" to (if (c.isNull(bigTextIdx)) "" else c.getString(bigTextIdx)),
                        "amount" to (if (c.isNull(amountIdx)) null else c.getDouble(amountIdx)),
                        "direction" to (if (c.isNull(dirIdx)) null else c.getString(dirIdx)),
                        "merchant" to (if (c.isNull(merchantIdx)) null else c.getString(merchantIdx)),
                        "upi_ref" to (if (c.isNull(upiRefIdx)) null else c.getString(upiRefIdx)),
                        "parsed" to (if (c.isNull(parsedIdx)) 0 else c.getInt(parsedIdx)),
                        "timestamp" to c.getLong(postTimeIdx),
                        "received_at" to c.getLong(receivedAtIdx)
                    )
                )
            }
        }
        return rows
    }

    /** Deletes confirmed SMS queue rows immediately so no queue text remains on device. */
    fun markSmsSynced(ids: List<Long>): Int = deleteRowsByIds(TABLE_PENDING_SMS, ids)

    /** Deletes confirmed notification queue rows immediately so no queue text remains on device. */
    fun markNotificationsSynced(ids: List<Long>): Int =
        deleteRowsByIds(TABLE_PENDING_NOTIFICATIONS, ids)

    /** One-time v8 cleanup: removes any pre-existing rows that were previously marked synced. */
    fun deleteSyncedRows(): Int {
        val db = writableDatabase
        val smsDeleted = db.delete(TABLE_PENDING_SMS, "synced = 1", null)
        val notifDeleted = db.delete(TABLE_PENDING_NOTIFICATIONS, "synced = 1", null)
        return smsDeleted + notifDeleted
    }

    /** Full wipe: deletes every row from both native queue tables while retaining schema. */
    fun clearAllTables(): Int {
        val db = writableDatabase
        val smsDeleted = db.delete(TABLE_PENDING_SMS, null, null)
        val notifDeleted = db.delete(TABLE_PENDING_NOTIFICATIONS, null, null)
        return smsDeleted + notifDeleted
    }

    private fun deleteRowsByIds(tableName: String, ids: List<Long>): Int {
        if (ids.isEmpty()) return 0
        var totalDeleted = 0
        // Chunk by 500 to stay safely within SQLite max host parameters (999)
        for (chunk in ids.chunked(500)) {
            val placeholders = chunk.joinToString(",") { "?" }
            val args = chunk.map { it.toString() }.toTypedArray()
            totalDeleted += writableDatabase.delete(
                tableName,
                "id IN ($placeholders)",
                args
            )
        }
        return totalDeleted
    }
}
