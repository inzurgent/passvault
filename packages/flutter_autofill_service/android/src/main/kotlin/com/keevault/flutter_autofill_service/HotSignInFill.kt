package com.keevault.flutter_autofill_service

import android.content.Context
import android.net.Uri
import android.os.Build
import android.service.autofill.Dataset
import android.service.autofill.FillResponse
import android.service.autofill.Presentations
import android.view.autofill.AutofillId
import android.view.autofill.AutofillValue
import android.widget.RemoteViews
import io.github.oshai.kotlinlogging.KotlinLogging

private val hotLogger = KotlinLogging.logger {}

/**
 * If Passvault has an active sign-in session, build a FillResponse that fills
 * immediately (no unlock chip). SharedPreferences are written by the app.
 */
object HotSignInFill {
    private const val SESSION_PREFS = "passvault_autofill_session"
    private const val OTP_PREFS = "passvault_otp_inbox"
    private const val OTP_FRESH_MS = 10 * 60 * 1000L

    fun tryBuild(
        context: Context,
        parser: AssistStructureParser,
        packageName: String,
    ): FillResponse? {
        val session = context.getSharedPreferences(SESSION_PREFS, Context.MODE_PRIVATE)
        if (!session.getBoolean("active", false)) {
            hotLogger.info { "Hot fill skipped: no active session" }
            return null
        }
        val expires = session.getLong("expires_at_ms", 0L)
        if (System.currentTimeMillis() > expires) {
            hotLogger.info { "Hot fill skipped: session expired" }
            return null
        }

        val label = session.getString("label", "Passvault") ?: "Passvault"
        val username = session.getString("username", "") ?: ""
        val password = session.getString("password", "") ?: ""
        var totp = session.getString("totp", "") ?: ""
        val domains = (session.getString("domains", "") ?: "")
            .split('\n')
            .mapNotNull { hostOf(it) }
            .toSet()
        val packages = (session.getString("packages", "") ?: "")
            .split('\n')
            .map { it.trim().lowercase() }
            .filter { it.isNotEmpty() }
            .toSet()

        val otpInbox = context.getSharedPreferences(OTP_PREFS, Context.MODE_PRIVATE)
        val otpCode = otpInbox.getString("code", null)?.trim().orEmpty()
        val otpAt = otpInbox.getLong("captured_at_ms", 0L)
        if (otpCode.isNotEmpty() && System.currentTimeMillis() - otpAt <= OTP_FRESH_MS) {
            totp = otpCode
        }

        if (username.isEmpty() && password.isEmpty() && totp.isEmpty()) {
            hotLogger.info { "Hot fill skipped: session empty" }
            return null
        }

        val requestDomains = parser.webDomains.mapNotNull { hostOf(it.domain) }.toSet()
        val requestPkg = parser.appId?.lowercase()
        val hasPasswordFields = !parser.fieldIds[AutofillInputType.Password].isNullOrEmpty() ||
            !parser.fieldIds[AutofillInputType.NewPassword].isNullOrEmpty()
        val hasTotpFields = !parser.fieldIds[AutofillInputType.TOTP].isNullOrEmpty()
        val onlyOtpLike = !hasPasswordFields && (hasTotpFields || totp.isNotEmpty())

        val domainOk = requestDomains.isEmpty() || domains.isEmpty() ||
            requestDomains.any { rd -> domains.any { d -> hostsMatch(rd, d) } }
        val packageOk = requestPkg == null || parser.appIsBrowser || packages.isEmpty() ||
            packages.contains(requestPkg)

        // During an active sign-in, prefer filling over strict matching.
        val allow = onlyOtpLike || (domainOk && packageOk) || domains.isEmpty()
        if (!allow) {
            hotLogger.info {
                "Hot fill skipped: no match appId=${parser.appId} domains=$requestDomains sessionDomains=$domains"
            }
            return null
        }

        val presentation = RemoteViews(packageName, android.R.layout.simple_list_item_1).apply {
            setTextViewText(android.R.id.text1, if (totp.isNotEmpty() && onlyOtpLike) "OTP: $label" else label)
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Dataset.Builder(
                Presentations.Builder()
                    .setMenuPresentation(presentation)
                    .build()
            )
        } else {
            Dataset.Builder(presentation)
        }.setId("hot-session")

        val filled = mutableSetOf<AutofillId>()
        var filledAny = false

        fun put(id: AutofillId, value: String) {
            if (value.isBlank() || !filled.add(id)) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                builder.setValue(id, AutofillValue.forText(value))
            } else {
                builder.setValue(id, AutofillValue.forText(value), presentation)
            }
            filledAny = true
        }

        for ((type, field) in parser.fillableFields()) {
            val value = when (type) {
                AutofillInputType.Password, AutofillInputType.NewPassword -> password
                AutofillInputType.TOTP -> totp
                AutofillInputType.Email, AutofillInputType.UserName, AutofillInputType.NewUserName -> username
                else -> username
            }
            put(field.autofillId, value)
        }

        // OTP pages often use unmarked fields — fill remaining credential ids with the code.
        if (totp.isNotEmpty() && (onlyOtpLike || hasTotpFields || !filledAny)) {
            for (id in parser.autoFillIds) {
                put(id, totp)
            }
        }

        if (!filledAny) {
            hotLogger.info { "Hot fill skipped: no fillable values for detected fields" }
            return null
        }

        // Extend session while actively signing in.
        session.edit().putLong("expires_at_ms", System.currentTimeMillis() + 15 * 60 * 1000L).apply()

        hotLogger.info {
            "Hot sign-in fill appId=${parser.appId} domains=$requestDomains otp=${totp.isNotEmpty()} fields=${filled.size}"
        }
        return FillResponse.Builder().addDataset(builder.build()).build()
    }

    private fun hostOf(raw: String?): String? {
        if (raw.isNullOrBlank()) return null
        val trimmed = raw.trim().lowercase()
        return try {
            val uri = Uri.parse(if (trimmed.contains("://")) trimmed else "https://$trimmed")
            val host = uri.host?.trim('.')
            if (!host.isNullOrBlank()) host
            else trimmed.removePrefix("https://").removePrefix("http://").substringBefore('/').trim('.')
        } catch (_: Exception) {
            trimmed.removePrefix("https://").removePrefix("http://").substringBefore('/').trim('.')
        }?.takeIf { it.isNotEmpty() }
    }

    private fun hostsMatch(a: String, b: String): Boolean {
        return a == b || a.endsWith(".$b") || b.endsWith(".$a")
    }
}
