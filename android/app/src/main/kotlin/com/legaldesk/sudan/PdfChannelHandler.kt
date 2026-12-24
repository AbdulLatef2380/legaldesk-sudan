package com.legaldesk.sudan

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

/** رسم صفحات PDF محلياً عبر PdfRenderer (للمعاينة وOCR). */
class PdfChannelHandler(private val context: Context) {
    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.legaldesk.sudan/pdf").setMethodCallHandler { call, result ->
            val bytes = call.argument<ByteArray>("bytes")
            if (bytes == null) {
                result.error("invalid_args", "bytes is required", null)
                return@setMethodCallHandler
            }
            val page = call.argument<Int>("page") ?: 0
            val method = call.method
            val main = Handler(Looper.getMainLooper())
            Thread {
                try {
                    val out: Any = withRenderer(bytes) { r ->
                        if (method == "pageCount") r.pageCount else render(r, page)
                    }
                    main.post { result.success(out) }
                } catch (e: Throwable) {
                    main.post { result.error("PDF_FAILED", "تعذر فتح ملف PDF", e.message) }
                }
            }.start()
        }
    }

    // ملف مؤقت غير مشفر داخل ذاكرة التطبيق الخاصة، يُحذف فور الانتهاء.
    private fun <T> withRenderer(bytes: ByteArray, block: (PdfRenderer) -> T): T {
        val file = File.createTempFile("pdf", ".tmp", context.cacheDir)
        try {
            file.writeBytes(bytes)
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                PdfRenderer(fd).use { return block(it) }
            }
        } finally {
            file.delete()
        }
    }

    private fun render(renderer: PdfRenderer, index: Int): ByteArray {
        renderer.openPage(index).use { page ->
            val scale = minOf(3f, 2200f / maxOf(page.width, page.height))
            val bitmap = Bitmap.createBitmap(
                (page.width * scale).toInt(), (page.height * scale).toInt(), Bitmap.Config.ARGB_8888,
            )
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            bitmap.recycle()
            return out.toByteArray()
        }
    }
}
