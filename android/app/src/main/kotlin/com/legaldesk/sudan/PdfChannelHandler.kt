package com.legaldesk.sudan

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Build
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
            val jpeg = call.argument<Boolean>("jpeg") ?: false
            val main = Handler(Looper.getMainLooper())
            Thread {
                try {
                    val out: Any = if (method == "toJpeg") toJpeg(bytes) else withRenderer(bytes) { r ->
                        if (method == "pageCount") r.pageCount else render(r, page, jpeg)
                    }
                    main.post { result.success(out) }
                } catch (e: Throwable) {
                    main.post { result.error("PDF_FAILED", "تعذرت معالجة الملف", e.message) }
                }
            }.start()
        }
    }

    private fun toJpeg(bytes: ByteArray): ByteArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 1600) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            ?: throw IllegalArgumentException("not an image")
        val degrees = if (Build.VERSION.SDK_INT >= 24) {
            when (ExifInterface(bytes.inputStream())
                .getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
        } else 0f
        val upright = Bitmap.createBitmap(
            decoded, 0, 0, decoded.width, decoded.height,
            Matrix().apply { postRotate(degrees) }, true,
        )
        // JPEG بلا شفافية، فتُرسم الصورة على خلفية بيضاء.
        val flat = Bitmap.createBitmap(upright.width, upright.height, Bitmap.Config.ARGB_8888)
        Canvas(flat).apply {
            drawColor(Color.WHITE)
            drawBitmap(upright, 0f, 0f, null)
        }
        val out = ByteArrayOutputStream()
        flat.compress(Bitmap.CompressFormat.JPEG, 88, out)
        return out.toByteArray()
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

    private fun render(renderer: PdfRenderer, index: Int, jpeg: Boolean): ByteArray {
        renderer.openPage(index).use { page ->
            val scale = minOf(3f, 2200f / maxOf(page.width, page.height))
            val bitmap = Bitmap.createBitmap(
                (page.width * scale).toInt(), (page.height * scale).toInt(), Bitmap.Config.ARGB_8888,
            )
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            val out = ByteArrayOutputStream()
            val format = if (jpeg) Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG
            bitmap.compress(format, 92, out)
            bitmap.recycle()
            return out.toByteArray()
        }
    }
}
