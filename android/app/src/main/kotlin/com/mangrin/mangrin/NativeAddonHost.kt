// SPDX-License-Identifier: AGPL-3.0-or-later
package com.mangrin.mangrin

import android.content.Context
import android.os.Build
import android.system.Os
import dalvik.system.DexClassLoader
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.zip.ZipFile

/**
 * Independent, minimal Android host loader for Mangrin's official-only Mihon
 * runtime add-on (`mihon_runtime`).
 *
 * Completely isolated from the preloaded `DartotsuExtensionBridge` channel,
 * storage directories, and class loaders so both can run side by side without
 * conflicts.
 *
 * Security invariants enforced natively (defense-in-depth on top of Dart-side
 * Ed25519 signature verification):
 * - Refuses to load when Safe mode is active.
 * - Allowlists only the sole official-only pair (`mangrin_mihon` -> `mihon_runtime`).
 * - Rejects symlinks and staging paths outside the app's private cache directory.
 * - Streams SHA-256 verification while copying into app-private `noBackupFilesDir`.
 * - Locks the copied artifact to owner-read-only (`0400`, non-writable,
 *   non-executable, never world-readable) for Android 14+ DCL safety.
 * - Extracts ABI-matching native libraries with strict zip-slip protection and
 *   owner-only permissions (`0500`).
 */
class NativeAddonHost(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "manga.grin/native_addon_host"
        private const val ALLOWED_PARENT_PLUGIN_ID = "mangrin_mihon"
        private const val ALLOWED_ADDON_ID = "mihon_runtime"
        private const val ADDONS_DIR_NAME = "mangrin_addons"
        private const val OPT_DIR_NAME = "mangrin_addon_opt"
        private const val LIBS_DIR_NAME = "mangrin_addon_libs"
        private const val RUNTIME_ENTRY_CLASS = "com.mangrin.mihon.runtime.MangrinMihonRuntime"
        private const val MAX_NATIVE_LIB_BYTES = 128L * 1024L * 1024L
        private val SHA256_REGEX = Regex("^[a-fA-F0-9]{64}$")
        private val SAFE_VERSION_REGEX = Regex("^(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)(?:-(?:alpha|beta|rc)\\.(0|[1-9][0-9]*))?$")
    }

    private data class LoadedAddon(
        val addonId: String,
        val version: String,
        val sha256Hex: String,
        val classLoader: DexClassLoader,
        val artifactFile: File,
        val runtimeInstance: Any? = null,
    )

    private val loaded = ConcurrentHashMap<String, LoadedAddon>()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "loadVerifiedAddon" -> handleLoadVerifiedAddon(call, result)
            "invokeAddon" -> handleInvokeAddon(call, result)
            "getStatus" -> {
                val addonId = call.argument<String>("addonId") ?: ALLOWED_ADDON_ID
                val entry = loaded[addonId]
                if (entry == null) {
                    result.success(mapOf("loaded" to false))
                } else {
                    result.success(
                        mapOf(
                            "loaded" to true,
                            "addonId" to entry.addonId,
                            "version" to entry.version,
                            "sha256Hex" to entry.sha256Hex,
                        ),
                    )
                }
            }

            "unloadAddon" -> {
                val addonId = call.argument<String>("addonId") ?: ALLOWED_ADDON_ID
                loaded.remove(addonId)
                result.success(null)
            }

            "removeAddon" -> {
                val addonId = call.argument<String>("addonId") ?: ALLOWED_ADDON_ID
                loaded.remove(addonId)
                if (addonId == ALLOWED_ADDON_ID) {
                    deleteRecursively(File(context.noBackupFilesDir, "$ADDONS_DIR_NAME/$addonId"))
                    deleteRecursively(File(context.codeCacheDir, "$OPT_DIR_NAME/$addonId"))
                    deleteRecursively(File(context.codeCacheDir, "$LIBS_DIR_NAME/$addonId"))
                }
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    private fun handleLoadVerifiedAddon(call: MethodCall, result: MethodChannel.Result) {
        val safeMode = call.argument<Boolean>("safeMode") ?: false
        if (safeMode) {
            result.error("SAFE_MODE_ACTIVE", "Safe mode is enabled. Native add-ons cannot load.", null)
            return
        }

        val addonId = call.argument<String>("addonId")?.trim().orEmpty()
        val parentPluginId = call.argument<String>("parentPluginId")?.trim().orEmpty()
        if (addonId != ALLOWED_ADDON_ID || parentPluginId != ALLOWED_PARENT_PLUGIN_ID) {
            result.error(
                "ADDON_NOT_ALLOWED",
                "Only the verified official Mihon plugin may load the official Mihon add-on.",
                null,
            )
            return
        }

        val version = call.argument<String>("version")?.trim().orEmpty()
        if (!SAFE_VERSION_REGEX.matches(version)) {
            result.error("UNSAFE_PATH", "Invalid add-on version format.", null)
            return
        }

        val expectedSha = call.argument<String>("expectedSha256")?.trim()?.lowercase().orEmpty()
        if (!SHA256_REGEX.matches(expectedSha)) {
            result.error("INVALID_SHA256", "Expected SHA-256 digest must be 64 hex characters.", null)
            return
        }

        val stagingPath = call.argument<String>("stagingPath")?.trim().orEmpty()
        if (stagingPath.isEmpty()) {
            result.error("UNSAFE_PATH", "Missing staging path.", null)
            return
        }

        val stagingFile = try {
            resolveAndValidateStagingFile(stagingPath)
        } catch (e: SecurityException) {
            result.error("UNSAFE_PATH", e.message, null)
            return
        }

        val targetDir = File(context.noBackupFilesDir, "$ADDONS_DIR_NAME/$addonId/$version")
        if (!targetDir.exists() && !targetDir.mkdirs()) {
            result.error("HOST_ERROR", "Could not create private add-on directory.", null)
            return
        }
        val dst = File(targetDir, "$addonId.apk")
        val tmp = File(targetDir, "$addonId.apk.tmp")

        try {
            val actualSha = copyAndHash(stagingFile, tmp)
            if (!MessageDigest.isEqual(
                    actualSha.toByteArray(Charsets.US_ASCII),
                    expectedSha.toByteArray(Charsets.US_ASCII),
                )
            ) {
                tmp.delete()
                result.error("SHA256_MISMATCH", "Staged add-on hash did not match expected SHA-256.", null)
                return
            }

            if (dst.exists()) {
                dst.setWritable(true, true)
                dst.delete()
            }
            if (!tmp.renameTo(dst)) {
                tmp.delete()
                result.error("HOST_ERROR", "Could not finalize add-on file.", null)
                return
            }

            lockOwnerReadOnly(dst)

            val libDir = extractNativeLibsSafely(dst, addonId, version)
            val optDir = File(context.codeCacheDir, "$OPT_DIR_NAME/$addonId/$version").apply {
                mkdirs()
            }

            val classLoader = DexClassLoader(
                dst.absolutePath,
                optDir.absolutePath,
                libDir?.absolutePath,
                context.classLoader,
            )

            val runtimeInstance = tryInstantiateRuntime(classLoader)

            val entry = LoadedAddon(
                addonId = addonId,
                version = version,
                sha256Hex = actualSha,
                classLoader = classLoader,
                artifactFile = dst,
                runtimeInstance = runtimeInstance,
            )
            loaded[addonId] = entry

            result.success(
                mapOf(
                    "loaded" to true,
                    "addonId" to entry.addonId,
                    "version" to entry.version,
                    "sha256Hex" to entry.sha256Hex,
                    "runtimeBound" to (runtimeInstance != null),
                ),
            )
        } catch (e: SecurityException) {
            tmp.delete()
            result.error("UNSAFE_PATH", e.message ?: "Unsafe add-on archive.", null)
        } catch (e: Throwable) {
            tmp.delete()
            result.error("HOST_ERROR", e.message ?: "Failed to load add-on.", null)
        }
    }

    private fun tryInstantiateRuntime(classLoader: DexClassLoader): Any? {
        return try {
            val clazz = classLoader.loadClass(RUNTIME_ENTRY_CLASS)
            val instance = clazz.getDeclaredConstructor().newInstance()
            val initMethod = clazz.getMethod("initialize", Context::class.java)
            initMethod.invoke(instance, context)
            instance
        } catch (_: ClassNotFoundException) {
            null
        }
    }

    private fun handleInvokeAddon(call: MethodCall, result: MethodChannel.Result) {
        val safeMode = call.argument<Boolean>("safeMode") ?: false
        if (safeMode) {
            result.error("SAFE_MODE_ACTIVE", "Safe mode is enabled. Native add-ons cannot run.", null)
            return
        }
        val addonId = call.argument<String>("addonId")?.trim().orEmpty()
        val parentPluginId = call.argument<String>("parentPluginId")?.trim().orEmpty()
        if (addonId != ALLOWED_ADDON_ID || parentPluginId != ALLOWED_PARENT_PLUGIN_ID) {
            result.error("ADDON_NOT_ALLOWED", "Only the verified official Mihon plugin may call the add-on.", null)
            return
        }
        val method = call.argument<String>("method")?.trim().orEmpty()
        val argsJson = call.argument<String>("argsJson") ?: "{}"
        if (method.isEmpty()) {
            result.error("HOST_ERROR", "Missing add-on method name.", null)
            return
        }
        val entry = loaded[addonId]
        val runtime = entry?.runtimeInstance
        if (entry == null || runtime == null) {
            result.error("HOST_ERROR", "Mihon runtime add-on is not loaded or initialized.", null)
            return
        }
        Thread {
            try {
                val invokeMethod = runtime.javaClass.getMethod(
                    "invoke",
                    String::class.java,
                    String::class.java,
                )
                val response = invokeMethod.invoke(runtime, method, argsJson) as? String
                    ?: "{\"ok\":false,\"error\":\"Empty response\"}"
                android.os.Handler(android.os.Looper.getMainLooper()).post {
                    result.success(response)
                }
            } catch (e: Throwable) {
                val msg = e.cause?.message ?: e.message ?: "Add-on invocation failed."
                android.os.Handler(android.os.Looper.getMainLooper()).post {
                    result.error("HOST_ERROR", msg, null)
                }
            }
        }.start()
    }

    private fun resolveAndValidateStagingFile(rawPath: String): File {
        val candidate = File(rawPath)
        if (!candidate.exists() || !candidate.isFile) {
            throw SecurityException("Staging file does not exist.")
        }
        val cacheRoot = context.cacheDir.canonicalFile
        val resolved = candidate.canonicalFile
        // Reject symlinks or any path escaping the app-private cache directory.
        if (candidate.absolutePath != resolved.path && !isSymlinkFreeWithin(candidate, cacheRoot)) {
            throw SecurityException("Staging file must reside inside app cache without symlinks.")
        }
        if (!resolved.path.startsWith(cacheRoot.path + File.separator)) {
            throw SecurityException("Staging file must reside inside app-private cache.")
        }
        return resolved
    }

    private fun isSymlinkFreeWithin(file: File, root: File): Boolean {
        return try {
            val lstat = Os.lstat(file.absolutePath)
            val isSymlink = (lstat.st_mode and 0xF000) == 0xA000
            !isSymlink && file.canonicalFile.path.startsWith(root.path + File.separator)
        } catch (_: Throwable) {
            false
        }
    }

    private fun copyAndHash(src: File, dst: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(16 * 1024)
        FileInputStream(src).use { input ->
            FileOutputStream(dst).use { output ->
                while (true) {
                    val read = input.read(buffer)
                    if (read <= 0) break
                    digest.update(buffer, 0, read)
                    output.write(buffer, 0, read)
                }
                output.fd.sync()
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun lockOwnerReadOnly(file: File) {
        file.setReadable(false, false)
        file.setWritable(false, false)
        file.setExecutable(false, false)
        file.setReadable(true, true)
        try {
            Os.chmod(file.absolutePath, 0x100) // 0400 owner-read only
        } catch (_: Throwable) {
        }
    }

    private fun extractNativeLibsSafely(apkFile: File, addonId: String, version: String): File? {
        val primaryAbi = Build.SUPPORTED_ABIS.firstOrNull() ?: return null
        val prefix = "lib/$primaryAbi/"
        val outDir = File(context.codeCacheDir, "$LIBS_DIR_NAME/$addonId/$version")
        var extractedAny = false

        ZipFile(apkFile).use { zip ->
            val rootCanonical = outDir.canonicalFile
            val entries = zip.entries()
            while (entries.hasMoreElements()) {
                val entry = entries.nextElement()
                if (entry.isDirectory || !entry.name.startsWith(prefix) || !entry.name.endsWith(".so")) {
                    continue
                }
                val fileName = entry.name.removePrefix(prefix)
                if (fileName.isEmpty() || fileName.contains('/') || fileName.contains('\\') || fileName.contains("..")) {
                    throw SecurityException("Unsafe native library entry in add-on archive.")
                }
                if (!outDir.exists() && !outDir.mkdirs()) {
                    throw IllegalStateException("Could not create native lib directory.")
                }
                val outFile = File(outDir, fileName)
                if (!outFile.canonicalFile.path.startsWith(rootCanonical.path + File.separator)) {
                    throw SecurityException("Native library entry escaped target directory.")
                }
                var written = 0L
                val buf = ByteArray(16 * 1024)
                zip.getInputStream(entry).use { input ->
                    FileOutputStream(outFile).use { output ->
                        while (true) {
                            val read = input.read(buf)
                            if (read <= 0) break
                            written += read
                            if (written > MAX_NATIVE_LIB_BYTES) {
                                outFile.delete()
                                throw SecurityException("Native library entry exceeds maximum allowed size.")
                            }
                            output.write(buf, 0, read)
                        }
                        output.fd.sync()
                    }
                }
                outFile.setReadable(false, false)
                outFile.setWritable(false, false)
                outFile.setExecutable(false, false)
                outFile.setReadable(true, true)
                outFile.setExecutable(true, true)
                try {
                    Os.chmod(outFile.absolutePath, 0x140) // 0500 owner read+execute only
                } catch (_: Throwable) {
                }
                extractedAny = true
            }
        }
        return if (extractedAny) outDir else null
    }

    private fun deleteRecursively(file: File) {
        if (!file.exists()) return
        if (file.isDirectory) {
            file.listFiles()?.forEach { deleteRecursively(it) }
        }
        file.setWritable(true, true)
        file.delete()
    }

    fun destroy() {
        loaded.clear()
    }
}
