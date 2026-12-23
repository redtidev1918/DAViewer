allprojects {
    repositories {
        google()
        // Prefer Google's Maven Central mirror to avoid HTTP 429 rate limits on
        // shared GitHub Actions runners.
        maven {
            name = "GoogleMavenCentralMirror"
            url = uri("https://maven-central.storage-download.googleapis.com/maven2/")
        }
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
    project.evaluationDependsOn(":app")
}
subprojects {
    if (project.name == "fvp") {
        // fvp is only used as the desktop video_player backend; Android uses
        // video_player_android (ExoPlayer) and excludes all fvp/mdk .so files
        // in app/build.gradle.kts. Skipping its CMake/native tasks avoids
        // downloading NDK/CMake and mdk-sdk-android.7z from SourceForge.
        tasks.configureEach {
            val taskName = name
            if (
                taskName.startsWith("configureCMake") ||
                taskName.startsWith("buildCMake") ||
                taskName.startsWith("externalNativeBuild")
            ) {
                enabled = false
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
