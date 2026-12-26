package com.mangrin.mangrin

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Native Android PlatformView embedding an official YouTube trailer inside
 * banner slots (content detail hero behind the cover art & home carousel).
 * Starts at a moderate volume (35/100), destroys cleanly on dispose, and
 * notifies Dart through a per-view method channel when the trailer ends so
 * the banner can be restored.
 */
class TrailerWebViewFactory(
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        val videoId = (params?.get("videoId") as? String).orEmpty().trim()
        val volume = ((params?.get("volume") as? Number)?.toInt() ?: 35).coerceIn(0, 100)
        return TrailerPlatformView(context, viewId, messenger, videoId, volume)
    }
}

@SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
private class TrailerPlatformView(
    context: Context,
    viewId: Int,
    messenger: BinaryMessenger,
    videoId: String,
    volume: Int,
) : PlatformView {

    private val channel = MethodChannel(messenger, "manga.grin/trailer_$viewId")
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    private var endedNotified = false
    @Volatile
    private var playingNotified = false
    @Volatile
    private var apiReady = false
    @Volatile
    private var isPaused = false

    private fun notifyEnded() {
        if (endedNotified) return
        endedNotified = true
        mainHandler.post {
            try {
                channel.invokeMethod("ended", null)
            } catch (_: Throwable) {
            }
        }
    }

    private fun notifyPlaying() {
        if (playingNotified || endedNotified) return
        playingNotified = true
        mainHandler.post {
            try {
                channel.invokeMethod("playing", null)
            } catch (_: Throwable) {
            }
        }
    }

    private inner class TrailerBridge {
        @JavascriptInterface
        fun onEnded() {
            notifyEnded()
        }

        @JavascriptInterface
        fun onPlaying() {
            notifyPlaying()
        }

        @JavascriptInterface
        fun onApiReady() {
            apiReady = true
            if (isPaused) {
                mainHandler.post {
                    try {
                        webView.onPause()
                    } catch (_: Throwable) {
                    }
                }
            }
        }
    }

    private val webView: WebView = WebView(context).apply {
        setBackgroundColor(Color.TRANSPARENT)
        isVerticalScrollBarEnabled = false
        isHorizontalScrollBarEnabled = false
        overScrollMode = View.OVER_SCROLL_NEVER
        settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mediaPlaybackRequiresUserGesture = false
            cacheMode = WebSettings.LOAD_DEFAULT
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            userAgentString = "Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
        }
        addJavascriptInterface(TrailerBridge(), "MangrinTrailer")
        webChromeClient = WebChromeClient()
        webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView?, url: String?): Boolean = true

            override fun onRenderProcessGone(
                view: WebView?,
                detail: RenderProcessGoneDetail?,
            ): Boolean {
                notifyEnded()
                return true
            }
        }
        if (videoId.matches(Regex("^[a-zA-Z0-9_-]{6,20}$"))) {
            val html = """
                <!DOCTYPE html>
                <html>
                <head>
                  <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
                  <style>
                    * { margin: 0; padding: 0; box-sizing: border-box; }
                    html, body { width: 100%; height: 100%; background: transparent; overflow: hidden; }
                    #player {
                      position: absolute;
                      top: 50%;
                      left: 50%;
                      transform: translate(-50%, -50%);
                      pointer-events: none;
                      border: 0;
                    }
                  </style>
                </head>
                <body>
                  <div id="player"></div>
                  <script>
                    var readyFired = false;
                    var ytPlayer = null;
                    var pendingPaused = false;
                    function resizeCover() {
                      var el = document.getElementById('player');
                      if (!el) return;
                      var vw = window.innerWidth || 1;
                      var vh = window.innerHeight || 1;
                      var ratio = 16 / 9;
                      var w = vw;
                      var h = vw / ratio;
                      if (h < vh) {
                        h = vh;
                        w = vh * ratio;
                      }
                      el.style.width = Math.ceil(w * 1.04) + 'px';
                      el.style.height = Math.ceil(h * 1.04) + 'px';
                    }
                    window.addEventListener('resize', resizeCover);
                    resizeCover();
                    window.mangrinSetPaused = function(paused) {
                      pendingPaused = !!paused;
                      if (!ytPlayer) return;
                      try {
                        if (pendingPaused) {
                          ytPlayer.pauseVideo();
                        } else {
                          ytPlayer.playVideo();
                        }
                      } catch (_) {}
                    };
                    setTimeout(function() {
                      if (!readyFired) { try { MangrinTrailer.onEnded(); } catch (_) {} }
                    }, 12000);
                    var tag = document.createElement('script');
                    tag.src = "https://www.youtube.com/iframe_api";
                    tag.onerror = function() { try { MangrinTrailer.onEnded(); } catch (_) {} };
                    document.head.appendChild(tag);
                    function onYouTubeIframeAPIReady() {
                      readyFired = true;
                      try { MangrinTrailer.onApiReady(); } catch (_) {}
                      ytPlayer = new YT.Player('player', {
                        videoId: '$videoId',
                        playerVars: {
                          autoplay: 1,
                          playsinline: 1,
                          controls: 0,
                          rel: 0,
                          modestbranding: 1,
                          iv_load_policy: 3,
                          fs: 0,
                          loop: 0
                        },
                        events: {
                          onReady: function(e) {
                            resizeCover();
                            try {
                              e.target.setVolume($volume);
                              if (!pendingPaused) {
                                e.target.playVideo();
                              } else {
                                e.target.pauseVideo();
                              }
                            } catch (_) {}
                          },
                          onStateChange: function(e) {
                            if (e.data === YT.PlayerState.PLAYING) {
                              resizeCover();
                              try { MangrinTrailer.onPlaying(); } catch (_) {}
                            } else if (e.data === YT.PlayerState.ENDED) {
                              try { MangrinTrailer.onEnded(); } catch (_) {}
                            }
                          },
                          onError: function(e) {
                            try { MangrinTrailer.onEnded(); } catch (_) {}
                          }
                        }
                      });
                    }
                  </script>
                </body>
                </html>
            """.trimIndent()
            loadDataWithBaseURL("https://www.youtube-nocookie.com", html, "text/html", "utf-8", null)
        } else {
            notifyEnded()
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setPaused" -> {
                    val paused = call.arguments as? Boolean ?: true
                    setPaused(paused)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun setPaused(paused: Boolean) {
        if (isPaused == paused) return
        isPaused = paused
        mainHandler.post {
            try {
                webView.evaluateJavascript(
                    "if (window.mangrinSetPaused) window.mangrinSetPaused($paused);",
                    null,
                )
                if (paused) {
                    if (apiReady) webView.onPause()
                } else {
                    webView.onResume()
                }
            } catch (_: Throwable) {
            }
        }
    }

    override fun getView(): View = webView

    override fun dispose() {
        mainHandler.removeCallbacksAndMessages(null)
        channel.setMethodCallHandler(null)
        try {
            webView.removeJavascriptInterface("MangrinTrailer")
            webView.onPause()
            webView.loadUrl("about:blank")
            webView.stopLoading()
            webView.removeAllViews()
            webView.destroy()
        } catch (_: Throwable) {
        }
    }
}
