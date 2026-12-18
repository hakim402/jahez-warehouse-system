plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val pushSettings = listOf("JAHEZ_XIAOMI_APP_ID", "JAHEZ_XIAOMI_APP_KEY", "JAHEZ_XIAOMI_CHANNEL_ID")
    .associateWith { providers.gradleProperty(it).orElse(providers.environmentVariable(it)).orNull.orEmpty() }
val mainlandPush = pushSettings.values.any { it.isNotBlank() }
require(!mainlandPush || pushSettings.values.all { it.matches(Regex("[A-Za-z0-9_.-]+")) }) {
    "Configure the Xiaomi client app ID, app key and channel ID together."
}

dependencies {
    if (mainlandPush) implementation("com.umeng.umsdk:xiaomi-push:7.12.4")
}

android {
    sourceSets.getByName("main") {
        java.srcDir(if (mainlandPush) "src/mainland/java" else "src/standard/java")
    }

    if (mainlandPush) {
        for (variant in listOf("debug", "release", "profile")) {
            // main already declares the development overlays’ INTERNET permission.
            sourceSets.maybeCreate(variant).manifest.srcFile("src/mainland/AndroidManifest.xml")
        }
    }
    namespace = "online.jahez.worker_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    buildFeatures { resValues = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        pushSettings.forEach { (key, value) -> resValue("string", key.lowercase(), value) }
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "online.jahez.worker_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
