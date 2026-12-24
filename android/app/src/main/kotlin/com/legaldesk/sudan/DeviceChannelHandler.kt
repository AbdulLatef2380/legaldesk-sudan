package com.legaldesk.sudan

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.content.Context
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.FileOutputStream

/** منع لقطة الشاشة وطباعة PDF عبر خدمة الطباعة في Android. */
class DeviceChannelHandler(private val activity: Activity) {
    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.legaldesk.sudan/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    if (call.argument<Boolean>("secure") == true) {
                        activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                "printPdf" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val name = call.argument<String>("name") ?: "document"
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("INVALID_ARGS", "bytes is required", null)
                    } else {
                        val manager = activity.getSystemService(Context.PRINT_SERVICE) as PrintManager
                        manager.print(name, PdfBytesAdapter(name, bytes), null)
                        result.success(null)
                    }
                }
                "openUrl" -> {
                    val uri = Uri.parse(call.argument<String>("url") ?: "")
                    result.success(uri.scheme == "https" && launch(Intent(Intent.ACTION_VIEW, uri)))
                }
                "shareText" -> {
                    val send = Intent(Intent.ACTION_SEND)
                        .setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                    result.success(launch(Intent.createChooser(send, null)))
                }
                "composeEmail" -> {
                    val mail = Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:"))
                        .putExtra(Intent.EXTRA_EMAIL, arrayOf(call.argument<String>("to")))
                        .putExtra(Intent.EXTRA_SUBJECT, call.argument<String>("subject"))
                        .putExtra(Intent.EXTRA_TEXT, call.argument<String>("body"))
                    result.success(launch(mail))
                }
                "appVersion" -> result.success(
                    activity.packageManager.getPackageInfo(activity.packageName, 0).versionName
                )
                else -> result.notImplemented()
            }
        }
    }
    private fun launch(intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (e: ActivityNotFoundException) {
        false
    }
}

/** يمرر PDF الجاهز من الذاكرة دون كتابة ملف مؤقت غير مشفر. */
private class PdfBytesAdapter(
    private val name: String,
    private val bytes: ByteArray,
) : PrintDocumentAdapter() {
    override fun onLayout(
        oldAttributes: PrintAttributes?,
        newAttributes: PrintAttributes,
        cancellationSignal: CancellationSignal?,
        callback: LayoutResultCallback,
        extras: Bundle?,
    ) {
        if (cancellationSignal?.isCanceled == true) {
            callback.onLayoutCancelled()
            return
        }
        val info = PrintDocumentInfo.Builder("$name.pdf")
            .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
            .build()
        callback.onLayoutFinished(info, oldAttributes != newAttributes)
    }

    override fun onWrite(
        pages: Array<out PageRange>,
        destination: ParcelFileDescriptor,
        cancellationSignal: CancellationSignal?,
        callback: WriteResultCallback,
    ) {
        try {
            FileOutputStream(destination.fileDescriptor).use { it.write(bytes) }
            callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
        } catch (e: Exception) {
            callback.onWriteFailed(e.message)
        }
    }
}
