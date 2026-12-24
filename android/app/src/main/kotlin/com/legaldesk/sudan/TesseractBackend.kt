package com.legaldesk.sudan

import android.graphics.BitmapFactory
import com.googlecode.tesseract.android.TessBaseAPI
import java.io.File

class TesseractBackend : NativeOcrBackend {
    override val engineName = "Tesseract4Android"
    override val engineVersion = "4.8.0"

    override fun recognize(bytes: ByteArray, language: String, tessdataDir: File?): NativeOcrResult {
        val parent = requireNotNull(tessdataDir?.parentFile) { "tessdata missing" }
        val bitmap = requireNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size)) {
            "unsupported image"
        }
        val tess = TessBaseAPI()
        try {
            check(tess.init(parent.absolutePath, language)) { "Tesseract init failed" }
            tess.setImage(bitmap)
            val text = tess.utF8Text ?: ""
            return NativeOcrResult(text, tess.meanConfidence() / 100.0)
        } finally {
            tess.recycle()
            bitmap.recycle()
        }
    }
}
