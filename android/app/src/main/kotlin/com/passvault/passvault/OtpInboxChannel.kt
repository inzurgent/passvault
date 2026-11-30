package com.passvault.passvault

import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

object OtpInboxChannel {
    const val CHANNEL = "com.passvault.passvault/otp_inbox"

    fun register(activity: android.app.Activity, flutterEngine: FlutterEngine) {
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationAccessEnabled" ->
                    result.success(OtpNotificationListener.isEnabled(activity))
                "openNotificationListenerSettings" -> {
                    activity.startActivity(
                        Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(null)
                }
                "getLatestOtp" ->
                    result.success(OtpCodeStore.get(activity)?.toMap())
                "clearLatestOtp" -> {
                    OtpCodeStore.clear(activity)
                    result.success(null)
                }
                "isSignInSessionActive" ->
                    result.success(AutofillSessionCache.isActive(activity))
                "saveSignInSession" -> {
                    val label = call.argument<String>("label") ?: "Passvault"
                    val username = call.argument<String>("username") ?: ""
                    val password = call.argument<String>("password") ?: ""
                    val totp = call.argument<String>("totp") ?: ""
                    val domains = call.argument<List<String>>("domains") ?: emptyList()
                    val packages = call.argument<List<String>>("packages") ?: emptyList()
                    AutofillSessionCache.activate(
                        activity,
                        label = label,
                        username = username,
                        password = password,
                        totp = totp,
                        domains = domains,
                        packages = packages,
                    )
                    result.success(null)
                }
                "clearSignInSession" -> {
                    AutofillSessionCache.clear(activity)
                    result.success(null)
                }
                "touchSignInSession" -> {
                    AutofillSessionCache.touch(activity)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
