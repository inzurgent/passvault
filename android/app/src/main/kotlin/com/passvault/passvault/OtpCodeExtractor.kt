package com.passvault.passvault

/**
 * Pulls a verification code out of SMS/email notification text.
 */
object OtpCodeExtractor {
    private val patterns = listOf(
        Regex("""(?i)(?:code|otp|pin|passcode|verification|verify|security|login|one[-\s]?time|auth|認証|코드|код)[^\d\n]{0,40}(\d(?:[\s\-]?\d){3,7})\b"""),
        Regex("""(?i)(?:code|otp|pin)\s*(?:is|=|:)?\s*(\d{4,8})\b"""),
        Regex("""(?i)(?:amazon|google|apple|microsoft|paypal|bank).{0,80}?\b(\d{6})\b"""),
        Regex("""\b(\d{3})\s*[-\s]\s*(\d{3})\b"""),
        Regex("""(?<![\d])(\d{6})(?![\d])"""),
        Regex("""(?<![\d])(\d{4,8})(?![\d])"""),
    )

    private val ignoreApps = setOf(
        "com.passvault.passvault",
        "android",
        "com.android.systemui",
    )

    fun shouldIgnorePackage(packageName: String?): Boolean {
        if (packageName.isNullOrBlank()) return true
        return packageName in ignoreApps
    }

    fun extract(text: String): String? {
        val normalized = text.replace('\u00A0', ' ').trim()
        if (normalized.length < 4) return null

        for (pattern in patterns) {
            val match = pattern.find(normalized) ?: continue
            val code = if (match.groupValues.size >= 3 && match.groupValues[2].isNotEmpty()) {
                match.groupValues[1] + match.groupValues[2]
            } else {
                match.groupValues[1]
            }
            val cleaned = clean(code)
            // Skip likely years / short junk unless message mentions otp-ish words.
            if (cleaned.length == 4 && !Regex("""(?i)code|otp|pin|verify""").containsMatchIn(normalized)) {
                continue
            }
            if (cleaned.length in 4..8) return cleaned
        }
        return null
    }

    private fun clean(raw: String): String =
        raw.replace(Regex("""[\s\-]"""), "")
}
