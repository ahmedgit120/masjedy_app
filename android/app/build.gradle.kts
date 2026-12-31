import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing credentials live ONLY in android/key.properties
// (git-ignored, never committed). See android/key.properties.example
// and docs/android-signing.md. Without that file, release builds
// fall back to the debug key for local testing only and must NOT
// be uploaded to Google Play.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseSigning = keystorePropertiesFile.exists()
if (hasReleaseSigning) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.masjedy.app"
    // Explicit 36, not flutter.compileSdkVersion (decided in the
    // isolated tree 2026-12-22): locked sqflite_android 2.4.2+3
    // declares compileSdk 36 and references
    // Build.VERSION_CODES.BAKLAVA (API 36). The repo app value
    // (flutter.compileSdkVersion) already equalled 36; the build
    // broke because android/build.gradle.kts forced 35 on plugin
    // subprojects. Pinning the number here stops a Flutter-default
    // change from silently moving it; the root file forces the
    // same 36 on plugins. compileSdk is compile-time only;
    // targetSdk below is the runtime-behaviour decision.
    compileSdk = 36
    buildToolsVersion = "35.0.0"
    ndkVersion = "29.0.14033849"

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Final application ID, approved by Ahmed 2026-12-31,
        // matching the iOS bundle ID. Immutable after first
        // Google Play publication.
        applicationId = "com.masjedy.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                // Local test builds only. A debug-signed release
                // must never be uploaded to Google Play.
                signingConfigs.getByName("debug")
            }
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // TimeChangeReceiver compile classpath: workmanager_android declares
    // androidx.work as `implementation` (runtime-only for the app module),
    // so the receiver cannot compile without this. Version matches
    // the locked workmanager_android 0.9.2 dependency (2.11.2); no new runtime
    // artifact enters the APK/AAB.
    implementation("androidx.work:work-runtime:2.11.2")
}

flutter {
    source = "../.."
}
