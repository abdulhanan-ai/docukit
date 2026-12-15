package com.docukit.docukit

import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val downloadsChannelName = "com.docukit.docukit/downloads"
    private val intentChannelName = "com.docukit.docukit/intent"
    private val pdfChannelName = "com.docukit.docukit/pdf"

    private var intentChannel: MethodChannel? = null
    private var pendingOpenedFilePath: String? = null

    private val pdfExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var activePdfPath: String? = null
    private var activePfd: ParcelFileDescriptor? = null
    private var activeRenderer: PdfRenderer? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIncomingIntent(intent)
    }

    override fun onDestroy() {
        closeActivePdf()
        pdfExecutor.shutdown()
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val path = extractAndCacheFile(intent)
        if (path != null) {
            if (intentChannel != null) {
                intentChannel?.invokeMethod("onFileOpened", path)
            } else {
                pendingOpenedFilePath = path
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Public Downloads/DocuKit saver
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, downloadsChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "saveToDownloads") {
                    val bytes = call.argument<ByteArray>("bytes")
                    val fileName = call.argument<String>("fileName")
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"

                    if (bytes == null || fileName.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing bytes or fileName", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val savedLocation = saveFileToDownloads(bytes, fileName, mimeType)
                        result.success(savedLocation)
                    } catch (e: Exception) {
                        result.error("SAVE_FAILED", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        // 2. Incoming Open-With intent channel
        intentChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, intentChannelName)
        intentChannel?.setMethodCallHandler { call, result ->
            if (call.method == "getInitialFile") {
                val path = pendingOpenedFilePath
                pendingOpenedFilePath = null
                result.success(path)
            } else {
                result.notImplemented()
            }
        }

        // 3. Native C++ Android PdfRenderer channel (fast, low-RAM, handles 500+ page PDFs)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pdfChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPageCount" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing filePath", null)
                            return@setMethodCallHandler
                        }
                        pdfExecutor.execute {
                            try {
                                val renderer = openOrReusePdf(filePath)
                                val count = renderer.pageCount
                                mainHandler.post { result.success(count) }
                            } catch (e: Exception) {
                                mainHandler.post { result.error("PDF_OPEN_ERROR", e.message, null) }
                            }
                        }
                    }

                    "renderPage" -> {
                        val filePath = call.argument<String>("filePath")
                        val pageIndex = call.argument<Int>("pageIndex") ?: 0
                        val targetWidth = call.argument<Int>("targetWidth") ?: 1080
                        val jpegQuality = call.argument<Int>("quality") ?: 85

                        if (filePath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing filePath", null)
                            return@setMethodCallHandler
                        }
                        pdfExecutor.execute {
                            try {
                                val renderer = openOrReusePdf(filePath)
                                if (pageIndex < 0 || pageIndex >= renderer.pageCount) {
                                    mainHandler.post { result.error("OUT_OF_RANGE", "Invalid page index", null) }
                                    return@execute
                                }
                                val page = renderer.openPage(pageIndex)
                                val safeW = targetWidth.coerceIn(180, 1600)
                                val aspect = page.height.toFloat() / page.width.coerceAtLeast(1).toFloat()
                                val safeH = (safeW * aspect).toInt().coerceIn(180, 2600)

                                val bitmap = Bitmap.createBitmap(safeW, safeH, Bitmap.Config.ARGB_8888)
                                val canvas = Canvas(bitmap)
                                canvas.drawColor(Color.WHITE)
                                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                page.close()

                                val baos = ByteArrayOutputStream()
                                bitmap.compress(Bitmap.CompressFormat.JPEG, jpegQuality, baos)
                                bitmap.recycle()
                                val outBytes = baos.toByteArray()

                                mainHandler.post { result.success(outBytes) }
                            } catch (e: Exception) {
                                mainHandler.post { result.error("PDF_RENDER_ERROR", e.message, null) }
                            }
                        }
                    }

                    "closePdf" -> {
                        pdfExecutor.execute {
                            closeActivePdf()
                            mainHandler.post { result.success(true) }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun openOrReusePdf(filePath: String): PdfRenderer {
        if (activePdfPath == filePath && activeRenderer != null) {
            return activeRenderer!!
        }
        closeActivePdf()
        val file = File(filePath)
        val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        val renderer = PdfRenderer(pfd)
        activePdfPath = filePath
        activePfd = pfd
        activeRenderer = renderer
        return renderer
    }

    private fun closeActivePdf() {
        try {
            activeRenderer?.close()
        } catch (_: Exception) {}
        try {
            activePfd?.close()
        } catch (_: Exception) {}
        activeRenderer = null
        activePfd = null
        activePdfPath = null
    }

    private fun handleIncomingIntent(intent: Intent?) {
        val path = extractAndCacheFile(intent)
        if (path != null) {
            pendingOpenedFilePath = path
        }
    }

    private fun extractAndCacheFile(intent: Intent?): String? {
        if (intent == null) return null
        val uri: Uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                }
            }
            else -> null
        } ?: return null

        return try {
            val fileName = resolveFileName(uri, intent.type)
            val docsCacheDir = File(applicationContext.cacheDir, "opened_docs")
            if (!docsCacheDir.exists()) docsCacheDir.mkdirs()
            val outFile = File(docsCacheDir, fileName)
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            outFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveFileName(uri: Uri, mimeType: String?): String {
        var name: String? = null
        if (uri.scheme == "content") {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) name = cursor.getString(idx)
                }
            }
        }
        if (name.isNullOrBlank()) {
            name = uri.lastPathSegment?.substringAfterLast('/')
        }
        val clean = (name ?: "Document_${System.currentTimeMillis()}").replace(Regex("[^\\w.\\- ]"), "_")
        if (!clean.contains('.')) {
            val ext = when {
                mimeType?.contains("pdf") == true -> ".pdf"
                mimeType?.contains("wordprocessingml") == true -> ".docx"
                mimeType?.contains("presentationml") == true -> ".pptx"
                else -> ".pdf"
            }
            return "$clean$ext"
        }
        return clean
    }

    private fun saveFileToDownloads(bytes: ByteArray, fileName: String, mimeType: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/DocuKit")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Failed to create MediaStore entry")

            resolver.openOutputStream(uri)?.use { out ->
                out.write(bytes)
                out.flush()
            } ?: throw IllegalStateException("Failed to open output stream")

            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "Downloads/DocuKit/$fileName"
        } else {
            val downloadsDir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "DocuKit"
            )
            if (!downloadsDir.exists()) downloadsDir.mkdirs()
            val outFile = File(downloadsDir, fileName)
            FileOutputStream(outFile).use { out ->
                out.write(bytes)
                out.flush()
            }
            return outFile.absolutePath
        }
    }
}
