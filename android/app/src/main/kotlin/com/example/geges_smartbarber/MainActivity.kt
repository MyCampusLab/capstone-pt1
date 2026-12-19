package com.example.geges_smartbarber

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val MEDIA_CHANNEL = "com.geges.smartbarber/media_store"
        private const val MAX_PNG_BYTES = 5 * 1024 * 1024
        private const val MAX_FILENAME_BASE_LENGTH = 80
        private const val GALLERY_SUBFOLDER = "GegesSmartBarber"
        private val PNG_MAGIC = byteArrayOf(
            0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        )
    }

    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "savePngToGallery") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                val rawName = call.argument<String>("fileName")
                if (bytes == null || bytes.isEmpty()) {
                    result.error("invalid_bytes", "Image bytes cannot be empty.", null)
                    return@setMethodCallHandler
                }
                if (bytes.size > MAX_PNG_BYTES) {
                    result.error("file_too_large", "Image exceeds 5 MB limit.", null)
                    return@setMethodCallHandler
                }
                if (!hasPngHeader(bytes)) {
                    result.error("invalid_bytes", "Payload is not a valid PNG image.", null)
                    return@setMethodCallHandler
                }
                val fileName = sanitizePngFileName(rawName)
                val appContext = applicationContext
                ioExecutor.execute {
                    try {
                        val savedLocation = savePngBytes(appContext, bytes, fileName)
                        runOnUiThread { result.success(savedLocation) }
                    } catch (e: SecurityException) {
                        runOnUiThread {
                            result.error("permission_denied", e.message ?: "Storage permission denied.", null)
                        }
                    } catch (e: Exception) {
                        runOnUiThread {
                            result.error("save_failed", e.message ?: "Failed to save image.", null)
                        }
                    }
                }
            }
    }

    private fun hasPngHeader(bytes: ByteArray): Boolean {
        if (bytes.size < PNG_MAGIC.size) return false
        for (i in PNG_MAGIC.indices) {
            if (bytes[i] != PNG_MAGIC[i]) return false
        }
        return true
    }

    private fun sanitizePngFileName(raw: String?): String {
        val cleaned = (raw ?: "")
            .trim()
            .replace(Regex("[^A-Za-z0-9._-]"), "_")
            .trimStart('.')
        if (cleaned.isEmpty()) return "qris_payment.png"
        val base = if (cleaned.endsWith(".png", ignoreCase = true)) {
            cleaned.substring(0, cleaned.length - 4)
        } else {
            cleaned
        }
        val clamped = base.trimEnd('.').take(MAX_FILENAME_BASE_LENGTH).ifEmpty { "qris_payment" }
        return "$clamped.png"
    }

    private fun savePngBytes(
        appContext: android.content.Context,
        bytes: ByteArray,
        fileName: String,
    ): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = appContext.contentResolver
            val relativePath = "${Environment.DIRECTORY_PICTURES}/$GALLERY_SUBFOLDER"
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, relativePath)
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore returned null URI.")
            try {
                resolver.openOutputStream(uri)?.use { output ->
                    output.write(bytes)
                    output.flush()
                } ?: throw IllegalStateException("Unable to open MediaStore output stream.")

                val ready = ContentValues().apply {
                    put(MediaStore.Images.Media.IS_PENDING, 0)
                }
                val updatedRows = resolver.update(uri, ready, null, null)
                if (updatedRows <= 0) {
                    throw IllegalStateException("Failed to finalize MediaStore entry.")
                }
                val actualName = resolver.query(
                    uri,
                    arrayOf(MediaStore.Images.Media.DISPLAY_NAME),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                } ?: fileName
                return "$relativePath/$actualName"
            } catch (e: Exception) {
                runCatching { resolver.delete(uri, null, null) }
                throw e
            }
        }

        val granted = ContextCompat.checkSelfPermission(
            appContext,
            Manifest.permission.WRITE_EXTERNAL_STORAGE,
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            throw SecurityException("WRITE_EXTERNAL_STORAGE permission required on Android 9 and below.")
        }

        @Suppress("DEPRECATION")
        val picturesRoot = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
        val targetDir = File(picturesRoot, GALLERY_SUBFOLDER)
        if (!targetDir.exists() && !targetDir.mkdirs()) {
            throw IllegalStateException("Unable to create target directory.")
        }
        val targetFile = File(targetDir, fileName)
        try {
            FileOutputStream(targetFile).use { output ->
                output.write(bytes)
                output.flush()
            }
        } catch (e: Exception) {
            runCatching { if (targetFile.exists()) targetFile.delete() }
            throw e
        }
        MediaScannerConnection.scanFile(
            appContext,
            arrayOf(targetFile.absolutePath),
            arrayOf("image/png"),
            null,
        )
        return "${Environment.DIRECTORY_PICTURES}/$GALLERY_SUBFOLDER/$fileName"
    }
}
