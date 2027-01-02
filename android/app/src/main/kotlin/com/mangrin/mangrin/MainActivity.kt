package com.mangrin.mangrin

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import android.view.KeyEvent
import android.view.WindowManager
import android.webkit.CookieManager
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {

    companion object {
        const val EXTRA_NOTIFICATION_PAYLOAD = "mangrin_notification_payload"
        private const val NATIVE_CRASH_FILE = "last_native_crash.txt"
        @Volatile
        private var crashHandlerInstalled = false
    }

    private fun installNativeCrashRecorder() {
        if (crashHandlerInstalled) return
        crashHandlerInstalled = true
        val prev = Thread.getDefaultUncaughtExceptionHandler()
        val crashFile = File(applicationContext.filesDir, NATIVE_CRASH_FILE)
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            try {
                val trace = android.util.Log.getStackTraceString(throwable)
                crashFile.writeText(
                    "Thread: ${thread.name}\n" +
                        "Exception: ${throwable.javaClass.name}: ${throwable.message}\n\n" +
                        trace,
                )
            } catch (_: Throwable) {
            }
            prev?.uncaughtException(thread, throwable)
        }
    }

    private fun consumeLastNativeCrash(): String? {
        return try {
            val file = File(applicationContext.filesDir, NATIVE_CRASH_FILE)
            if (!file.exists()) return null
            val text = file.readText().trim()
            file.delete()
            text.ifEmpty { null }
        } catch (_: Throwable) {
            null
        }
    }

    private var volumeKeysEnabled = false
    private var volumeEventSink: EventChannel.EventSink? = null
    private var downloadActionSink: EventChannel.EventSink? = null
    private var notificationTapSink: EventChannel.EventSink? = null
    private var pendingNotificationPayload: String? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var pendingWebViewResult: MethodChannel.Result? = null
    private var sourceKeyExtractor: SourceKeyExtractor? = null
    private var nativeAddonHost: NativeAddonHost? = null
    private var notificationActionListener: ((String) -> Unit)? = null
    private var pendingGalleryResult: MethodChannel.Result? = null
    private var pendingGallerySave: PendingGallerySave? = null

    private data class PendingGallerySave(
        val bytes: ByteArray,
        val fileName: String,
        val mimeType: String,
    )

    private val storagePermissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        val pendingResult = pendingGalleryResult
        val pendingSave = pendingGallerySave
        pendingGalleryResult = null
        pendingGallerySave = null
        if (pendingResult == null) return@registerForActivityResult
        if (!granted || pendingSave == null) {
            pendingResult.success(false)
        } else {
            saveImageToGalleryAsync(
                pendingSave.bytes,
                pendingSave.fileName,
                pendingSave.mimeType,
                pendingResult,
            )
        }
    }

    private val webViewLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { activityResult ->
        val pending = pendingWebViewResult ?: return@registerForActivityResult
        pendingWebViewResult = null
        val data = activityResult.data
        if (activityResult.resultCode == Activity.RESULT_OK && data != null) {
            pending.success(
                mapOf(
                    "cookies" to (data.getStringExtra(WebViewActivity.RESULT_COOKIES) ?: ""),
                    "userAgent" to (data.getStringExtra(WebViewActivity.RESULT_USER_AGENT) ?: ""),
                    "finalUrl" to (data.getStringExtra(WebViewActivity.RESULT_FINAL_URL) ?: ""),
                    "cleared" to data.getBooleanExtra(WebViewActivity.RESULT_CLEARED, false),
                ),
            )
        } else {
            pending.success(null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        installNativeCrashRecorder()
        super.configureFlutterEngine(flutterEngine)
        DownloadForegroundService.ensureChannels(this)
        captureNotificationPayload(intent, emitLive = false)
        flutterEngine.platformViewsController.registry
            .registerViewFactory(
                "manga.grin/trailer_view",
                TrailerWebViewFactory(flutterEngine.dartExecutor.binaryMessenger)
            )

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "manga.grin/notification_taps")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    notificationTapSink = events
                }

                override fun onCancel(arguments: Any?) {
                    notificationTapSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "manga.grin/volume_keys")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    volumeEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    volumeEventSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "manga.grin/download_actions")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    downloadActionSink = events
                    val cb: (String) -> Unit = { action ->
                        runOnUiThread {
                            downloadActionSink?.success(action)
                        }
                    }
                    notificationActionListener = cb
                    DownloadNotificationReceiver.listener = cb
                }

                override fun onCancel(arguments: Any?) {
                    downloadActionSink = null
                    if (DownloadNotificationReceiver.listener === notificationActionListener) {
                        DownloadNotificationReceiver.listener = null
                    }
                    notificationActionListener = null
                }
            })

        nativeAddonHost = NativeAddonHost(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NativeAddonHost.CHANNEL_NAME)
            .setMethodCallHandler(nativeAddonHost)

        sourceKeyExtractor = SourceKeyExtractor(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mangrin/source_keys")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "extractSourceKeys" -> {
                        val rawSpec = call.argument<Map<*, *>>("spec") ?: emptyMap<Any?, Any?>()
                        val spec = LinkedHashMap<String, Any?>(rawSpec.size)
                        for ((k, v) in rawSpec) {
                            if (k is String) {
                                spec[k] = v
                            }
                        }
                        val origin = call.argument<String>("origin").orEmpty()
                        val config = call.argument<String>("config").orEmpty()
                        val build = call.argument<String>("build").orEmpty()
                        val entryModuleUrl = call.argument<String>("entryModuleUrl").orEmpty()
                        val rawModules = call.argument<Map<*, *>>("modules") ?: emptyMap<Any?, Any?>()
                        val modules = LinkedHashMap<String, String>(rawModules.size)
                        for ((k, v) in rawModules) {
                            if (k is String && v is String) {
                                modules[k] = v
                            }
                        }
                        val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 20_000L)
                        val extractor = sourceKeyExtractor
                        if (extractor == null) {
                            result.error("DESTROYED", "Key extractor unavailable", null)
                        } else {
                            extractor.enqueueExtraction(
                                spec = spec,
                                origin = origin,
                                config = config,
                                build = build,
                                entryModuleUrl = entryModuleUrl,
                                modules = modules,
                                timeoutMs = timeoutMs,
                                result = result,
                            )
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mangrin/webview")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openWebView" -> {
                        val url = call.argument<String>("url")?.trim().orEmpty()
                        val title = call.argument<String>("title")?.trim()
                        val initialCookies = call.argument<String>("initialCookies")
                        if (url.isEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        pendingWebViewResult?.success(null)
                        pendingWebViewResult = result
                        try {
                            val intent = Intent(this, WebViewActivity::class.java).apply {
                                putExtra(WebViewActivity.EXTRA_URL, url)
                                if (!title.isNullOrEmpty()) {
                                    putExtra(WebViewActivity.EXTRA_TITLE, title)
                                }
                                if (!initialCookies.isNullOrBlank()) {
                                    putExtra(WebViewActivity.EXTRA_INITIAL_COOKIES, initialCookies)
                                }
                            }
                            webViewLauncher.launch(intent)
                        } catch (e: Exception) {
                            pendingWebViewResult = null
                            result.error("LAUNCH_FAILED", e.message, null)
                        }
                    }

                    "getCookiesForUrl" -> {
                        val url = call.argument<String>("url").orEmpty()
                        val cookies = try {
                            CookieManager.getInstance().getCookie(url) ?: ""
                        } catch (_: Exception) {
                            ""
                        }
                        result.success(cookies)
                    }

                    "clearCookies" -> {
                        try {
                            val cm = CookieManager.getInstance()
                            cm.removeAllCookies {
                                try {
                                    cm.flush()
                                } catch (_: Exception) {
                                }
                                runOnUiThread { result.success(true) }
                            }
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "manga.grin/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                            result.success(null)
                        }
                    }

                    "setDisplayCutoutMode" -> {
                        val mode = call.argument<String>("mode") ?: "default"
                        runOnUiThread {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                val lp = window.attributes
                                lp.layoutInDisplayCutoutMode = when (mode) {
                                    "shortEdges" -> WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                                    "never" -> WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_NEVER
                                    else -> WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT
                                }
                                window.attributes = lp
                            }
                            result.success(null)
                        }
                    }

                    "setVolumeKeysEnabled" -> {
                        volumeKeysEnabled = call.argument<Boolean>("enabled") ?: false
                        result.success(null)
                    }

                    "isWifiConnected" -> {
                        result.success(checkWifiConnected())
                    }

                    "getSystemLanguageCode" -> {
                        result.success(Locale.getDefault().language.lowercase(Locale.ROOT))
                    }

                    "saveImageToGallery" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = sanitizeFileName(
                            call.argument<String>("fileName") ?: "mangrin_${System.currentTimeMillis()}.jpg",
                        )
                        val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(false)
                        } else if (
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            pendingGalleryResult?.success(false)
                            pendingGalleryResult = result
                            pendingGallerySave = PendingGallerySave(bytes, fileName, mimeType)
                            try {
                                storagePermissionLauncher.launch(
                                    Manifest.permission.WRITE_EXTERNAL_STORAGE,
                                )
                            } catch (_: Exception) {
                                pendingGalleryResult = null
                                pendingGallerySave = null
                                result.success(false)
                            }
                        } else {
                            saveImageToGalleryAsync(bytes, fileName, mimeType, result)
                        }
                    }

                    "shareText" -> {
                        val text = call.argument<String>("text") ?: ""
                        val subject = call.argument<String>("subject")
                        try {
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, text)
                                if (subject != null) putExtra(Intent.EXTRA_SUBJECT, subject)
                            }
                            startActivity(Intent.createChooser(intent, subject ?: "Share"))
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "shareImageBytes" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = sanitizeFileName(
                            call.argument<String>("fileName") ?: "mangrin_page.jpg",
                        )
                        val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(false)
                        } else {
                            ioExecutor.execute {
                                val shareFile = try {
                                    val dir = File(cacheDir, "shared_images")
                                    if (!dir.exists()) dir.mkdirs()
                                    // Prune cached shares older than 24 hours to prevent disk bloat.
                                    val cutoff = System.currentTimeMillis() - 86_400_000L
                                    dir.listFiles()?.filter { it.isFile && it.lastModified() < cutoff }?.forEach {
                                        it.delete()
                                    }
                                    val outFile = File(dir, fileName)
                                    FileOutputStream(outFile).use { it.write(bytes) }
                                    outFile
                                } catch (_: Exception) {
                                    null
                                }
                                runOnUiThread {
                                    if (shareFile == null) {
                                        result.success(false)
                                        return@runOnUiThread
                                    }
                                    try {
                                        val uri = FileProvider.getUriForFile(
                                            this,
                                            "$packageName.fileprovider",
                                            shareFile,
                                        )
                                        val intent = Intent(Intent.ACTION_SEND).apply {
                                            type = mimeType
                                            putExtra(Intent.EXTRA_STREAM, uri)
                                            clipData = ClipData.newUri(contentResolver, fileName, uri)
                                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        }
                                        val chooser = Intent.createChooser(intent, "Share image").apply {
                                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        }
                                        startActivity(chooser)
                                        result.success(true)
                                    } catch (_: Exception) {
                                        result.success(false)
                                    }
                                }
                            }
                        }
                    }

                    "showNotification" -> {
                        val channelId = call.argument<String>("channelId") ?: "mangrin_updates"
                        val id = call.argument<Int>("id") ?: (System.currentTimeMillis() and 0x7FFFFFFF).toInt()
                        val title = call.argument<String>("title") ?: "Mangrin"
                        val body = call.argument<String>("body") ?: ""
                        val groupKey = call.argument<String>("groupKey")
                        val payload = call.argument<String>("payload")
                        try {
                            result.success(
                                showSimpleNotification(channelId, id, title, body, groupKey, payload),
                            )
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "consumeInitialNotificationPayload" -> {
                        val payload = pendingNotificationPayload
                        pendingNotificationPayload = null
                        result.success(payload)
                    }

                    "consumeLastNativeCrash" -> {
                        result.success(consumeLastNativeCrash())
                    }

                    "updateDownloadNotification" -> {
                        val title = call.argument<String>("title") ?: "Downloading chapters"
                        val body = call.argument<String>("body") ?: ""
                        val progress = call.argument<Int>("progress") ?: 0
                        val max = call.argument<Int>("max") ?: 0
                        val indeterminate = call.argument<Boolean>("indeterminate") ?: (max <= 0)
                        val paused = call.argument<Boolean>("paused") ?: false
                        try {
                            val svcIntent = Intent(this, DownloadForegroundService::class.java).apply {
                                action = DownloadForegroundService.ACTION_START_OR_UPDATE
                                putExtra(DownloadForegroundService.EXTRA_TITLE, title)
                                putExtra(DownloadForegroundService.EXTRA_BODY, body)
                                putExtra(DownloadForegroundService.EXTRA_PROGRESS, progress)
                                putExtra(DownloadForegroundService.EXTRA_MAX, max)
                                putExtra(DownloadForegroundService.EXTRA_INDETERMINATE, indeterminate)
                                putExtra(DownloadForegroundService.EXTRA_PAUSED, paused)
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(svcIntent)
                            } else {
                                startService(svcIntent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                                nm.notify(
                                    DownloadForegroundService.NOTIFICATION_ID,
                                    DownloadForegroundService.buildDownloadNotification(
                                        this, title, body, progress, max, indeterminate, paused
                                    ),
                                )
                            } catch (_: Exception) {
                            }
                            result.success(false)
                        }
                    }

                    "cancelDownloadNotification" -> {
                        try {
                            stopService(Intent(this, DownloadForegroundService::class.java))
                        } catch (_: Exception) {
                        }
                        try {
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            nm.cancel(DownloadForegroundService.NOTIFICATION_ID)
                        } catch (_: Exception) {
                        }
                        result.success(null)
                    }

                    "isIgnoringBatteryOptimizations" -> {
                        result.success(checkIgnoringBatteryOptimizations())
                    }

                    "requestIgnoreBatteryOptimizations" -> {
                        result.success(launchBatteryOptimizationRequest())
                    }

                    "getInstalledAppInfo" -> {
                        result.success(readInstalledAppInfo())
                    }

                    "getUpdatesCacheDir" -> {
                        try {
                            val dir = File(cacheDir, "updates")
                            if (!dir.exists()) dir.mkdirs()
                            result.success(dir.absolutePath)
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }

                    "inspectApkFile" -> {
                        val path = call.argument<String>("path")?.trim().orEmpty()
                        if (path.isEmpty()) {
                            result.success(null)
                        } else {
                            ioExecutor.execute {
                                val info = inspectApkFileSafe(path)
                                runOnUiThread { result.success(info) }
                            }
                        }
                    }

                    "installApk" -> {
                        val path = call.argument<String>("path")?.trim().orEmpty()
                        val openSettings = call.argument<Boolean>("openSettings") ?: true
                        result.success(launchApkInstall(path, openSettings))
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (volumeKeysEnabled && volumeEventSink != null) {
            if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
                if (event.action == KeyEvent.ACTION_DOWN) {
                    volumeEventSink?.success("up")
                }
                return true
            }
            if (event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
                if (event.action == KeyEvent.ACTION_DOWN) {
                    volumeEventSink?.success("down")
                }
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private fun checkWifiConnected(): Boolean {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return true
        val network = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(network) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
    }

    private fun sanitizeFileName(raw: String): String {
        val base = File(raw).name.trim()
        val cleaned = base.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        if (cleaned.isEmpty() || cleaned == "." || cleaned == "..") {
            return "mangrin_${System.currentTimeMillis()}.jpg"
        }
        return if (cleaned.length > 96) cleaned.takeLast(96) else cleaned
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureNotificationPayload(intent, emitLive = true)
    }

    private fun captureNotificationPayload(sourceIntent: Intent?, emitLive: Boolean) {
        val raw = sourceIntent?.getStringExtra(EXTRA_NOTIFICATION_PAYLOAD)
        if (raw.isNullOrBlank()) return
        sourceIntent.removeExtra(EXTRA_NOTIFICATION_PAYLOAD)
        val sink = notificationTapSink
        if (emitLive && sink != null) {
            runOnUiThread { sink.success(raw) }
        } else {
            pendingNotificationPayload = raw
        }
    }

    override fun onDestroy() {
        pendingGalleryResult?.success(false)
        pendingGalleryResult = null
        pendingGallerySave = null
        volumeEventSink = null
        downloadActionSink = null
        notificationTapSink = null
        if (DownloadNotificationReceiver.listener === notificationActionListener) {
            DownloadNotificationReceiver.listener = null
        }
        notificationActionListener = null
        try {
            pendingWebViewResult?.success(null)
        } catch (_: Exception) {
        }
        pendingWebViewResult = null
        nativeAddonHost?.destroy()
        nativeAddonHost = null
        sourceKeyExtractor?.destroy()
        sourceKeyExtractor = null
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun saveImageToGalleryAsync(
        bytes: ByteArray,
        fileName: String,
        mimeType: String,
        result: MethodChannel.Result,
    ) {
        try {
            ioExecutor.execute {
                val ok = try {
                    saveToGallery(bytes, fileName, mimeType)
                } catch (_: Exception) {
                    false
                }
                runOnUiThread { result.success(ok) }
            }
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun saveToGallery(bytes: ByteArray, fileName: String, mimeType: String): Boolean {
        val safeName = sanitizeFileName(fileName)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, safeName)
                put(MediaStore.Images.Media.MIME_TYPE, mimeType)
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Mangrin")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: return false
            try {
                contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                    ?: throw IllegalStateException("Unable to open gallery output stream")
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
                true
            } catch (_: Exception) {
                try {
                    contentResolver.delete(uri, null, null)
                } catch (_: Exception) {
                }
                false
            }
        } else {
            @Suppress("DEPRECATION")
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                "Mangrin",
            )
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, safeName)
            FileOutputStream(file).use { it.write(bytes) }
            true
        }
    }

    private fun showSimpleNotification(
        channelId: String,
        id: Int,
        title: String,
        body: String,
        groupKey: String?,
        payload: String?,
    ): Boolean {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.areNotificationsEnabled()) return false
        DownloadForegroundService.ensureChannels(this)
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            nm.getNotificationChannel(channelId) == null
        ) {
            return false
        }
        val openIntent = Intent(this, MainActivity::class.java).apply {
            action = "manga.grin.OPEN_NOTIFICATION_$id"
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (!payload.isNullOrBlank()) {
                putExtra(EXTRA_NOTIFICATION_PAYLOAD, payload)
            }
        }
        val openPending = PendingIntent.getActivity(
            this,
            id,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(openPending)
            .setAutoCancel(true)
        if (!groupKey.isNullOrBlank()) {
            builder.setGroup(groupKey)
        }
        nm.notify(id, builder.build())
        return true
    }

    private fun checkIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return true
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    @SuppressLint("BatteryLife")
    private fun launchBatteryOptimizationRequest(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return try {
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun readInstalledAppInfo(): Map<String, Any>? {
        return try {
            val info = packageManager.getPackageInfo(packageName, 0)
            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
            mapOf(
                "packageName" to info.packageName,
                "versionName" to (info.versionName ?: ""),
                "versionCode" to versionCode,
                "firstInstallTimeMs" to info.firstInstallTime,
                "lastUpdateTimeMs" to info.lastUpdateTime,
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun inspectApkFileSafe(path: String): Map<String, Any>? {
        return try {
            val file = File(path)
            if (!file.exists() || !file.isFile) return null
            val info = packageManager.getPackageArchiveInfo(file.absolutePath, 0) ?: return null
            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
            mapOf(
                "packageName" to (info.packageName ?: ""),
                "versionName" to (info.versionName ?: ""),
                "versionCode" to versionCode,
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun launchApkInstall(path: String, openSettings: Boolean): String {
        if (path.isBlank()) return "error:Missing APK path"
        return try {
            val updatesDir = File(cacheDir, "updates").canonicalFile
            val apkFile = File(path).canonicalFile
            if (!apkFile.exists() || !apkFile.isFile) {
                return "error:Update file not found"
            }
            if (!apkFile.path.startsWith(updatesDir.path + File.separator)) {
                return "error:Invalid update file path"
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                if (openSettings) {
                    val settingsIntent = Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:$packageName"),
                    ).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(settingsIntent)
                }
                return "permission_required"
            }
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                apkFile,
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(installIntent)
            "started"
        } catch (e: Exception) {
            "error:${e.message ?: "Could not open installer"}"
        }
    }
}
