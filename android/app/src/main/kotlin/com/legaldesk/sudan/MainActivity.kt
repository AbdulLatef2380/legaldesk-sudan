package com.legaldesk.sudan

import android.app.Activity
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var captureResult: MethodChannel.Result? = null
    private val captureFile get() = java.io.File(cacheDir, "shared/capture.jpg")

    companion object {
        private const val SAF_CHANNEL = "com.legaldesk.sudan/saf"
        private const val REQ_PICK_DOCUMENT = 4101
        private const val REQ_SAVE_DOCUMENT = 4102
    }

    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private var pendingSavePath: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // حذف النسخ المؤقتة غير المشفرة من جلسة سابقة.
        File(cacheDir, "shared").deleteRecursively()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SAF_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "captureImage" -> {
                        if (captureResult != null) {
                            result.error("busy", "Camera already active", null)
                            return@setMethodCallHandler
                        }
                        try {
                            captureFile.parentFile?.mkdirs()
                            val uri = androidx.core.content.FileProvider.getUriForFile(
                                this, "$packageName.files", captureFile)
                            val intent = Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE)
                                .putExtra(android.provider.MediaStore.EXTRA_OUTPUT, uri)
                                .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            captureResult = result
                            startActivityForResult(intent, 7391)
                        } catch (e: Exception) {
                            captureResult = null
                            result.error("camera", e.message, null)
                        }
                    }
                    "pickDocument" -> {
                        if (pendingPickResult != null) {
                            result.error("busy", "Picker already active", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        startActivityForResult(intent, REQ_PICK_DOCUMENT)
                    }

                    "saveExportFile" -> {
                        val fileName = call.argument<String>("fileName") ?: "export.bin"
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val bytes = call.argument<ByteArray>("bytes")
                        val path = call.argument<String>("path")
                        if (bytes == null && path == null) {
                            result.error("invalid_args", "bytes or path is required", null)
                            return@setMethodCallHandler
                        }
                        if (pendingSaveResult != null) {
                            result.error("busy", "Save dialog already active", null)
                            return@setMethodCallHandler
                        }
                        pendingSaveBytes = bytes
                        pendingSavePath = path
                        pendingSaveResult = result
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = mimeType
                            putExtra(Intent.EXTRA_TITLE, fileName)
                        }
                        startActivityForResult(intent, REQ_SAVE_DOCUMENT)
                    }

                    "openOrShare" -> try {
                        val dir = File(cacheDir, "shared").apply { deleteRecursively(); mkdirs() }
                        val file = File(dir, File(call.argument<String>("fileName")!!).name)
                        file.writeBytes(call.argument<ByteArray>("bytes")!!)
                        val mime = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
                        val share = call.argument<Boolean>("share") == true
                        val intent = Intent(if (share) Intent.ACTION_SEND else Intent.ACTION_VIEW)
                        if (share) {
                            intent.type = mime
                            intent.putExtra(Intent.EXTRA_STREAM, uri)
                            intent.clipData = android.content.ClipData.newRawUri("", uri)
                        } else {
                            intent.setDataAndType(uri, mime)
                        }
                        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        startActivity(Intent.createChooser(intent, null))
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("open_failed", e.message, null)
                    }

                    "notificationSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        )
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }

        BiometricChannelHandler(this).register(flutterEngine.dartExecutor.binaryMessenger)

        DeviceChannelHandler(this).register(flutterEngine.dartExecutor.binaryMessenger)

        OcrChannelHandler(this, TesseractBackend()).register(flutterEngine.dartExecutor.binaryMessenger)

        PdfChannelHandler(this).register(flutterEngine.dartExecutor.binaryMessenger)

        AlarmChannelHandler(this).register(flutterEngine.dartExecutor.binaryMessenger)

        // Android 13+ لا يعرض الإشعارات دون طلب الإذن وقت التشغيل
        if (Build.VERSION.SDK_INT >= 33) {
            requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 4103)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)

        if (requestCode == 7391) {
            val bytes = if (resultCode == Activity.RESULT_OK && captureFile.exists())
                captureFile.readBytes() else null
            captureFile.delete() // لا تبقى نسخة غير مشفرة
            captureResult?.success(bytes)
            captureResult = null
            return
        }

        if (requestCode == REQ_PICK_DOCUMENT) {
            val cb = pendingPickResult
            pendingPickResult = null
            if (cb == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                cb.success(null)
                return
            }
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                if (bytes == null) {
                    cb.error("read_failed", "Unable to read selected document", null)
                    return
                }
                val name = resolveDisplayName(uri) ?: "document.bin"
                val mime = contentResolver.getType(uri) ?: "application/octet-stream"
                cb.success(mapOf("name" to name, "mimeType" to mime, "bytes" to bytes))
            } catch (e: Exception) {
                cb.error("read_failed", e.message, null)
            } catch (e: OutOfMemoryError) {
                cb.error("too_large", "الملف أكبر من ذاكرة الجهاز المتاحة", null)
            }
        } else if (requestCode == REQ_SAVE_DOCUMENT) {
            val cb = pendingSaveResult
            val bytes = pendingSaveBytes
            pendingSaveResult = null
            pendingSaveBytes = null
            val path = pendingSavePath
            pendingSavePath = null
            if (cb == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null || (bytes == null && path == null)) {
                cb.success(false)
                return
            }
            // النسخ في خيط منفصل وعلى دفعات حتى لا تُحمّل الملفات الكبيرة في الذاكرة.
            Thread {
                try {
                    val out = contentResolver.openOutputStream(uri)
                        ?: throw java.io.IOException("Unable to open destination")
                    out.use { o ->
                        if (path != null) java.io.File(path).inputStream().use { it.copyTo(o) }
                        else o.write(bytes!!)
                    }
                    runOnUiThread { cb.success(true) }
                } catch (e: Exception) {
                    runOnUiThread { cb.error("write_failed", e.message, null) }
                }
            }.start()
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) return cursor.getString(idx)
                }
            }
        return uri.lastPathSegment
    }
}
