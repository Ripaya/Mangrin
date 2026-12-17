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
    if (project.name != "app") {
        afterEvaluate {
            extensions.findByName("android")?.let { androidExt ->
                try {
                    androidExt.javaClass
                        .getMethod("setNdkVersion", String::class.java)
                        .invoke(androidExt, "30.0.16248370")
                    androidExt.javaClass
                        .getMethod("setBuildToolsVersion", String::class.java)
                        .invoke(androidExt, "37.0.0")
                } catch (_: NoSuchMethodException) {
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
