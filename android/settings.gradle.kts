pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
    id("org.jetbrains.kotlin.jvm") version "2.4.20" apply false
}

include(":app")

val bridgeCommonDir = file("../.dart_tool/package_config.json").let { cfg ->
    if (cfg.exists()) {
        val match = Regex("\"name\"\\s*:\\s*\"dartotsu_extension_bridge\"[\\s\\S]*?\"rootUri\"\\s*:\\s*\"file://([^\"]+)\"")
            .find(cfg.readText())
        val rootPath = match?.groupValues?.getOrNull(1)
        if (rootPath != null) File(rootPath, "runtimeManager/libraries/common") else null
    } else null
}
if (bridgeCommonDir != null && bridgeCommonDir.exists()) {
    include(":dartotsu_common")
    project(":dartotsu_common").projectDir = bridgeCommonDir
}
