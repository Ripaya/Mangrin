allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    if (project.name == "dartotsu_common") {
        afterEvaluate {
            extensions.findByType(org.gradle.api.plugins.JavaPluginExtension::class.java)
                ?.toolchain
                ?.languageVersion
                ?.set(org.gradle.jvm.toolchain.JavaLanguageVersion.of(21))
            tasks.withType(JavaCompile::class.java).configureEach {
                sourceCompatibility = "17"
                targetCompatibility = "17"
            }
            tasks.configureEach {
                if (name == "compileKotlin") {
                    try {
                        val opts = javaClass.getMethod("getCompilerOptions").invoke(this)
                        val jvmTargetProp = opts.javaClass.getMethod("getJvmTarget").invoke(opts)
                        val targetClass = Class.forName("org.jetbrains.kotlin.gradle.dsl.JvmTarget")
                        val jvm17 = targetClass.getField("JVM_17").get(null)
                        jvmTargetProp.javaClass.getMethod("set", Any::class.java).invoke(jvmTargetProp, jvm17)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }
    if (project.name == "dartotsu_extension_bridge") {
        afterEvaluate {
            val commonProj = rootProject.findProject(":dartotsu_common")
            if (commonProj != null) {
                tasks.findByName("buildCommonJar")?.enabled = false
                val targetJar = project.file("../runtimeManager/libraries/common/build/libs/common-1.0.jar")
                val copyCommon = tasks.register<Copy>("copyCommonJarFromSubproject") {
                    dependsOn(commonProj.tasks.named("jar"))
                    from(commonProj.layout.buildDirectory.dir("libs"))
                    include("*.jar")
                    into(targetJar.parentFile)
                    rename { "common-1.0.jar" }
                }
                tasks.configureEach {
                    if (name.startsWith("compile") || name == "preBuild") {
                        dependsOn(copyCommon)
                    }
                }
                rootProject.project(":app").tasks.configureEach {
                    if (name == "preBuild" ||
                        name.startsWith("check") ||
                        name.startsWith("merge") ||
                        name.startsWith("minify") ||
                        name.startsWith("dex") ||
                        name.contains("Dependencies") ||
                        name.contains("Metadata") ||
                        name.contains("Classes")
                    ) {
                        dependsOn(copyCommon)
                    }
                }
            }
        }
    }
    if (project.name != "app" && project.name != "dartotsu_common") {
        pluginManager.withPlugin("com.android.library") {
            extensions.findByName("android")?.let { androidExt ->
                try {
                    val getNs = androidExt.javaClass.getMethod("getNamespace")
                    val currentNs = getNs.invoke(androidExt) as? String
                    if (currentNs.isNullOrBlank()) {
                        val manifest = file("src/main/AndroidManifest.xml")
                        val pkg = if (manifest.exists()) {
                            Regex("package=\"([^\"]+)\"")
                                .find(manifest.readText())
                                ?.groupValues
                                ?.getOrNull(1)
                        } else null
                        val fallbackNs = pkg ?: "com.mangrin.plugin.${project.name.replace('-', '_')}"
                        androidExt.javaClass
                            .getMethod("setNamespace", String::class.java)
                            .invoke(androidExt, fallbackNs)
                    }
                } catch (_: Exception) {
                }
            }
        }
        afterEvaluate {
            extensions.findByName("android")?.let { androidExt ->
                try {
                    androidExt.javaClass
                        .getMethod("setNdkVersion", String::class.java)
                        .invoke(androidExt, "30.0.16248370")
                    androidExt.javaClass
                        .getMethod("setBuildToolsVersion", String::class.java)
                        .invoke(androidExt, "37.0.0")
                    androidExt.javaClass
                        .getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                        .invoke(androidExt, 37)
                    val compileOpts = androidExt.javaClass.getMethod("getCompileOptions").invoke(androidExt)
                    compileOpts.javaClass
                        .getMethod("setSourceCompatibility", JavaVersion::class.java)
                        .invoke(compileOpts, JavaVersion.VERSION_17)
                    compileOpts.javaClass
                        .getMethod("setTargetCompatibility", JavaVersion::class.java)
                        .invoke(compileOpts, JavaVersion.VERSION_17)
                } catch (_: Exception) {
                }
            }
            tasks.withType(JavaCompile::class.java).configureEach {
                sourceCompatibility = "17"
                targetCompatibility = "17"
            }
            tasks.configureEach {
                if (name.startsWith("compile") && name.endsWith("Kotlin")) {
                    try {
                        val opts = javaClass.getMethod("getCompilerOptions").invoke(this)
                        val jvmTargetProp = opts.javaClass.getMethod("getJvmTarget").invoke(opts)
                        val targetClass = Class.forName("org.jetbrains.kotlin.gradle.dsl.JvmTarget")
                        val jvm17 = targetClass.getField("JVM_17").get(null)
                        jvmTargetProp.javaClass.getMethod("set", Any::class.java).invoke(jvmTargetProp, jvm17)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
