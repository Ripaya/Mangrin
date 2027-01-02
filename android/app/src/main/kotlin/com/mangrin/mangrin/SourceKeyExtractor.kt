package com.mangrin.mangrin

import android.annotation.SuppressLint
import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.nio.charset.StandardCharsets
import java.util.ArrayDeque
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Extracts ephemeral source signing/decryption keys inside an isolated,
 * off-screen Android WebView with all external network access blocked.
 *
 * Driven entirely by the declarative `key_spec` supplied by Mahomi via Dart.
 * Dart fetches the entry HTML and ES module tree via its cookie-aware HTTP
 * client and passes the module sources here; `shouldInterceptRequest` serves
 * only the synthetic harness page and those allowlisted modules (with CORS
 * headers so cross-origin module imports succeed), denying every other URL.
 */
class SourceKeyExtractor(private val activity: Activity) {

    private data class Request(
        val spec: Map<String, Any?>,
        val origin: String,
        val config: String,
        val build: String,
        val entryModuleUrl: String,
        val modules: Map<String, String>,
        val timeoutMs: Long,
        val result: MethodChannel.Result,
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val queue = ArrayDeque<Request>()
    private var activeWebView: WebView? = null
    private var activeRequest: Request? = null
    private var activeFinished: AtomicBoolean? = null
    private var activeTimeout: Runnable? = null
    private var destroyed = false

    fun enqueueExtraction(
        spec: Map<String, Any?>,
        origin: String,
        config: String,
        build: String,
        entryModuleUrl: String,
        modules: Map<String, String>,
        timeoutMs: Long,
        result: MethodChannel.Result,
    ) {
        mainHandler.post {
            if (destroyed || activity.isFinishing || activity.isDestroyed) {
                result.error("DESTROYED", "Activity is no longer active", null)
                return@post
            }
            val cleanOrigin = origin.trim().trimEnd('/')
            val cleanEntry = entryModuleUrl.trim()
            if (!cleanOrigin.startsWith("https://") || !cleanEntry.startsWith("https://")) {
                result.error("INVALID_ARGS", "Origin and entry module URL must use HTTPS", null)
                return@post
            }
            if (modules.isEmpty() || !modules.containsKey(cleanEntry)) {
                result.error("INVALID_ARGS", "Missing entry module source", null)
                return@post
            }
            val strategy = (spec["strategy"] as? String).orEmpty().trim()
            if (strategy != "module_import_hook") {
                result.error("unsupported", "Unsupported key_spec strategy: $strategy", null)
                return@post
            }
            queue.addLast(
                Request(
                    spec = spec,
                    origin = cleanOrigin,
                    config = config,
                    build = build,
                    entryModuleUrl = cleanEntry,
                    modules = modules,
                    timeoutMs = timeoutMs.coerceIn(5_000L, 45_000L),
                    result = result,
                ),
            )
            drainNext()
        }
    }

    fun destroy() {
        val cleanup = {
            destroyed = true
            finishActive(errorCode = "DESTROYED", errorMessage = "Activity destroyed")
            while (queue.isNotEmpty()) {
                val pending = queue.removeFirst()
                try {
                    pending.result.error("DESTROYED", "Activity destroyed", null)
                } catch (_: Throwable) {
                }
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            cleanup()
        } else {
            mainHandler.post(cleanup)
        }
    }

    private fun expectedHexLength(spec: Map<String, Any?>, field: String): Int {
        val rule = spec[field] as? Map<*, *> ?: return 64
        val len = (rule["hex_length"] as? Number)?.toInt() ?: 64
        return if (len in 2..512) len else 64
    }

    private fun isHexOfLength(value: String, expectedLength: Int): Boolean {
        if (value.length != expectedLength) return false
        return value.all { it in '0'..'9' || it in 'a'..'f' }
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun drainNext() {
        if (destroyed || activeRequest != null) return
        val req = queue.pollFirst() ?: return
        if (activity.isFinishing || activity.isDestroyed) {
            try {
                req.result.error("DESTROYED", "Activity is no longer active", null)
            } catch (_: Throwable) {
            }
            drainNext()
            return
        }

        val finished = AtomicBoolean(false)
        activeRequest = req
        activeFinished = finished

        val harnessUrl = "${req.origin}/__mangrin_key_harness__"
        val inputJson = JSONObject()
            .put("origin", req.origin)
            .put("config", req.config)
            .put("build", req.build)
            .put("entryModuleUrl", req.entryModuleUrl)
            .put("spec", JSONObject(req.spec))
            .toString()

        val signHexLen = expectedHexLength(req.spec, "sign_key")
        val dataHexLen = expectedHexLength(req.spec, "data_key")

        val normalizedModules = HashMap<String, ByteArray>(req.modules.size * 2)
        for ((url, source) in req.modules) {
            val bytes = source.toByteArray(StandardCharsets.UTF_8)
            normalizedModules[url] = bytes
            val hashIdx = url.indexOf('#')
            if (hashIdx > 0) {
                normalizedModules[url.substring(0, hashIdx)] = bytes
            }
        }
        val harnessBytes = HARNESS_HTML.toByteArray(StandardCharsets.UTF_8)
        val corsJsHeaders = mapOf(
            "Access-Control-Allow-Origin" to "*",
            "Cache-Control" to "no-store",
            "X-Content-Type-Options" to "nosniff",
        )
        val htmlHeaders = mapOf(
            "Cache-Control" to "no-store",
            "X-Content-Type-Options" to "nosniff",
        )

        val timeoutRunnable = Runnable {
            finishActive(
                errorCode = "timeout",
                errorMessage = "Timed out extracting signing keys in WebView",
            )
        }
        activeTimeout = timeoutRunnable
        mainHandler.postDelayed(timeoutRunnable, req.timeoutMs)

        try {
            val wv = WebView(activity)
            activeWebView = wv
            wv.layout(0, 0, 1, 1)
            wv.settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                allowFileAccess = false
                allowContentAccess = false
                loadsImagesAutomatically = false
                blockNetworkImage = true
                javaScriptCanOpenWindowsAutomatically = false
                setSupportMultipleWindows(false)
                mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                cacheMode = WebSettings.LOAD_NO_CACHE
            }

            wv.addJavascriptInterface(
                object {
                    @JavascriptInterface
                    fun getInputJson(): String = inputJson

                    @JavascriptInterface
                    fun onResult(jsonPayload: String) {
                        mainHandler.post {
                            if (activeFinished !== finished) return@post
                            try {
                                val parsed = JSONObject(jsonPayload)
                                val prefix = parsed.optString("prefix", "").trim()
                                val signHex = parsed.optString("sign_key_hex", "").trim().lowercase()
                                val dataHex = parsed.optString("data_key_hex", "").trim().lowercase()
                                if (prefix.isEmpty() ||
                                    !isHexOfLength(signHex, signHexLen) ||
                                    !isHexOfLength(dataHex, dataHexLen)
                                ) {
                                    finishActive(
                                        errorCode = "schema_error",
                                        errorMessage = "Extracted keys were incomplete or malformed",
                                    )
                                    return@post
                                }
                                finishActive(
                                    payload = mapOf(
                                        "prefix" to prefix,
                                        "sign_key_hex" to signHex,
                                        "data_key_hex" to dataHex,
                                    ),
                                )
                            } catch (e: Throwable) {
                                finishActive(
                                    errorCode = "schema_error",
                                    errorMessage = "Failed to parse extracted keys: ${e.message ?: e}",
                                )
                            }
                        }
                    }

                    @JavascriptInterface
                    fun onError(code: String, message: String) {
                        mainHandler.post {
                            if (activeFinished !== finished) return@post
                            finishActive(
                                errorCode = code.ifBlank { "schema_error" },
                                errorMessage = message.ifBlank { "Key extraction failed" },
                            )
                        }
                    }
                },
                "MangrinKeyBridge",
            )

            wv.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean = true

                override fun shouldInterceptRequest(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): WebResourceResponse {
                    val rawUrl = request?.url?.toString().orEmpty()
                    val cleanUrl = rawUrl.substringBefore('#')
                    if (cleanUrl == harnessUrl) {
                        return WebResourceResponse(
                            "text/html",
                            "utf-8",
                            200,
                            "OK",
                            htmlHeaders,
                            ByteArrayInputStream(harnessBytes),
                        )
                    }
                    val moduleBytes = normalizedModules[rawUrl] ?: normalizedModules[cleanUrl]
                    if (moduleBytes != null) {
                        return WebResourceResponse(
                            "application/javascript",
                            "utf-8",
                            200,
                            "OK",
                            corsJsHeaders,
                            ByteArrayInputStream(moduleBytes),
                        )
                    }
                    return WebResourceResponse(
                        "text/plain",
                        "utf-8",
                        403,
                        "Forbidden",
                        mapOf("Cache-Control" to "no-store"),
                        ByteArrayInputStream(ByteArray(0)),
                    )
                }

                override fun onRenderProcessGone(
                    view: WebView?,
                    detail: RenderProcessGoneDetail?,
                ): Boolean {
                    mainHandler.post {
                        if (activeFinished === finished) {
                            finishActive(
                                errorCode = "render_process_gone",
                                errorMessage = "WebView renderer stopped during key extraction",
                            )
                        }
                    }
                    return true
                }
            }

            wv.onResume()
            wv.resumeTimers()
            wv.loadUrl(harnessUrl)
        } catch (e: Throwable) {
            finishActive(
                errorCode = "webview_error",
                errorMessage = "Could not start WebView key extractor: ${e.message ?: e}",
            )
        }
    }

    private fun finishActive(
        payload: Map<String, Any>? = null,
        errorCode: String? = null,
        errorMessage: String? = null,
    ) {
        val req = activeRequest ?: return
        val finished = activeFinished ?: return
        if (!finished.compareAndSet(false, true)) return

        activeTimeout?.let { mainHandler.removeCallbacks(it) }
        activeTimeout = null
        activeRequest = null
        activeFinished = null

        val wv = activeWebView
        activeWebView = null
        if (wv != null) {
            try {
                wv.removeJavascriptInterface("MangrinKeyBridge")
                wv.stopLoading()
                wv.loadUrl("about:blank")
                wv.clearHistory()
                (wv.parent as? ViewGroup)?.removeView(wv)
                wv.removeAllViews()
                wv.destroy()
            } catch (_: Throwable) {
            }
        }

        try {
            if (payload != null) {
                req.result.success(payload)
            } else {
                req.result.error(errorCode ?: "schema_error", errorMessage ?: "Key extraction failed", null)
            }
        } catch (_: Throwable) {
        }

        if (!destroyed) {
            drainNext()
        }
    }

    companion object {
        private const val HARNESS_HTML = """
<!DOCTYPE html>
<html>
<head><meta charset="utf-8"><title>key-harness</title></head>
<body>
<script>
(function() {
  function fail(code, err) {
    try {
      MangrinKeyBridge.onError(code, String(err && err.message ? err.message : err));
    } catch (_) {}
  }

  function makeMemoryStorage() {
    var map = Object.create(null);
    return {
      getItem: function(k) { return Object.prototype.hasOwnProperty.call(map, k) ? map[k] : null; },
      setItem: function(k, v) { map[k] = String(v); },
      removeItem: function(k) { delete map[k]; },
      clear: function() { map = Object.create(null); },
      key: function(i) { return Object.keys(map)[i] || null; },
      get length() { return Object.keys(map).length; }
    };
  }

  function toHex(keyData) {
    var bytes = null;
    if (keyData instanceof ArrayBuffer) {
      bytes = new Uint8Array(keyData);
    } else if (ArrayBuffer.isView(keyData)) {
      bytes = new Uint8Array(keyData.buffer, keyData.byteOffset, keyData.byteLength);
    } else if (keyData && typeof keyData.length === 'number') {
      bytes = new Uint8Array(keyData);
    }
    if (!bytes || !bytes.length) return null;
    var out = '';
    for (var i = 0; i < bytes.length; i++) {
      out += bytes[i].toString(16).padStart(2, '0');
    }
    return out;
  }

  function matchesRule(entry, rule) {
    if (!entry || !rule) return false;
    var alg = String(rule.algorithm || '').toUpperCase();
    var usage = String(rule.usage || '').toLowerCase();
    var hexLen = Number(rule.hex_length) || 64;
    return entry.alg === alg && entry.usages.indexOf(usage) >= 0 && entry.hex.length === hexLen;
  }

  async function run() {
    if (!window.crypto || !window.crypto.subtle || typeof window.crypto.subtle.importKey !== 'function') {
      fail('unsupported', 'WebCrypto SubtleCrypto is unavailable in this WebView');
      return;
    }

    var input = JSON.parse(MangrinKeyBridge.getInputJson());
    var origin = String(input.origin || '').replace(/\/+$/, '');
    var spec = input.spec || {};
    var configGlobal = String(spec.config_global || '').trim();
    var buildGlobal = String(spec.build_global || '').trim();
    var probePath = String(spec.probe_path || '/');
    var probeQueryParam = String(spec.probe_query_param || '').trim();
    var probePrefixPattern = String(spec.probe_prefix_pattern || '^([^.]+)\\.');
    var signRule = spec.sign_key || { algorithm: 'HMAC', usage: 'sign', hex_length: 64 };
    var dataRule = spec.data_key || { algorithm: 'AES-GCM', usage: 'decrypt', hex_length: 64 };

    if (!probeQueryParam) {
      fail('schema_error', 'key_spec is missing probe_query_param');
      return;
    }

    if (configGlobal) window[configGlobal] = String(input.config || '');
    if (buildGlobal) window[buildGlobal] = String(input.build || '');

    try { Object.defineProperty(window, 'localStorage', { value: makeMemoryStorage(), configurable: true }); } catch (_) {}
    try { Object.defineProperty(window, 'sessionStorage', { value: makeMemoryStorage(), configurable: true }); } catch (_) {}

    window.fetch = async function() {
      return new Response('{}', {
        status: 200,
        headers: { 'content-type': 'application/json' }
      });
    };
    try { navigator.sendBeacon = function() { return true; }; } catch (_) {}

    var captured = [];
    function capture(format, keyData, algorithm, keyUsages) {
      try {
        if (String(format || '').toLowerCase() === 'raw') {
          var hex = toHex(keyData);
          if (hex) {
            var algName = (algorithm && typeof algorithm === 'object' ? algorithm.name : algorithm) || '';
            var usages = Array.isArray(keyUsages)
              ? keyUsages.map(function(u) { return String(u).toLowerCase(); })
              : Array.from(keyUsages || [], function(u) { return String(u).toLowerCase(); });
            captured.push({ alg: String(algName).toUpperCase(), hex: hex, usages: usages });
          }
        }
      } catch (_) {}
    }

    var subtleProto = (typeof SubtleCrypto !== 'undefined' && SubtleCrypto.prototype) ? SubtleCrypto.prototype : null;
    var patchedProto = false;
    if (subtleProto && typeof subtleProto.importKey === 'function') {
      var origProtoImport = subtleProto.importKey;
      try {
        subtleProto.importKey = async function(format, keyData, algorithm, extractable, keyUsages) {
          capture(format, keyData, algorithm, keyUsages);
          return origProtoImport.call(this, format, keyData, algorithm, extractable, keyUsages);
        };
        patchedProto = true;
      } catch (_) {}
    }

    if (!patchedProto) {
      var origImport = window.crypto.subtle.importKey;
      window.crypto.subtle.importKey = async function(format, keyData, algorithm, extractable, keyUsages) {
        capture(format, keyData, algorithm, keyUsages);
        return origImport.call(this, format, keyData, algorithm, extractable, keyUsages);
      };
    }

    var mod = await import(String(input.entryModuleUrl));
    var entries = Object.entries(mod);
    var prefixRegex;
    try {
      prefixRegex = new RegExp(probePrefixPattern);
    } catch (e) {
      fail('schema_error', 'Invalid probe_prefix_pattern in key_spec: ' + (e && e.message ? e.message : e));
      return;
    }
    var prefix = null;

    for (var i = 0; i < entries.length; i++) {
      var candidate = entries[i][1];
      if (typeof candidate !== 'function' || candidate.length !== 2) continue;
      try {
        var result = await candidate(
          { method: 'get', url: origin + probePath, headers: {} },
          function(cfg) { return cfg && cfg.url; }
        );
        var resUrl = result && result.url ? new URL(result.url, origin) : null;
        var token = resUrl ? resUrl.searchParams.get(probeQueryParam) : null;
        var match = token ? token.match(prefixRegex) : null;
        if (match && match[1]) {
          prefix = match[1];
          break;
        }
      } catch (_) {}
    }

    if (!prefix) {
      fail('schema_error', 'Could not locate signer export or key prefix');
      return;
    }

    var signKey = null;
    var dataKey = null;
    for (var j = 0; j < captured.length; j++) {
      var entry = captured[j];
      if (matchesRule(entry, signRule)) {
        signKey = entry;
      } else if (matchesRule(entry, dataRule)) {
        dataKey = entry;
      }
    }

    if (!signKey || !dataKey) {
      fail('schema_error', 'Could not capture required signing/decryption keys');
      return;
    }

    MangrinKeyBridge.onResult(JSON.stringify({
      prefix: prefix,
      sign_key_hex: signKey.hex,
      data_key_hex: dataKey.hex
    }));
  }

  run().catch(function(err) { fail('schema_error', err); });
})();
</script>
</body>
</html>
"""
    }
}
