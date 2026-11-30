package com.passvault.passvault

import android.content.Context

/**
 * Short-lived credentials for the current sign-in so password + SMS/email OTP
 * can be filled without unlocking again.
 */
object AutofillSessionCache {
    const val PREFS = "passvault_autofill_session"
    private const val KEY_ACTIVE = "active"
    private const val KEY_EXPIRES = "expires_at_ms"
    private const val KEY_USERNAME = "username"
    private const val KEY_PASSWORD = "password"
    private const val KEY_TOTP = "totp"
    private const val KEY_DOMAINS = "domains"
    private const val KEY_PACKAGES = "packages"
    private const val KEY_LABEL = "label"

    /** Default sign-in window after one unlock. */
    const val DEFAULT_TTL_MS = 15 * 60 * 1000L

    fun activate(
        context: Context,
        label: String,
        username: String,
        password: String,
        totp: String,
        domains: List<String>,
        packages: List<String>,
        ttlMs: Long = DEFAULT_TTL_MS,
    ) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_ACTIVE, true)
            .putLong(KEY_EXPIRES, System.currentTimeMillis() + ttlMs)
            .putString(KEY_LABEL, label)
            .putString(KEY_USERNAME, username)
            .putString(KEY_PASSWORD, password)
            .putString(KEY_TOTP, totp)
            .putString(KEY_DOMAINS, domains.joinToString("\n"))
            .putString(KEY_PACKAGES, packages.joinToString("\n"))
            .apply()
    }

    fun touch(context: Context, ttlMs: Long = DEFAULT_TTL_MS) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_ACTIVE, false)) return
        prefs.edit().putLong(KEY_EXPIRES, System.currentTimeMillis() + ttlMs).apply()
    }

    fun updateTotp(context: Context, totp: String) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!isActive(context)) return
        prefs.edit()
            .putString(KEY_TOTP, totp)
            .putLong(KEY_EXPIRES, System.currentTimeMillis() + DEFAULT_TTL_MS)
            .apply()
    }

    fun clear(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .apply()
    }

    fun isActive(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_ACTIVE, false)) return false
        return System.currentTimeMillis() <= prefs.getLong(KEY_EXPIRES, 0L)
    }
}
