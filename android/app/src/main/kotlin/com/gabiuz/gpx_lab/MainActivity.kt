package com.gabiuz.gpx_lab

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import kotlin.coroutines.coroutineContext

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.gabiuz.gpx_lab/incoming_files"
        private const val EVENT_CHANNEL = "com.gabiuz.gpx_lab/incoming_files_events"
        private const val MAX_INCOMING_FILES = 20
        private const val MAX_INCOMING_FILE_BYTES = 50 * 1024 * 1024 // 50 MB
        private const val MAX_BATCH_BYTES = 100 * 1024 * 1024 // 100 MB
        private const val INCOMING_READ_TIMEOUT_MS = 15_000L
        private val SUPPORTED_EXTENSIONS = setOf("gpx", "tcx", "fit", "kml")
    }

    private val incomingScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var initialBatchDeferred: CompletableDeferred<Map<String, Any>?>? = null
    private var eventSink: EventChannel.EventSink? = null
    private val healthConnectBridge by lazy { HealthConnectBridge(this) }
    private val stickerImageBridge by lazy { StickerImageBridge(this) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        healthConnectBridge.registerActivityResultLauncher()
        stickerImageBridge.registerActivityResultLauncher()
        enqueueInitialIntent(intent)
    }

    override fun onDestroy() {
        incomingScope.cancel()
        healthConnectBridge.dispose()
        stickerImageBridge.dispose()
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val uris = collectUris(intent)
        if (uris.isEmpty()) return
        if (eventSink != null) {
            incomingScope.launch {
                val batch = try {
                    withTimeoutOrNull(INCOMING_READ_TIMEOUT_MS) {
                        withContext(Dispatchers.IO) { extractBatchFromUris(uris) }
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    null
                } ?: return@launch
                val sink = eventSink
                if (sink != null) {
                    sink.success(batch)
                } else {
                    stashPendingBatch(batch)
                }
            }
        } else {
            enqueueInitialIntent(intent)
        }
    }

    private fun enqueueInitialIntent(intent: Intent?) {
        if (intent == null) return
        val uris = collectUris(intent)
        if (uris.isEmpty()) return
        val previousDeferred = initialBatchDeferred
        val deferred = CompletableDeferred<Map<String, Any>?>()
        initialBatchDeferred = deferred
        incomingScope.launch {
            val previousBatch = try {
                previousDeferred?.await()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
            val batch = try {
                withTimeoutOrNull(INCOMING_READ_TIMEOUT_MS) {
                    withContext(Dispatchers.IO) { extractBatchFromUris(uris) }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
            deferred.complete(mergeBatches(previousBatch, batch))
        }
    }

    private fun stashPendingBatch(batch: Map<String, Any>) {
        val previousDeferred = initialBatchDeferred
        val deferred = CompletableDeferred<Map<String, Any>?>()
        initialBatchDeferred = deferred
        incomingScope.launch {
            val previousBatch = try {
                previousDeferred?.await()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
            deferred.complete(mergeBatches(previousBatch, batch))
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "getInitialIncomingSources") {
                val deferred = initialBatchDeferred
                initialBatchDeferred = null
                if (deferred == null) {
                    result.success(null)
                } else {
                    incomingScope.launch {
                        val payload = withTimeoutOrNull(INCOMING_READ_TIMEOUT_MS) {
                            deferred.await()
                        }
                        result.success(payload)
                    }
                }
            } else {
                result.notImplemented()
            }
        }

        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            }
        )

        healthConnectBridge.attach(messenger)
        stickerImageBridge.attach(messenger)
    }

    private fun isBlockedPrivateFileUri(uri: Uri): Boolean {
        if (!uri.scheme.equals("file", ignoreCase = true)) return false
        val path = uri.path ?: return true
        if (path.isBlank()) return true
        return try {
            val targetCanonical = File(path).canonicalPath
            val privateDirs = buildList<File> {
                applicationInfo?.dataDir?.takeIf { it.isNotBlank() }?.let { add(File(it)) }
                filesDir?.let { add(it) }
                cacheDir?.let { add(it) }
                codeCacheDir?.let { add(it) }
                noBackupFilesDir?.let { add(it) }
                externalCacheDir?.let { add(it) }
                getExternalFilesDir(null)?.let { add(it) }
                externalCacheDirs?.filterNotNull()?.forEach { add(it) }
                getExternalFilesDirs(null)?.filterNotNull()?.forEach { add(it) }
            }
            privateDirs.any { dir ->
                val dirCanonical = dir.canonicalPath
                targetCanonical == dirCanonical ||
                    targetCanonical.startsWith("$dirCanonical${File.separator}")
            }
        } catch (_: IOException) {
            true
        } catch (_: SecurityException) {
            true
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun mergeBatches(
        existing: Map<String, Any>?,
        incoming: Map<String, Any>?
    ): Map<String, Any>? {
        if (existing == null) return incoming
        if (incoming == null) return existing

        val mergedFiles = mutableListOf<Map<String, Any>>()
        val mergedErrors = mutableListOf<String>()
        var totalBatchBytes = 0L

        fun appendBatch(batch: Map<String, Any>) {
            val batchErrors = batch["errors"] as? List<String> ?: emptyList()
            mergedErrors.addAll(batchErrors)
            val batchFiles = batch["files"] as? List<Map<String, Any>> ?: emptyList()
            for (file in batchFiles) {
                val fileName = file["fileName"] as? String ?: "shared_activity"
                val bytes = file["bytes"] as? ByteArray ?: continue
                if (mergedFiles.size >= MAX_INCOMING_FILES) {
                    mergedErrors.add(
                        "Too many shared files. GPX Lab supports up to $MAX_INCOMING_FILES files at once."
                    )
                    break
                }
                if (totalBatchBytes + bytes.size > MAX_BATCH_BYTES) {
                    mergedErrors.add(
                        "Shared file \"$fileName\" exceeds the 100 MB total batch size limit."
                    )
                    continue
                }
                totalBatchBytes += bytes.size
                mergedFiles.add(file)
            }
        }

        appendBatch(existing)
        appendBatch(incoming)

        if (mergedFiles.isEmpty() && mergedErrors.isEmpty()) return null
        return mapOf(
            "files" to mergedFiles,
            "errors" to mergedErrors
        )
    }

    private suspend fun extractBatchFromUris(uris: List<Uri>): Map<String, Any>? {
        if (uris.isEmpty()) return null
        if (uris.size > MAX_INCOMING_FILES) {
            return mapOf(
                "files" to emptyList<Map<String, Any>>(),
                "errors" to listOf(
                    "Too many shared files (${uris.size}). GPX Lab supports up to $MAX_INCOMING_FILES files at once."
                )
            )
        }

        val files = mutableListOf<Map<String, Any>>()
        val errors = mutableListOf<String>()
        var totalBatchBytes = 0L

        for (uri in uris) {
            coroutineContext.ensureActive()
            var fileName = uri.lastPathSegment?.substringAfterLast('/')?.takeIf { it.isNotBlank() }
                ?: "shared_activity"
            try {
                if (isBlockedPrivateFileUri(uri)) {
                    errors.add("Shared file \"$fileName\" cannot be read from a restricted location.")
                    continue
                }
                val meta = resolveFileMeta(uri)
                fileName = meta.fileName
                val ext = fileName.substringAfterLast('.', "").lowercase()
                if (ext.isNotEmpty() && ext !in SUPPORTED_EXTENSIONS) {
                    errors.add(
                        "Unsupported file type \"$fileName\". GPX Lab only supports .gpx, .tcx, .fit, and .kml files."
                    )
                    continue
                }
                if (meta.sizeBytes != null && meta.sizeBytes > MAX_INCOMING_FILE_BYTES) {
                    errors.add("Shared file \"$fileName\" exceeds the 50 MB size limit.")
                    continue
                }
                if (meta.sizeBytes != null && totalBatchBytes + meta.sizeBytes > MAX_BATCH_BYTES) {
                    errors.add("Shared file \"$fileName\" exceeds the 100 MB total batch size limit.")
                    continue
                }
                val remainingBatchBytes = MAX_BATCH_BYTES - totalBatchBytes
                if (remainingBatchBytes <= 0L) {
                    errors.add("Shared file \"$fileName\" exceeds the 100 MB total batch size limit.")
                    continue
                }
                val maxForFile = minOf(MAX_INCOMING_FILE_BYTES.toLong(), remainingBatchBytes).toInt()

                val stream = contentResolver.openInputStream(uri)
                if (stream == null) {
                    errors.add("Unable to read shared file \"$fileName\".")
                    continue
                }
                val bytes = stream.use { readBytesBounded(it, maxForFile) }
                if (bytes == null) {
                    val reason = if (maxForFile < MAX_INCOMING_FILE_BYTES) {
                        "Shared file \"$fileName\" exceeds the 100 MB total batch size limit."
                    } else {
                        "Shared file \"$fileName\" exceeds the 50 MB size limit."
                    }
                    errors.add(reason)
                } else {
                    totalBatchBytes += bytes.size
                    files.add(
                        mapOf(
                            "fileName" to fileName,
                            "bytes" to bytes
                        )
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                errors.add("Unable to read shared file \"$fileName\".")
            }
        }

        if (files.isEmpty() && errors.isEmpty()) return null
        return mapOf(
            "files" to files,
            "errors" to errors
        )
    }

    private suspend fun readBytesBounded(input: InputStream, maxBytes: Int): ByteArray? {
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(16 * 1024)
        var total = 0
        while (true) {
            coroutineContext.ensureActive()
            val read = input.read(buffer)
            if (read == -1) break
            total += read
            if (total > maxBytes) return null
            output.write(buffer, 0, read)
        }
        return output.toByteArray()
    }

    private fun collectUris(intent: Intent): List<Uri> {
        val uris = linkedSetOf<Uri>()
        when (intent.action) {
            Intent.ACTION_VIEW -> {
                intent.data?.let { uris.add(it) }
            }
            Intent.ACTION_SEND -> {
                val streamUri = getParcelableUri(intent, Intent.EXTRA_STREAM)
                if (streamUri != null) uris.add(streamUri)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val streamUris = getParcelableUriList(intent, Intent.EXTRA_STREAM)
                uris.addAll(streamUris)
            }
        }

        val clipData = intent.clipData
        if (uris.isEmpty() && clipData != null) {
            for (i in 0 until clipData.itemCount) {
                clipData.getItemAt(i).uri?.let { uris.add(it) }
            }
        }
        return uris.toList()
    }

    private fun getParcelableUri(intent: Intent, key: String): Uri? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(key, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(key)
        }
    }

    private fun getParcelableUriList(intent: Intent, key: String): List<Uri> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(key, Uri::class.java) ?: emptyList()
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableArrayListExtra<Uri>(key) ?: emptyList()
        }
    }

    private data class IncomingFileMeta(val fileName: String, val sizeBytes: Long?)

    private fun resolveFileMeta(uri: Uri): IncomingFileMeta {
        var resolvedName: String? = null
        var resolvedSize: Long? = null
        if (uri.scheme == "content") {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx >= 0) {
                        val name = cursor.getString(nameIdx)
                        if (!name.isNullOrBlank()) resolvedName = name
                    }
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        val size = cursor.getLong(sizeIdx)
                        if (size >= 0L) resolvedSize = size
                    }
                }
            }
        }
        val finalName = resolvedName
            ?: uri.lastPathSegment?.substringAfterLast('/')?.takeIf { it.isNotBlank() }
            ?: "shared_activity"
        return IncomingFileMeta(finalName, resolvedSize)
    }
}
