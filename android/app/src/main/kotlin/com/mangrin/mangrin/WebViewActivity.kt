package com.mangrin.mangrin

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.net.http.SslError
import android.os.Build
import android.os.Bundle
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import java.util.Locale

/**
 * Standalone native Android WebView screen launched from Flutter via
 * MethodChannel (`com.mangrin/webview`) and the Activity Result API.
 *
 * Preserves the exact default WebView User-Agent (no `; wv` stripping or
 * spoofing) so Cloudflare / Turnstile browser fingerprints match subsequent
 * HTTP requests that reuse the returned `userAgent` and `cookies`.
 */
class WebViewActivity : ComponentActivity() {

    companion object {
        const val EXTRA_URL = "extra_url"
        const val EXTRA_TITLE = "extra_title"
        const val EXTRA_INITIAL_COOKIES = "extra_initial_cookies"

        const val RESULT_COOKIES = "cookies"
        const val RESULT_USER_AGENT = "userAgent"
        const val RESULT_FINAL_URL = "finalUrl"
        const val RESULT_CLEARED = "cleared"
    }

    private var webView: WebView? = null
    private var webViewDestroyed = false
    private var finishedWithResult = false
    private var cookiesCleared = false
    private var targetUrl: String = ""
    private var lastKnownUrl: String = ""
    private var cachedUserAgent: String = ""

    private lateinit var titleView: TextView
    private lateinit var hostSubtitleView: TextView
    private lateinit var progressBar: ProgressBar
    private lateinit var statusBar: TextView

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val rawUrl = intent.getStringExtra(EXTRA_URL).orEmpty().trim()
        val initialTitle = intent.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() } ?: "Browser"
        val initialCookies = intent.getStringExtra(EXTRA_INITIAL_COOKIES).orEmpty().trim()

        if (rawUrl.isEmpty()) {
            finishAndReturn(cleared = false)
            return
        }

        targetUrl = normalizeUrl(rawUrl)
        lastKnownUrl = targetUrl

        val density = resources.displayMetrics.density
        fun dp(v: Int): Int = (v * density).toInt()

        val (topInset, bottomInset) = resolveSystemBarInsets()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#111110"))
            setPadding(0, 0, 0, bottomInset)
        }

        // Native toolbar header
        val headerBg = GradientDrawable().apply {
            setColor(Color.parseColor("#242422"))
            val r = dp(16).toFloat()
            cornerRadii = floatArrayOf(0f, 0f, 0f, 0f, r, r, r, r)
        }
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), topInset + dp(8), dp(8), dp(10))
            background = headerBg
        }

        val closeBtn = createIconButton("✕", "Close", dp(36), dp(36)).apply {
            setOnClickListener { finishAndReturn(cleared = cookiesCleared) }
        }

        val titleStack = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8), 0, dp(6), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        titleView = TextView(this).apply {
            text = initialTitle
            setTextColor(Color.WHITE)
            textSize = 14.5f
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setTypeface(typeface, Typeface.BOLD)
        }
        hostSubtitleView = TextView(this).apply {
            text = extractHostLabel(targetUrl)
            setTextColor(Color.parseColor("#B8B8B0"))
            textSize = 11f
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        titleStack.addView(titleView)
        titleStack.addView(hostSubtitleView)

        val reloadBtn = createIconButton("↻", "Reload", dp(34), dp(34)).apply {
            setOnClickListener {
                if (!webViewDestroyed) {
                    statusBar.visibility = View.GONE
                    webView?.reload()
                }
            }
        }

        val openExternalBtn = createIconButton("↗", "Open in External Browser", dp(34), dp(34)).apply {
            setOnClickListener { openInExternalBrowser() }
        }

        val clearCookiesBtn = createIconButton("⌫", "Clear Site Cookies", dp(34), dp(34)).apply {
            setOnClickListener { clearSiteCookiesAndReload() }
        }

        val doneBg = GradientDrawable().apply {
            setColor(Color.parseColor("#BED050"))
            cornerRadius = dp(999).toFloat()
        }
        val doneBtn = TextView(this).apply {
            text = "Done"
            contentDescription = "Done"
            setTextColor(Color.BLACK)
            textSize = 12.5f
            setTypeface(typeface, Typeface.BOLD)
            gravity = Gravity.CENTER
            background = doneBg
            setPadding(dp(12), dp(7), dp(12), dp(7))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { leftMargin = dp(4) }
            setOnClickListener { finishAndReturn(cleared = cookiesCleared) }
        }

        header.addView(closeBtn)
        header.addView(titleStack)
        header.addView(reloadBtn)
        header.addView(openExternalBtn)
        header.addView(clearCookiesBtn)
        header.addView(doneBtn)

        progressBar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            isIndeterminate = false
            max = 100
            progressTintList = ColorStateList.valueOf(Color.parseColor("#E00001"))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(3))
        }

        statusBar = TextView(this).apply {
            visibility = View.GONE
            textSize = 12f
            setTextColor(Color.WHITE)
            setPadding(dp(14), dp(7), dp(14), dp(7))
            gravity = Gravity.CENTER_VERTICAL
        }

        val wv = WebView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f,
            )
            setBackgroundColor(Color.WHITE)

            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            @Suppress("DEPRECATION")
            settings.databaseEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.useWideViewPort = true
            settings.loadWithOverviewMode = true
            settings.setSupportZoom(true)
            settings.builtInZoomControls = true
            settings.displayZoomControls = false
            settings.javaScriptCanOpenWindowsAutomatically = false
            settings.setSupportMultipleWindows(false)
            settings.loadsImagesAutomatically = true
            settings.mediaPlaybackRequiresUserGesture = false
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            settings.cacheMode = WebSettings.LOAD_DEFAULT

            // Capture the exact default WebView User-Agent without modifying it.
            cachedUserAgent = settings.userAgentString.orEmpty()

            val cookieManager = CookieManager.getInstance()
            cookieManager.setAcceptCookie(true)
            cookieManager.setAcceptThirdPartyCookies(this, true)

            webChromeClient = object : WebChromeClient() {
                override fun onProgressChanged(view: WebView?, newProgress: Int) {
                    progressBar.progress = newProgress
                    progressBar.visibility = if (newProgress >= 100) View.GONE else View.VISIBLE
                }

                override fun onReceivedTitle(view: WebView?, newTitle: String?) {
                    if (!newTitle.isNullOrBlank()) {
                        titleView.text = newTitle
                    }
                    updateVerificationBanner(view, view?.url ?: lastKnownUrl)
                }

            }

            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean {
                    val uri = request?.url ?: return false
                    return !isAllowedUri(uri)
                }

                override fun onPageStarted(view: WebView?, pageUrl: String?, favicon: Bitmap?) {
                    if (!pageUrl.isNullOrBlank()) {
                        lastKnownUrl = pageUrl
                        hostSubtitleView.text = extractHostLabel(pageUrl)
                    }
                }

                override fun onPageFinished(view: WebView?, pageUrl: String?) {
                    if (!pageUrl.isNullOrBlank()) {
                        lastKnownUrl = pageUrl
                        hostSubtitleView.text = extractHostLabel(pageUrl)
                    }
                    try {
                        CookieManager.getInstance().flush()
                    } catch (_: Exception) {
                    }
                    updateVerificationBanner(view, pageUrl ?: lastKnownUrl)
                }

                override fun onReceivedError(
                    view: WebView?,
                    request: WebResourceRequest?,
                    error: WebResourceError?,
                ) {
                    if (request?.isForMainFrame == true) {
                        statusBar.text = "Load error: ${error?.description ?: "Network issue"}"
                        statusBar.setBackgroundColor(Color.parseColor("#8E1C1C"))
                        statusBar.visibility = View.VISIBLE
                    }
                }

                override fun onReceivedSslError(
                    view: WebView?,
                    handler: SslErrorHandler?,
                    error: SslError?,
                ) {
                    statusBar.text = "SSL certificate error — connection blocked"
                    statusBar.setBackgroundColor(Color.parseColor("#8E1C1C"))
                    statusBar.visibility = View.VISIBLE
                    handler?.cancel()
                }

                override fun onRenderProcessGone(
                    view: WebView?,
                    detail: RenderProcessGoneDetail?,
                ): Boolean {
                    webViewDestroyed = true
                    statusBar.text = "WebView crashed — tap Done and reopen"
                    statusBar.setBackgroundColor(Color.parseColor("#8E1C1C"))
                    statusBar.visibility = View.VISIBLE
                    try {
                        (view?.parent as? ViewGroup)?.removeView(view)
                        view?.destroy()
                    } catch (_: Exception) {
                    }
                    webView = null
                    return true
                }
            }
        }

        webView = wv

        root.addView(header)
        root.addView(progressBar)
        root.addView(statusBar)
        root.addView(wv)
        setContentView(root)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            root.setOnApplyWindowInsetsListener { v, insets ->
                val bars = insets.getInsets(
                    WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout(),
                )
                v.setPadding(bars.left, 0, bars.right, bars.bottom)
                header.setPadding(dp(8), bars.top + dp(8), dp(8), dp(10))
                insets
            }
            root.requestApplyInsets()
        }

        onBackPressedDispatcher.addCallback(
            this,
            object : OnBackPressedCallback(true) {
                override fun handleOnBackPressed() {
                    val active = webView
                    if (!webViewDestroyed && active != null && active.canGoBack()) {
                        active.goBack()
                    } else {
                        finishAndReturn(cleared = cookiesCleared)
                    }
                }
            },
        )

        // Seed optional initial cookies before loading the target URL.
        if (initialCookies.isNotEmpty()) {
            seedInitialCookies(targetUrl, initialCookies)
        }
        wv.loadUrl(targetUrl)
    }

    private fun createIconButton(
        symbol: String,
        contentDesc: String,
        widthPx: Int,
        heightPx: Int,
    ): TextView {
        val bg = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.parseColor("#111110"))
        }
        return TextView(this).apply {
            text = symbol
            contentDescription = contentDesc
            setTextColor(Color.WHITE)
            textSize = 16f
            setTypeface(typeface, Typeface.BOLD)
            gravity = Gravity.CENTER
            background = bg
            layoutParams = LinearLayout.LayoutParams(widthPx, heightPx).apply {
                leftMargin = (4 * resources.displayMetrics.density).toInt()
            }
        }
    }

    private fun normalizeUrl(raw: String): String {
        val trimmed = raw.trim()
        return if (trimmed.startsWith("http://", ignoreCase = true) ||
            trimmed.startsWith("https://", ignoreCase = true)
        ) {
            trimmed
        } else {
            "https://${trimmed.trimStart('/')}"
        }
    }

    private fun extractHostLabel(url: String): String {
        return try {
            Uri.parse(url).host?.takeIf { it.isNotBlank() } ?: url
        } catch (_: Exception) {
            url
        }
    }

    private fun isAllowedUri(uri: Uri): Boolean {
        val raw = uri.toString().lowercase(Locale.ROOT)
        if (raw == "about:blank" || raw == "about:srcdoc") return true
        val host = uri.host?.lowercase(Locale.ROOT).orEmpty()
        if (host == "challenges.cloudflare.com" || host.endsWith(".challenges.cloudflare.com")) {
            return true
        }
        val scheme = uri.scheme?.lowercase(Locale.ROOT).orEmpty()
        return scheme == "http" || scheme == "https"
    }

    private fun seedInitialCookies(url: String, rawCookieHeader: String) {
        val cm = CookieManager.getInstance()
        val attributes = setOf(
            "path",
            "domain",
            "expires",
            "max-age",
            "samesite",
            "httponly",
            "secure",
            "priority",
            "partitioned",
        )
        val uri = Uri.parse(url)
        val origin = buildString {
            append(uri.scheme ?: "https")
            append("://")
            append(uri.host.orEmpty())
            append("/")
        }
        if (uri.host.isNullOrBlank()) return

        for (pair in rawCookieHeader.split(';')) {
            val trimmed = pair.trim()
            val eq = trimmed.indexOf('=')
            if (eq <= 0) continue
            val name = trimmed.substring(0, eq).trim()
            val value = trimmed.substring(eq + 1).trim()
            if (name.isEmpty() || value.isEmpty()) continue
            if (attributes.contains(name.lowercase(Locale.ROOT))) continue
            try {
                cm.setCookie(origin, "$name=$value; Path=/")
            } catch (_: Exception) {
            }
        }
        try {
            cm.flush()
        } catch (_: Exception) {
        }
    }

    private fun updateVerificationBanner(view: WebView?, activeUrl: String) {
        val cookies = collectMergedCookies(targetUrl, activeUrl)
        val hasClearance = cookies.contains("cf_clearance=") || cookies.contains("__cf_bm=")
        val pageTitle = (view?.title ?: "").lowercase(Locale.ROOT)
        val stillChallenge = pageTitle.contains("just a moment") ||
            pageTitle.contains("checking your browser") ||
            pageTitle.contains("attention required") ||
            pageTitle.contains("verify you are human") ||
            pageTitle.contains("security check") ||
            pageTitle.contains("please stand by") ||
            pageTitle.contains("ddos-guard")
        if (hasClearance && !stillChallenge) {
            statusBar.text = "✓ Verified — tap Done to return"
            statusBar.setBackgroundColor(Color.parseColor("#1B5E20"))
            statusBar.visibility = View.VISIBLE
        } else if (stillChallenge) {
            statusBar.text = "Waiting for verification…"
            statusBar.setBackgroundColor(Color.parseColor("#6B5310"))
            statusBar.visibility = View.VISIBLE
        }
    }

    private fun candidateUrlsFor(vararg urls: String?): Set<String> {
        val candidates = linkedSetOf<String>()
        for (raw in urls) {
            if (raw.isNullOrBlank()) continue
            candidates.add(raw)
            val parsed = try {
                Uri.parse(raw)
            } catch (_: Exception) {
                null
            } ?: continue
            val host = parsed.host?.lowercase(Locale.ROOT) ?: continue
            val scheme = parsed.scheme ?: "https"
            if (host.isNotBlank()) {
                candidates.add("$scheme://$host/")
                if (host.startsWith("www.")) {
                    candidates.add("$scheme://${host.removePrefix("www.")}/")
                }
                if (host.startsWith("m.")) {
                    candidates.add("$scheme://${host.removePrefix("m.")}/")
                }
                if (host.startsWith("api.")) {
                    candidates.add("$scheme://${host.removePrefix("api.")}/")
                }
                val parts = host.split('.')
                if (parts.size > 2) {
                    val rootDomain = parts.takeLast(2).joinToString(".")
                    candidates.add("$scheme://$rootDomain/")
                }
            }
        }
        return candidates
    }

    private fun collectMergedCookies(firstUrl: String, secondUrl: String?): String {
        val cm = CookieManager.getInstance()
        try {
            cm.flush()
        } catch (_: Exception) {
        }
        val merged = linkedMapOf<String, String>()
        for (candidate in candidateUrlsFor(firstUrl, secondUrl)) {
            val rawHeader = try {
                cm.getCookie(candidate)
            } catch (_: Exception) {
                null
            } ?: continue
            for (pair in rawHeader.split(';')) {
                val trimmed = pair.trim()
                val eq = trimmed.indexOf('=')
                if (eq <= 0) continue
                val key = trimmed.substring(0, eq).trim()
                val value = trimmed.substring(eq + 1).trim()
                if (key.isNotEmpty() && value.isNotEmpty()) {
                    merged[key] = value
                }
            }
        }
        return merged.entries.joinToString("; ") { "${it.key}=${it.value}" }
    }

    private fun clearSiteCookiesAndReload() {
        val cm = CookieManager.getInstance()
        val currentUrl = if (!webViewDestroyed) webView?.url ?: lastKnownUrl else lastKnownUrl
        val candidates = candidateUrlsFor(targetUrl, currentUrl)
        val namesByCandidate = mutableMapOf<String, Set<String>>()
        for (candidate in candidates) {
            val raw = try {
                cm.getCookie(candidate)
            } catch (_: Exception) {
                null
            } ?: continue
            val names = raw.split(';')
                .mapNotNull { part ->
                    val eq = part.indexOf('=')
                    if (eq > 0) part.substring(0, eq).trim().takeIf { it.isNotEmpty() } else null
                }
                .toSet()
            if (names.isNotEmpty()) {
                namesByCandidate[candidate] = names
            }
        }
        for ((candidate, names) in namesByCandidate) {
            val host = try {
                Uri.parse(candidate).host
            } catch (_: Exception) {
                null
            }
            for (name in names) {
                try {
                    cm.setCookie(
                        candidate,
                        "$name=; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/",
                    )
                    if (!host.isNullOrBlank()) {
                        cm.setCookie(
                            candidate,
                            "$name=; Domain=$host; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/",
                        )
                        cm.setCookie(
                            candidate,
                            "$name=; Domain=.$host; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/",
                        )
                    }
                } catch (_: Exception) {
                }
            }
        }
        try {
            cm.flush()
        } catch (_: Exception) {
        }
        cookiesCleared = true
        statusBar.visibility = View.GONE
        Toast.makeText(this, "Site cookies cleared", Toast.LENGTH_SHORT).show()
        if (!webViewDestroyed) {
            webView?.clearCache(true)
            webView?.reload()
        }
    }

    private fun openInExternalBrowser() {
        val currentUrl = if (!webViewDestroyed) {
            webView?.url?.takeIf { it.isNotBlank() } ?: lastKnownUrl
        } else {
            lastKnownUrl
        }
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(currentUrl)))
        } catch (_: Exception) {
            Toast.makeText(this, "No external browser found", Toast.LENGTH_SHORT).show()
        }
    }

    private fun finishAndReturn(cleared: Boolean) {
        if (finishedWithResult) return
        finishedWithResult = true

        val active = webView
        val finalUrl = if (!webViewDestroyed && active != null) {
            try {
                active.url?.takeIf { it.isNotBlank() } ?: lastKnownUrl
            } catch (_: Exception) {
                lastKnownUrl
            }
        } else {
            lastKnownUrl
        }

        val userAgent = if (!webViewDestroyed && active != null) {
            try {
                active.settings.userAgentString?.takeIf { it.isNotBlank() } ?: cachedUserAgent
            } catch (_: Exception) {
                cachedUserAgent
            }
        } else {
            cachedUserAgent
        }

        val cookies = collectMergedCookies(targetUrl, finalUrl)

        val resultIntent = Intent().apply {
            putExtra(RESULT_COOKIES, cookies)
            putExtra(RESULT_USER_AGENT, userAgent)
            putExtra(RESULT_FINAL_URL, finalUrl)
            putExtra(RESULT_CLEARED, cleared)
        }
        setResult(Activity.RESULT_OK, resultIntent)
        finish()
    }

    private fun resolveSystemBarInsets(): Pair<Int, Int> {
        var topInset = 0
        var bottomInset = 0
        val resTop = resources.getIdentifier("status_bar_height", "dimen", "android")
        if (resTop > 0) topInset = resources.getDimensionPixelSize(resTop)
        val resBottom = resources.getIdentifier("navigation_bar_height", "dimen", "android")
        if (resBottom > 0) bottomInset = resources.getDimensionPixelSize(resBottom)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val winInsets = window.decorView.rootWindowInsets
            if (winInsets != null) {
                val bars = winInsets.getInsets(
                    WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout(),
                )
                if (bars.top > 0) topInset = bars.top
                if (bars.bottom > 0) bottomInset = bars.bottom
            }
        }
        return Pair(topInset, bottomInset)
    }

    override fun onPause() {
        if (!webViewDestroyed) {
            try {
                webView?.onPause()
            } catch (_: Exception) {
            }
        }
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (!webViewDestroyed) {
            try {
                webView?.onResume()
            } catch (_: Exception) {
            }
        }
    }

    override fun onDestroy() {
        if (!webViewDestroyed) {
            webViewDestroyed = true
            webView?.let { wv ->
                try {
                    wv.stopLoading()
                    wv.loadUrl("about:blank")
                    wv.clearHistory()
                    (wv.parent as? ViewGroup)?.removeView(wv)
                    wv.removeAllViews()
                    wv.destroy()
                } catch (_: Exception) {
                }
            }
            webView = null
        }
        super.onDestroy()
    }
}
