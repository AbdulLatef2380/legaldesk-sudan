package com.legaldesk.sudan

import android.app.Activity
import android.content.DialogInterface
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** مصادقة حيوية بنافذة النظام (Android 9+) دون تبعيات خارجية. */
class BiometricChannelHandler(private val activity: Activity) {
    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.legaldesk.sudan/biometric")
            .setMethodCallHandler { call, result ->
                if (call.method != "authenticate") {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT < 28) {
                    result.success(false)
                } else {
                    authenticate(result)
                }
            }
    }

    @android.annotation.TargetApi(28)
    private fun authenticate(result: MethodChannel.Result) {
        var done = false
        fun finish(ok: Boolean) {
            if (done) return
            done = true
            result.success(ok)
        }
        try {
            val executor = activity.mainExecutor
            BiometricPrompt.Builder(activity)
                .setTitle("LegalDesk Sudan")
                .setSubtitle("تأكيد هوية مالك الخزينة")
                .setNegativeButton(
                    "استخدام الرمز",
                    executor,
                    DialogInterface.OnClickListener { _, _ -> finish(false) },
                )
                .build()
                .authenticate(
                    CancellationSignal(),
                    executor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(
                            r: BiometricPrompt.AuthenticationResult,
                        ) = finish(true)

                        override fun onAuthenticationError(code: Int, message: CharSequence) =
                            finish(false)
                    },
                )
        } catch (e: Exception) {
            finish(false)
        }
    }
}
