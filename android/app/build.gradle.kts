plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.mosques_app"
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
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.mosques_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
