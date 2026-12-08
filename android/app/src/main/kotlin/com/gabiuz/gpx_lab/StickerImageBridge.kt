package com.gabiuz.gpx_lab

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

class StickerImageBridge(private val activity: FlutterFragmentActivity) {
    companion object {
        const val CHANNEL_NAME = "com.gabiuz.gpx_lab/sticker_image"
        private const val MAX_PNG_BYTES = 25 * 1024 * 1024 // 25 MB
        private const val CLIPBOARD_SUBDIR = "sticker_clipboard"
        private const val ALBUM_NAME = "GPX Lab"
        private const val FILE_PROVIDER_SUFFIX = ".sticker_fileprovider"
        private const val FALLBACK_FILE_NAME = "gpx_lab_sticker.png"
    }

    private class PendingLegacySave(
        val fileName: String,
        val pngBytes: ByteArray,
        val result: MethodChannel.Result,
    )

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var pendingLegacySave: PendingLegacySave? = null
    private lateinit var storagePermissionLauncher: ActivityResultLauncher<String>

    fun registerActivityResultLauncher() {
        storagePermissionLauncher = activity.registerForActivityResult(
            ActivityResultContracts.RequestPermission()
        ) { granted ->
            val pending = pendingLegacySave
            pendingLegacySave = null
            if (pending != null) {
                if (granted) {
                    launchLegacyGalleryWrite(pending.fileName, pending.pngBytes, pending.result)
                } else {
                    pending.result.success("permission_denied")
                }
            }
        }
    }

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL_NAME).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveImageToGallery" -> handleSaveImageToGallery(call, result)
                "copyImageToClipboard" -> handleCopyImageToClipboard(call, result)
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        val pending = pendingLegacySave
        pendingLegacySave = null
        pending?.result?.success("permission_denied")
        scope.cancel()
    }

    private fun handleSaveImageToGallery(call: MethodCall, result: MethodChannel.Result) {
        val pngBytes = validatePngBytes(call, result) ?: return
        val safeName = sanitizeFileName(call.argument<String>("fileName"))

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            scope.launch {
                try {
                    withContext(Dispatchers.IO) {
                        writeMediaStoreImage(safeName, pngBytes)
                    }
                    result.success("saved")
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    result.error(
                        "GALLERY_SAVE_ERROR",
                        e.message ?: "Failed to save sticker image to gallery.",
                        null,
                    )
                }
            }
            return
        }

        val hasPermission = ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.WRITE_EXTERNAL_STORAGE,
        ) == PackageManager.PERMISSION_GRANTED

        if (hasPermission) {
            launchLegacyGalleryWrite(safeName, pngBytes, result)
            return
        }

        if (pendingLegacySave != null) {
            result.error(
                "PERMISSION_IN_PROGRESS",
                "A storage permission request is already in progress.",
                null,
            )
            return
        }
        if (!::storagePermissionLauncher.isInitialized) {
            result.error(
                "BRIDGE_NOT_INITIALIZED",
                "Storage permission launcher is not registered.",
                null,
            )
            return
        }

        pendingLegacySave = PendingLegacySave(safeName, pngBytes, result)
        storagePermissionLauncher.launch(Manifest.permission.WRITE_EXTERNAL_STORAGE)
    }

    private fun launchLegacyGalleryWrite(
        safeName: String,
        pngBytes: ByteArray,
        result: MethodChannel.Result,
    ) {
        scope.launch {
            try {
                val savedPath = withContext(Dispatchers.IO) {
                    writeLegacyGalleryFile(safeName, pngBytes)
                }
                MediaScannerConnection.scanFile(
                    activity.applicationContext,
                    arrayOf(savedPath),
                    arrayOf("image/png"),
                    null,
                )
                result.success("saved")
            } catch (e: CancellationException) {
                throw e
            } catch (e: SecurityException) {
                result.success("permission_denied")
            } catch (e: Exception) {
                result.error(
                    "GALLERY_SAVE_ERROR",
                    e.message ?: "Failed to save sticker image to gallery.",
                    null,
                )
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun writeMediaStoreImage(safeName: String, pngBytes: ByteArray) {
        val resolver = activity.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, safeName)
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            put(
                MediaStore.Images.Media.RELATIVE_PATH,
                "${Environment.DIRECTORY_PICTURES}/$ALBUM_NAME",
            )
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }

        val collection = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val insertedUri = resolver.insert(collection, values)
            ?: throw IOException("Failed to create MediaStore image record.")

        var committed = false
        try {
            val stream = resolver.openOutputStream(insertedUri)
                ?: throw IOException("Failed to open MediaStore output stream.")
            stream.use { out ->
                out.write(pngBytes)
                out.flush()
            }

            val publishValues = ContentValues().apply {
                put(MediaStore.Images.Media.IS_PENDING, 0)
            }
            val updated = resolver.update(insertedUri, publishValues, null, null)
            if (updated <= 0) {
                throw IOException("Failed to finalize MediaStore image record.")
            }
            committed = true
        } catch (t: Throwable) {
            if (!committed) {
                try {
                    resolver.delete(insertedUri, null, null)
                } catch (_: Exception) {
                    // Best-effort cleanup of failed IS_PENDING MediaStore entry.
                }
            }
            throw t
        }
    }

    @Suppress("DEPRECATION")
    private fun writeLegacyGalleryFile(safeName: String, pngBytes: ByteArray): String {
        val picturesDir = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_PICTURES,
        )
        val albumDir = File(picturesDir, ALBUM_NAME)
        if (!albumDir.exists() && !albumDir.mkdirs() && !albumDir.isDirectory) {
            throw IOException("Unable to create Pictures/$ALBUM_NAME directory.")
        }

        val targetFile = resolveUniqueFile(albumDir, safeName)
        val albumCanonical = albumDir.canonicalPath
        if (!targetFile.canonicalPath.startsWith("$albumCanonical${File.separator}")) {
            throw IOException("Invalid target file path.")
        }

        var written = false
        try {
            FileOutputStream(targetFile).use { out ->
                out.write(pngBytes)
                out.flush()
            }
            written = true
        } catch (t: Throwable) {
            if (!written && targetFile.exists()) {
                targetFile.delete()
            }
            throw t
        }

        return targetFile.absolutePath
    }

    private fun resolveUniqueFile(directory: File, safeName: String): File {
        val candidate = File(directory, safeName)
        if (!candidate.exists()) {
            return candidate
        }
        val stem = safeName.removeSuffix(".png")
        for (index in 1..999) {
            val numbered = File(directory, "${stem}_$index.png")
            if (!numbered.exists()) {
                return numbered
            }
        }
        return File(directory, "${stem}_${System.currentTimeMillis()}.png")
    }

    private fun handleCopyImageToClipboard(call: MethodCall, result: MethodChannel.Result) {
        val pngBytes = validatePngBytes(call, result) ?: return
        val safeName = sanitizeFileName(call.argument<String>("fileName"))

        scope.launch {
            try {
                val uri = withContext(Dispatchers.IO) {
                    val clipboardDir = File(activity.cacheDir, CLIPBOARD_SUBDIR)
                    if (!clipboardDir.exists() &&
                        !clipboardDir.mkdirs() &&
                        !clipboardDir.isDirectory
                    ) {
                        throw IOException("Unable to create sticker clipboard cache directory.")
                    }

                    clipboardDir.listFiles()?.forEach { child ->
                        if (child.isFile) {
                            child.delete()
                        } else if (child.isDirectory) {
                            child.deleteRecursively()
                        }
                    }

                    val cacheFile = File(clipboardDir, safeName)
                    val dirCanonical = clipboardDir.canonicalPath
                    if (!cacheFile.canonicalPath.startsWith("$dirCanonical${File.separator}")) {
                        throw IOException("Invalid clipboard cache file path.")
                    }

                    var written = false
                    try {
                        FileOutputStream(cacheFile).use { out ->
                            out.write(pngBytes)
                            out.flush()
                        }
                        written = true
                    } catch (t: Throwable) {
                        if (!written && cacheFile.exists()) {
                            cacheFile.delete()
                        }
                        throw t
                    }

                    val authority = "${activity.packageName}$FILE_PROVIDER_SUFFIX"
                    FileProvider.getUriForFile(activity, authority, cacheFile)
                }

                val clipboard = activity.getSystemService(Context.CLIPBOARD_SERVICE)
                    as? ClipboardManager
                if (clipboard == null) {
                    result.error(
                        "CLIPBOARD_UNAVAILABLE",
                        "Android ClipboardManager is unavailable.",
                        null,
                    )
                    return@launch
                }

                val clip = ClipData.newUri(
                    activity.contentResolver,
                    "GPX Lab Activity Sticker",
                    uri,
                )
                clipboard.setPrimaryClip(clip)
                result.success(true)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                result.error(
                    "CLIPBOARD_COPY_ERROR",
                    e.message ?: "Failed to copy sticker image to clipboard.",
                    null,
                )
            }
        }
    }

    private fun validatePngBytes(call: MethodCall, result: MethodChannel.Result): ByteArray? {
        val pngBytes = call.argument<ByteArray>("pngBytes")
        if (pngBytes == null || pngBytes.isEmpty()) {
            result.error("INVALID_ARGS", "pngBytes must be a non-empty byte array.", null)
            return null
        }
        if (pngBytes.size > MAX_PNG_BYTES) {
            result.error(
                "IMAGE_TOO_LARGE",
                "Sticker PNG exceeds the 25 MB size limit.",
                null,
            )
            return null
        }
        return pngBytes
    }

    private fun sanitizeFileName(rawName: String?): String {
        var segment = (rawName ?: "")
            .split('/', '\\')
            .lastOrNull()
            .orEmpty()
        segment = segment.replace(Regex("[\\u0000-\\u001F\\u007F]"), "")
        while (segment.contains("..")) {
            segment = segment.replace("..", "")
        }
        segment = segment.replace(Regex("[^A-Za-z0-9._ -]"), "_")
        segment = segment.replace(Regex("^[. ]+|[. ]+$"), "")
        if (segment.isEmpty()) {
            return FALLBACK_FILE_NAME
        }
        if (segment.lowercase().endsWith(".png")) {
            val stem = segment
                .substring(0, segment.length - 4)
                .replace(Regex("^[. ]+|[. ]+$"), "")
            return if (stem.isEmpty()) FALLBACK_FILE_NAME else "$stem.png"
        }
        return "$segment.png"
    }
}
