package com.legaldesk.sudan

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * واجهة محرك OCR المحلي في Android لربط Tesseract أو Image Text Reader فعلياً
 * بعد إتمام اختبار الدقة العربية (CER/WER) على مستندات سودانية حقيقية.
 */
interface NativeOcrBackend {
    val engineName: String
    val engineVersion: String
    fun recognize(bytes: ByteArray, language: String, tessdataDir: File?): NativeOcrResult
}

data class NativeOcrResult(
    val text: String,
    val confidence: Double? = null,
)

/**
 * معالج قناتي OCR المحليتين:
 * 1) `com.legaldesk.sudan/ocr` (Tesseract OCR for Flutter)
 * 2) `com.legaldesk.sudan/ocr_image_text_reader` (Image Text Reader)
 *
 * لا يُعيد أي نص وهمي عند غياب النموذج العربي أو المحرك الأصلي؛ بل يعيد خطأً صريحاً
 * يوجّه المطور لوضع ملف `ara.traineddata` أو ربط المكتبة الأصلية.
 */
class OcrChannelHandler(
    private val context: Context,
    private val tesseractBackend: NativeOcrBackend? = null,
    private val imageTextReaderBackend: NativeOcrBackend? = null,
) {
    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, TESSERACT_CHANNEL).setMethodCallHandler { call, result ->
            handleTesseract(call, result)
        }
        MethodChannel(messenger, IMAGE_TEXT_READER_CHANNEL).setMethodCallHandler { call, result ->
            handleImageTextReader(call, result)
        }
    }

    private fun handleTesseract(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "recognizeBytes") {
            result.notImplemented()
            return
        }
        val bytes = call.argument<ByteArray>("bytes")
        val language = call.argument<String>("language") ?: "ara"
        val assetPath = call.argument<String>("trainedDataAsset")
            ?: "assets/tessdata/$language.traineddata"

        if (bytes == null || bytes.isEmpty()) {
            result.error("INVALID_IMAGE", "image bytes are empty", null)
            return
        }
        val backend = tesseractBackend
        if (backend == null) {
            result.error(
                "TESSERACT_NOT_BOUND",
                "اربط تنفيذ Tesseract المحلي وتأكد من تضمين $assetPath قبل الاعتماد.",
                null,
            )
            return
        }
        val outDir = File(context.filesDir, "tessdata").apply { mkdirs() }
        // "ara+eng" يحتاج ملف نموذج مستقلاً لكل لغة
        for (code in language.split('+')) {
            val modelFile = File(outDir, "$code.traineddata")
            if (modelFile.exists()) continue
            val asset = "assets/tessdata/$code.traineddata"
            try {
                context.assets.open("flutter_assets/$asset").use { input ->
                    modelFile.outputStream().use { output -> input.copyTo(output) }
                }
            } catch (e: Exception) {
                modelFile.delete()
                result.error("TRAINEDDATA_MISSING", "ملف النموذج غير موجود محلياً: $asset", e.message)
                return
            }
        }
        // التعرف بطيء: ينفذ خارج خيط الواجهة ثم تعاد النتيجة إليه
        val main = Handler(Looper.getMainLooper())
        Thread {
            try {
                val out = backend.recognize(bytes, language, outDir)
                main.post {
                    result.success(
                        mapOf(
                            "text" to out.text,
                            "version" to backend.engineVersion,
                            "confidence" to out.confidence,
                        ),
                    )
                }
            } catch (e: Throwable) {
                main.post { result.error("OCR_FAILED", e.message, null) }
            }
        }.start()
    }

    private fun handleImageTextReader(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "extractTextFromBytes") {
            result.notImplemented()
            return
        }
        val bytes = call.argument<ByteArray>("bytes")
        val language = call.argument<String>("language") ?: "ara"
        if (bytes == null || bytes.isEmpty()) {
            result.error("INVALID_IMAGE", "image bytes are empty", null)
            return
        }
        val backend = imageTextReaderBackend
        if (backend == null) {
            result.error(
                "ITR_NOT_BOUND",
                "اربط مكتبة Image Text Reader المحلية لاختبارها على مستندات سودانية حقيقية.",
                null,
            )
            return
        }
        try {
            val out = backend.recognize(bytes, language, null)
            result.success(
                mapOf(
                    "text" to out.text,
                    "version" to backend.engineVersion,
                    "confidence" to out.confidence,
                ),
            )
        } catch (e: Exception) {
            result.error("OCR_FAILED", e.message, null)
        }
    }

    companion object {
        const val TESSERACT_CHANNEL = "com.legaldesk.sudan/ocr"
        const val IMAGE_TEXT_READER_CHANNEL = "com.legaldesk.sudan/ocr_image_text_reader"
    }
}
