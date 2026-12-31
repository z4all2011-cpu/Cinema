package com.cinemaparty.cinema_party_app

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.github.se_bastiaan.torrentstream.StreamStatus
import com.github.se_bastiaan.torrentstream.Torrent
import com.github.se_bastiaan.torrentstream.TorrentOptions
import com.github.se_bastiaan.torrentstream.TorrentStream
import com.github.se_bastiaan.torrentstream.listeners.TorrentListener
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.File
import java.io.IOException
import java.io.InputStreamReader
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.Collections
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

/**
 * جسر أصلي لتشغيل بث التورنت عبر TorrentStream-Android وتمريره لمشغل media_kit
 * مع عزل الجلسات لمنع تداخل التبديل السريع بين الحلقات أو المسلسلات.
 */
class TorrentBridge(private val context: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    TorrentListener {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val controlExecutor = Executors.newSingleThreadScheduledExecutor()
    private val sessionCounter = AtomicLong(0)

    private var eventSink: EventChannel.EventSink? = null
    private var torrentStream: TorrentStream? = null
    private var httpServer: LocalTorrentHttpServer? = null
    private var requestedFileIdx: Int? = null
    private var readySent = false

    @Volatile
    private var activeSessionId: Long = 0L

    @Volatile
    private var pendingStartTask: ScheduledFuture<*>? = null

    init {
        // تنظيف تلقائي لملفات الكاش المتبقية من جلسات سابقة (مثل إغلاق مفاجئ أو كراش) عند بدء التطبيق
        controlExecutor.execute {
            if (activeSessionId == 0L) {
                cleanupOldSessionDirs("")
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startStream" -> {
                val uri = call.argument<String>("uri")
                val fileIdx = call.argument<Int>("fileIdx")
                if (uri.isNullOrBlank()) {
                    result.error("INVALID_URI", "Torrent URI is required", null)
                    return
                }
                startStream(uri, fileIdx)
                result.success(true)
            }
            "stopStream" -> {
                stopStream()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun buildOptions(saveDir: File): TorrentOptions {
        return TorrentOptions.Builder()
            .saveLocation(saveDir)
            .removeFilesAfterStop(false) // ندير الحذف يدوياً لكل مجلد جلسة لمنع تضارب الحذف مع الحلقة الجديدة
            .autoDownload(false)
            .prepareSize(8L * 1024L * 1024L)
            .build()
    }

    private fun cleanupOldSessionDirs(currentDirName: String) {
        try {
            val root = File(context.cacheDir, "torrents")
            root.listFiles()?.forEach { f ->
                if (f.name != currentDirName) {
                    f.deleteRecursively()
                }
            }
        } catch (_: Throwable) {
        }
    }

    private fun startStream(uri: String, fileIdx: Int?) {
        val mySession = sessionCounter.incrementAndGet()
        activeSessionId = mySession
        requestedFileIdx = fileIdx
        readySent = false
        pendingStartTask?.cancel(false)
        emitEvent(mapOf("event" to "preparing"))

        controlExecutor.execute {
            if (activeSessionId != mySession) return@execute
            try {
                stopInternal(clearSession = false)
                // مهلة قصيرة غير حاجبة ليُنهي libtorrent إزالة التورنت السابق قبل بدء الجديد
                pendingStartTask = controlExecutor.schedule({
                    prepareAndStartSession(mySession, uri)
                }, 350L, TimeUnit.MILLISECONDS)
            } catch (t: Throwable) {
                if (activeSessionId == mySession) {
                    emitEvent(
                        mapOf(
                            "event" to "error",
                            "message" to (t.message ?: "تعذر بدء محرك التورنت")
                        )
                    )
                }
            }
        }
    }

    private fun prepareAndStartSession(mySession: Long, uri: String) {
        if (activeSessionId != mySession) return
        try {
            val sessionFolderName = "s_$mySession"
            val saveDir = File(context.cacheDir, "torrents/$sessionFolderName").apply { mkdirs() }
            cleanupOldSessionDirs(sessionFolderName)

            val options = buildOptions(saveDir)
            var isFreshInit = false
            val instance = torrentStream ?: try {
                TorrentStream.getInstance()
            } catch (_: Throwable) {
                isFreshInit = true
                TorrentStream.init(options)
            }
            torrentStream = instance

            waitForSessionManagerAndStart(mySession, uri, instance, options, isFreshInit, waitedMs = 0)
        } catch (t: Throwable) {
            if (activeSessionId == mySession) {
                emitEvent(
                    mapOf(
                        "event" to "error",
                        "message" to (t.message ?: "تعذر بدء محرك التورنت")
                    )
                )
            }
        }
    }

    private fun waitForSessionManagerAndStart(
        mySession: Long,
        uri: String,
        instance: TorrentStream,
        options: TorrentOptions,
        isFreshInit: Boolean,
        waitedMs: Int
    ) {
        if (activeSessionId != mySession) return
        if (instance.sessionManager == null && waitedMs < 5000) {
            pendingStartTask = controlExecutor.schedule({
                waitForSessionManagerAndStart(mySession, uri, instance, options, isFreshInit, waitedMs + 50)
            }, 50L, TimeUnit.MILLISECONDS)
            return
        }

        if (instance.sessionManager != null) {
            instance.setOptions(options)
            val activeInstance = torrentStream ?: instance
            activeInstance.removeListener(this)
            activeInstance.addListener(this)
            activeInstance.startStream(uri)
        } else if (!isFreshInit) {
            // إذا كان مثيلاً قديماً وتعطل SessionManager داخله نعيد التهيئة بـ options الجديدة
            val reinit = TorrentStream.init(options)
            torrentStream = reinit
            waitForSessionManagerAndStart(mySession, uri, reinit, options, isFreshInit = true, waitedMs = 0)
        } else {
            emitEvent(
                mapOf(
                    "event" to "error",
                    "message" to "انتهت مهلة تهيئة محرك التورنت"
                )
            )
        }
    }

    fun stopStream() {
        sessionCounter.incrementAndGet()
        activeSessionId = -1L
        pendingStartTask?.cancel(false)
        controlExecutor.execute {
            stopInternal(clearSession = true)
        }
    }

    fun dispose() {
        sessionCounter.incrementAndGet()
        activeSessionId = -1L
        pendingStartTask?.cancel(false)
        controlExecutor.execute {
            stopInternal(clearSession = true)
        }
        controlExecutor.shutdown()
    }

    private fun stopInternal(clearSession: Boolean) {
        try {
            httpServer?.stop()
        } catch (_: Throwable) {
        }
        httpServer = null
        try {
            torrentStream?.removeListener(this)
            if (torrentStream?.isStreaming == true) {
                torrentStream?.stopStream()
            }
        } catch (_: Throwable) {
        }
        readySent = false
        if (clearSession) {
            cleanupOldSessionDirs("")
        }
    }

    override fun onStreamPrepared(torrent: Torrent) {
        if (activeSessionId <= 0L) return
        try {
            val idx = requestedFileIdx
            if (idx != null && idx >= 0) {
                torrent.setSelectedFileIndex(idx)
            }
            torrent.startDownload()
        } catch (t: Throwable) {
            emitEvent(mapOf("event" to "error", "message" to (t.message ?: "خطأ في تجهيز التورنت")))
        }
    }

    override fun onStreamStarted(torrent: Torrent) {
        if (activeSessionId <= 0L) return
        emitEvent(mapOf("event" to "started"))
    }

    override fun onStreamReady(torrent: Torrent) {
        if (activeSessionId <= 0L || readySent) return
        try {
            readySent = true
            val fileSize = resolveFileSize(torrent)
            val fileName = torrent.videoFile?.name ?: "video.mp4"
            httpServer?.stop()
            val server = LocalTorrentHttpServer(torrent, fileSize, fileName)
            server.start()
            httpServer = server
            emitEvent(
                mapOf(
                    "event" to "ready",
                    "url" to "http://127.0.0.1:${server.port}/video/${server.sessionToken}",
                    "fileName" to fileName
                )
            )
        } catch (t: Throwable) {
            readySent = false
            emitEvent(mapOf("event" to "error", "message" to (t.message ?: "تعذر تشغيل خادم البث المحلي")))
        }
    }

    override fun onStreamProgress(torrent: Torrent, status: StreamStatus) {
        if (activeSessionId <= 0L) return
        emitEvent(
            mapOf(
                "event" to "progress",
                "progress" to status.progress.toDouble(),
                "bufferProgress" to status.bufferProgress,
                "seeds" to status.seeds,
                "downloadSpeed" to status.downloadSpeed
            )
        )
    }

    override fun onStreamError(torrent: Torrent?, e: Exception?) {
        if (activeSessionId <= 0L) return
        emitEvent(
            mapOf(
                "event" to "error",
                "message" to (e?.message ?: "خطأ في بث التورنت")
            )
        )
    }

    override fun onStreamStopped() {
        // نتجاهل إشعارات التوقف القديمة عند التبديل لحلقة جديدة
        if (activeSessionId <= 0L) {
            emitEvent(mapOf("event" to "stopped"))
        }
    }

    private fun resolveFileSize(torrent: Torrent): Long {
        return try {
            val info = torrent.torrentHandle.torrentFile()
            val files = info.files()
            val targetName = torrent.videoFile?.name
            for (i in 0 until files.numFiles()) {
                if (File(files.filePath(i)).name == targetName) {
                    return files.fileSize(i)
                }
            }
            torrent.videoFile?.length() ?: 0L
        } catch (_: Throwable) {
            torrent.videoFile?.length() ?: 0L
        }
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            try {
                eventSink?.success(payload)
            } catch (_: Throwable) {
            }
        }
    }
}

private class LocalTorrentHttpServer(
    private val torrent: Torrent,
    private val totalSize: Long,
    private val fileName: String
) {
    private val executor = Executors.newFixedThreadPool(8)
    private val activeSockets = Collections.synchronizedSet(mutableSetOf<Socket>())
    private val serverSocket = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"))
    val sessionToken: String = UUID.randomUUID().toString()
    @Volatile
    private var running = true

    val port: Int
        get() = serverSocket.localPort

    fun start() {
        executor.execute {
            while (running) {
                try {
                    val client = serverSocket.accept()
                    executor.execute {
                        try {
                            handleClient(client)
                        } catch (_: IOException) {
                        } catch (_: Throwable) {
                        }
                    }
                } catch (_: Throwable) {
                    if (!running) break
                }
            }
        }
    }

    fun stop() {
        running = false
        try {
            serverSocket.close()
        } catch (_: Throwable) {
        }
        synchronized(activeSockets) {
            activeSockets.forEach { sock ->
                try {
                    sock.close()
                } catch (_: Throwable) {
                }
            }
            activeSockets.clear()
        }
        executor.shutdownNow()
    }

    private fun handleClient(socket: Socket) {
        activeSockets.add(socket)
        try {
            socket.use { s ->
                val reader = BufferedReader(InputStreamReader(s.getInputStream()))
                val requestLine = reader.readLine() ?: return
                val parts = requestLine.split(" ")
                val method = parts.getOrNull(0) ?: "GET"
                val rawPath = parts.getOrNull(1)?.substringBefore('?') ?: ""

                var rangeHeader: String? = null
                while (true) {
                    val line = reader.readLine() ?: break
                    if (line.isEmpty()) break
                    if (line.startsWith("Range:", ignoreCase = true)) {
                        rangeHeader = line.substringAfter(":").trim()
                    }
                }

                val out = s.getOutputStream()
                if (rawPath != "/video/$sessionToken") {
                    out.write("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
                    out.flush()
                    return
                }

                val contentType = guessMime(fileName)
            if (totalSize <= 0L) {
                val headers = "HTTP/1.1 200 OK\r\nContent-Type: $contentType\r\nConnection: close\r\n\r\n"
                out.write(headers.toByteArray())
                if (method != "HEAD") {
                    torrent.videoStream.use { it.copyTo(out) }
                }
                out.flush()
                return
            }

            val (start, end, isPartial) = parseRange(rangeHeader, totalSize)
            val contentLen = (end - start) + 1L
            val statusLine = if (isPartial) "HTTP/1.1 206 Partial Content" else "HTTP/1.1 200 OK"
            val headerBuilder = StringBuilder()
                .append(statusLine).append("\r\n")
                .append("Content-Type: ").append(contentType).append("\r\n")
                .append("Accept-Ranges: bytes\r\n")
                .append("Content-Length: ").append(contentLen).append("\r\n")
            if (isPartial) {
                headerBuilder.append("Content-Range: bytes ").append(start).append("-").append(end).append("/").append(totalSize).append("\r\n")
            }
            headerBuilder.append("Connection: close\r\n\r\n")
            out.write(headerBuilder.toString().toByteArray())

            if (method == "HEAD") {
                out.flush()
                return
            }

                torrent.videoStream.use { stream ->
                    var toSkip = start
                    while (toSkip > 0L && running) {
                        val skipped = stream.skip(toSkip)
                        if (skipped <= 0L) break
                        toSkip -= skipped
                    }
                    val buffer = ByteArray(64 * 1024)
                    var remaining = contentLen
                    while (remaining > 0L && running) {
                        val toRead = minOf(buffer.size.toLong(), remaining).toInt()
                        val read = stream.read(buffer, 0, toRead)
                        if (read <= 0) break
                        out.write(buffer, 0, read)
                        remaining -= read
                    }
                    out.flush()
                }
            }
        } finally {
            activeSockets.remove(socket)
        }
    }

    private fun parseRange(rangeHeader: String?, size: Long): Triple<Long, Long, Boolean> {
        if (rangeHeader.isNullOrBlank() || !rangeHeader.startsWith("bytes=")) {
            return Triple(0L, size - 1L, false)
        }
        val spec = rangeHeader.removePrefix("bytes=").split(",").firstOrNull()?.trim() ?: return Triple(0L, size - 1L, false)
        val dashIdx = spec.indexOf('-')
        if (dashIdx < 0) return Triple(0L, size - 1L, false)
        val startPart = spec.substring(0, dashIdx).trim()
        val endPart = spec.substring(dashIdx + 1).trim()
        val start = startPart.toLongOrNull() ?: 0L
        val end = (endPart.toLongOrNull() ?: (size - 1L)).coerceAtMost(size - 1L)
        return Triple(start.coerceIn(0L, size - 1L), end.coerceAtLeast(start), true)
    }

    private fun guessMime(name: String): String {
        return when {
            name.endsWith(".mkv", ignoreCase = true) -> "video/x-matroska"
            name.endsWith(".webm", ignoreCase = true) -> "video/webm"
            else -> "video/mp4"
        }
    }
}
