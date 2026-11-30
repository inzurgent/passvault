package com.passvault.passvault

import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class AutofillActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        System.setProperty("logs.folder", filesDir.absolutePath + "/logs")
        super.onCreate(savedInstanceState)
    }

    override fun getDartEntrypointFunctionName(): String {
        return "autofillEntryPoint"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        OtpInboxChannel.register(this, flutterEngine)
    }
}
