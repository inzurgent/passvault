package com.passvault.passvault

import android.content.Context

/** Latest SMS/email verification code captured from notifications. */
object OtpCodeStore {
    private const val PREFS = "passvault_otp_inbox"
    private const val KEY_CODE = "code"
    private const val KEY_SOURCE = "source"
    private const val KEY_AT = "captured_at_ms"
    private const val FRESH_MS = 5 * 60 * 1000L

    data class Captured(
        val code: String,
        val source: String,
        val capturedAtMs: Long,
    ) {
        fun isFresh(now: Long = System.currentTimeMillis()): Boolean =
            now - capturedAtMs <= FRESH_MS

        fun toMap(): Map<String, Any> = mapOf(
            "code" to code,
            "source" to source,
            "capturedAtMs" to capturedAtMs,
            "fresh" to isFresh(),
        )
    }

    fun save(context: Context, code: String, source: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_CODE, code)
            .putString(KEY_SOURCE, source)
            .putLong(KEY_AT, System.currentTimeMillis())
            .apply()
    }

    fun get(context: Context): Captured? {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val code = prefs.getString(KEY_CODE, null)?.trim().orEmpty()
        if (code.isEmpty()) return null
        return Captured(
            code = code,
            source = prefs.getString(KEY_SOURCE, "") ?: "",
            capturedAtMs = prefs.getLong(KEY_AT, 0L),
        )
    }

    fun getFresh(context: Context): Captured? =
        get(context)?.takeIf { it.isFresh() }

    fun clear(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .apply()
    }
}
