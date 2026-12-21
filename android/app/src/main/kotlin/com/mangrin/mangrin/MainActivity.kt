package com.mangrin.mangrin

import android.annotation.SuppressLint
import android.app.AlertDialog
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.http.SslError
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.text.TextUtils
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.Locale

class MainActivity : FlutterFragmentActivity() {

    private var volumeKeysEnabled = false
    private var volumeEventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "manga.grin/volume_keys")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    volumeEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    volumeEventSink = null
                }
            })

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
                        val fileName = call.argument<String>("fileName") ?: "mangrin_${System.currentTimeMillis()}.jpg"
                        val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(false)
                        } else {
                            try {
                                result.success(saveToGallery(bytes, fileName, mimeType))
                            } catch (_: Exception) {
                                result.success(false)
                            }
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
                        val fileName = call.argument<String>("fileName") ?: "mangrin_page.jpg"
                        val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(false)
                        } else {
                            try {
                                val cacheDir = File(cacheDir, "shared_images")
                                if (!cacheDir.exists()) cacheDir.mkdirs()
                                val outFile = File(cacheDir, fileName)
                                FileOutputStream(outFile).use { it.write(bytes) }
                                val saved = saveToGallery(bytes, fileName, mimeType)
                                val intent = Intent(Intent.ACTION_SEND).apply {
                                    type = "text/plain"
                                    putExtra(
                                        Intent.EXTRA_TEXT,
                                        if (saved) "Saved $fileName to Pictures/Mangrin" else outFile.absolutePath,
                                    )
                                }
                                startActivity(Intent.createChooser(intent, "Share"))
                                result.success(saved)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }

                    "getCookiesForUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        val cookies = try {
                            CookieManager.getInstance().getCookie(url) ?: ""
                        } catch (_: Exception) {
                            ""
                        }
                        result.success(cookies)
                    }

                    "clearWebViewCookies" -> {
                        try {
                            CookieManager.getInstance().removeAllCookies(null)
                            CookieManager.getInstance().flush()
                        } catch (_: Exception) {
                        }
                        result.success(null)
                    }

                    "openChallengeWebView" -> {
                        val url = call.argument<String>("url") ?: ""
                        val ua = call.argument<String>("userAgent")
                        val title = call.argument<String>("title") ?: "Verify Connection"
                        if (url.isBlank()) {
                            result.success(mapOf("solved" to false, "cookies" to ""))
                        } else {
                            runOnUiThread {
                                showChallengeWebViewDialog(url, ua, title, result)
                            }
                        }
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

    private fun saveToGallery(bytes: ByteArray, fileName: String, mimeType: String): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, mimeType)
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Mangrin")
            }
            val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: return false
            contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: return false
            true
        } else {
            @Suppress("DEPRECATION")
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                "Mangrin",
            )
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, fileName)
            FileOutputStream(file).use { it.write(bytes) }
            true
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun showChallengeWebViewDialog(
        url: String,
        userAgent: String?,
        title: String,
        result: MethodChannel.Result,
    ) {
        val density = resources.displayMetrics.density
        fun dp(v: Int): Int = (v * density).toInt()

        var replied = false
        var desktopMode = false
        var isLoading = false
        val mobileUa = if (!userAgent.isNullOrBlank()) {
            userAgent
        } else {
            "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
        }
        val desktopUa =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

        fun collectMergedCookies(activeUrl: String?): String {
            val cookieManager = CookieManager.getInstance()
            try {
                cookieManager.flush()
            } catch (_: Exception) {
            }
            val map = linkedMapOf<String, String>()
            val candidates = linkedSetOf<String>()
            candidates.add(url)
            if (!activeUrl.isNullOrBlank()) candidates.add(activeUrl)
            for (raw in listOfNotNull(url, activeUrl)) {
                val parsed = Uri.parse(raw)
                val host = parsed.host
                val scheme = parsed.scheme ?: "https"
                if (!host.isNullOrBlank()) {
                    candidates.add("$scheme://$host/")
                    if (host.startsWith("www.")) {
                        candidates.add("$scheme://${host.removePrefix("www.")}/")
                    }
                }
            }
            for (candidate in candidates) {
                val rawHeader = try {
                    cookieManager.getCookie(candidate)
                } catch (_: Exception) {
                    null
                } ?: continue
                for (pair in rawHeader.split(';')) {
                    val trimmed = pair.trim()
                    val eq = trimmed.indexOf('=')
                    if (eq <= 0) continue
                    val k = trimmed.substring(0, eq).trim()
                    val v = trimmed.substring(eq + 1).trim()
                    if (k.isNotEmpty() && v.isNotEmpty()) {
                        map[k] = v
                    }
                }
            }
            return map.entries.joinToString("; ") { "${it.key}=${it.value}" }
        }

        fun finishWith(solved: Boolean, webView: WebView?) {
            if (replied) return
            replied = true
            val currentUrl = try {
                webView?.url
            } catch (_: Exception) {
                null
            }
            val cookies = collectMergedCookies(currentUrl)
            val effectiveUa = try {
                webView?.settings?.userAgentString
            } catch (_: Exception) {
                null
            }
            try {
                webView?.stopLoading()
                webView?.destroy()
            } catch (_: Exception) {
            }
            result.success(
                mapOf(
                    "solved" to solved,
                    "cookies" to cookies,
                    "userAgent" to effectiveUa,
                ),
            )
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            fitsSystemWindows = true
            setBackgroundColor(Color.parseColor("#111110"))
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(8), dp(12), dp(8))
            setBackgroundColor(Color.parseColor("#181817"))
        }

        fun makeIconButton(glyph: String, contentDesc: String): TextView {
            return TextView(this).apply {
                text = glyph
                contentDescription = contentDesc
                setTextColor(Color.WHITE)
                textSize = 18f
                gravity = Gravity.CENTER
                layoutParams = LinearLayout.LayoutParams(dp(38), dp(38)).apply {
                    marginEnd = dp(2)
                }
            }
        }

        val closeBtn = makeIconButton("✕", "Close")
        val backBtn = makeIconButton("‹", "Back").apply { alpha = 0.35f }
        val forwardBtn = makeIconButton("›", "Forward").apply { alpha = 0.35f }
        val reloadBtn = makeIconButton("↻", "Reload")
        val desktopBtn = makeIconButton("▣", "Toggle Desktop Site").apply { alpha = 0.7f }

        val titleStack = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(6), 0, dp(6), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }

        val titleView = TextView(this).apply {
            text = title
            setTextColor(Color.WHITE)
            textSize = 14.5f
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setTypeface(typeface, android.graphics.Typeface.BOLD)
        }

        val hostView = TextView(this).apply {
            val parsed = Uri.parse(url)
            val lock = if (parsed.scheme == "https") "🔒 " else "⚠ "
            text = "$lock${parsed.host ?: url}"
            setTextColor(Color.parseColor("#A8A8A4"))
            textSize = 11.5f
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }

        titleStack.addView(titleView)
        titleStack.addView(hostView)

        val doneBg = GradientDrawable().apply {
            setColor(Color.parseColor("#E00001"))
            cornerRadius = dp(999).toFloat()
        }
        val doneBtn = TextView(this).apply {
            text = "Done"
            setTextColor(Color.WHITE)
            textSize = 13f
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            gravity = Gravity.CENTER
            background = doneBg
            setPadding(dp(16), dp(8), dp(16), dp(8))
        }

        val statusBar = TextView(this).apply {
            visibility = View.GONE
            textSize = 12f
            setTextColor(Color.WHITE)
            setPadding(dp(14), dp(6), dp(14), dp(6))
            gravity = Gravity.CENTER_VERTICAL
        }

        val progressBar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            isIndeterminate = false
            max = 100
            progressDrawable.setColorFilter(
                Color.parseColor("#E00001"),
                android.graphics.PorterDuff.Mode.SRC_IN,
            )
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(3))
        }

        val webView = WebView(this)

        fun updateNavState(view: WebView?) {
            val canBack = view?.canGoBack() == true
            val canFwd = view?.canGoForward() == true
            backBtn.alpha = if (canBack) 1.0f else 0.35f
            backBtn.isEnabled = canBack
            forwardBtn.alpha = if (canFwd) 1.0f else 0.35f
            forwardBtn.isEnabled = canFwd
            reloadBtn.text = if (isLoading) "✕" else "↻"
        }

        fun checkVerificationState(view: WebView?, activeUrl: String?) {
            val cookies = collectMergedCookies(activeUrl)
            val hasClearance = cookies.contains("cf_clearance=")
            val pageTitle = (view?.title ?: "").lowercase(Locale.ROOT)
            val stillChallenge = pageTitle.contains("just a moment") ||
                pageTitle.contains("checking your browser") ||
                pageTitle.contains("attention required")
            if (hasClearance && !stillChallenge) {
                statusBar.text = "✓ Verified — tap Done to return"
                statusBar.setBackgroundColor(Color.parseColor("#1B5E20"))
                statusBar.visibility = View.VISIBLE
            }
        }

        webView.apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f,
            )
            setBackgroundColor(Color.parseColor("#111110"))
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            @Suppress("DEPRECATION")
            settings.databaseEnabled = true
            settings.useWideViewPort = true
            settings.loadWithOverviewMode = true
            settings.setSupportZoom(true)
            settings.builtInZoomControls = true
            settings.displayZoomControls = false
            settings.javaScriptCanOpenWindowsAutomatically = true
            settings.setSupportMultipleWindows(false)
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            settings.cacheMode = WebSettings.LOAD_DEFAULT
            settings.userAgentString = mobileUa

            val cookieManager = CookieManager.getInstance()
            cookieManager.setAcceptCookie(true)
            cookieManager.setAcceptThirdPartyCookies(this, true)

            webChromeClient = object : WebChromeClient() {
                override fun onProgressChanged(view: WebView?, newProgress: Int) {
                    progressBar.progress = newProgress
                    isLoading = newProgress in 1..99
                    progressBar.visibility = if (newProgress >= 100) View.GONE else View.VISIBLE
                    updateNavState(view)
                }

                override fun onReceivedTitle(view: WebView?, newTitle: String?) {
                    if (!newTitle.isNullOrBlank()) {
                        titleView.text = newTitle
                    }
                    checkVerificationState(view, view?.url)
                }
            }

            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean {
                    val target = request?.url ?: return false
                    val scheme = target.scheme?.lowercase(Locale.ROOT)
                    return scheme != "https" && scheme != "http"
                }

                override fun onPageStarted(view: WebView?, pageUrl: String?, favicon: android.graphics.Bitmap?) {
                    isLoading = true
                    if (!pageUrl.isNullOrBlank()) {
                        val parsed = Uri.parse(pageUrl)
                        val lock = if (parsed.scheme == "https") "🔒 " else "⚠ "
                        hostView.text = "$lock${parsed.host ?: pageUrl}"
                    }
                    updateNavState(view)
                }

                override fun onPageFinished(view: WebView?, pageUrl: String?) {
                    isLoading = false
                    updateNavState(view)
                    checkVerificationState(view, pageUrl)
                }

                override fun onReceivedError(
                    view: WebView?,
                    request: WebResourceRequest?,
                    error: WebResourceError?,
                ) {
                    if (request?.isForMainFrame == true) {
                        statusBar.text = "Load error: ${error?.description ?: "Network issue"} — tap ↻"
                        statusBar.setBackgroundColor(Color.parseColor("#8E1C1C"))
                        statusBar.visibility = View.VISIBLE
                    }
                }

                override fun onReceivedSslError(
                    view: WebView?,
                    handler: SslErrorHandler?,
                    error: SslError?,
                ) {
                    statusBar.text = "SSL certificate warning — connection blocked"
                    statusBar.setBackgroundColor(Color.parseColor("#8E1C1C"))
                    statusBar.visibility = View.VISIBLE
                    handler?.cancel()
                }
            }

            loadUrl(url)
        }

        header.addView(closeBtn)
        header.addView(backBtn)
        header.addView(forwardBtn)
        header.addView(titleStack)
        header.addView(desktopBtn)
        header.addView(reloadBtn)
        header.addView(doneBtn)

        root.addView(header)
        root.addView(progressBar)
        root.addView(statusBar)
        root.addView(webView)

        val dialog = AlertDialog.Builder(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
            .setView(root)
            .setOnCancelListener { finishWith(false, webView) }
            .create()

        dialog.setOnKeyListener { _, keyCode, event ->
            if (keyCode == KeyEvent.KEYCODE_BACK && event.action == KeyEvent.ACTION_UP) {
                if (webView.canGoBack()) {
                    webView.goBack()
                    true
                } else {
                    dialog.dismiss()
                    finishWith(false, webView)
                    true
                }
            } else {
                false
            }
        }

        closeBtn.setOnClickListener {
            dialog.dismiss()
            finishWith(false, webView)
        }
        backBtn.setOnClickListener { if (webView.canGoBack()) webView.goBack() }
        forwardBtn.setOnClickListener { if (webView.canGoForward()) webView.goForward() }
        reloadBtn.setOnClickListener {
            if (isLoading) {
                webView.stopLoading()
                isLoading = false
            } else {
                statusBar.visibility = View.GONE
                webView.reload()
            }
            updateNavState(webView)
        }
        desktopBtn.setOnClickListener {
            desktopMode = !desktopMode
            webView.settings.userAgentString = if (desktopMode) desktopUa else mobileUa
            desktopBtn.alpha = if (desktopMode) 1.0f else 0.7f
            desktopBtn.setTextColor(if (desktopMode) Color.parseColor("#E00001") else Color.WHITE)
            statusBar.text = if (desktopMode) "Desktop site mode ON" else "Mobile site mode ON"
            statusBar.setBackgroundColor(Color.parseColor("#2B2B29"))
            statusBar.visibility = View.VISIBLE
            webView.reload()
        }
        doneBtn.setOnClickListener {
            dialog.dismiss()
            finishWith(true, webView)
        }

        dialog.show()
    }
}
