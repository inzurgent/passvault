package com.passvault.passvault

import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.provider.Settings
import android.app.Notification

/**
 * Reads SMS/email (and similar) notifications for one-time codes so Passvault
 * can autofill them — no READ_SMS and no Google Play Services required.
 */
class OtpNotificationListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null || sbn.isOngoing) return
        val pkg = sbn.packageName
        if (OtpCodeExtractor.shouldIgnorePackage(pkg)) return

        val extras = sbn.notification?.extras ?: return
        val bits = mutableListOf<String>()
        extras.getCharSequence(Notification.EXTRA_TITLE)?.let { bits.add(it.toString()) }
        extras.getCharSequence(Notification.EXTRA_TEXT)?.let { bits.add(it.toString()) }
        extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.let { bits.add(it.toString()) }
        extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.let { bits.add(it.toString()) }
        extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.forEach {
            bits.add(it.toString())
        }

        val blob = bits.joinToString("\n")
        val code = OtpCodeExtractor.extract(blob) ?: return
        OtpCodeStore.save(applicationContext, code, pkg ?: "notification")
        // Keep the active sign-in session ready to fill OTP without re-unlocking.
        AutofillSessionCache.updateTotp(applicationContext, code)
    }

    companion object {
        fun isEnabled(context: Context): Boolean {
            val flat = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners",
            ) ?: return false
            val me = ComponentName(context, OtpNotificationListener::class.java)
            return flat.split(':').any {
                ComponentName.unflattenFromString(it)?.packageName == me.packageName &&
                    ComponentName.unflattenFromString(it)?.className == me.className
            }
        }
    }
}
