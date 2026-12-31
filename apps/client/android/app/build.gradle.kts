plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.voxtower.voxtower"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.voxtower.voxtower"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Keep one versionCode for the universal APK and each directly distributed APK.
    // --target-platform selects the Flutter engine but AARs still supply other ABIs.
    val appAbi = mapOf(
        "android-arm64" to "arm64-v8a",
        "android-arm" to "armeabi-v7a",
        "android-x64" to "x86_64"
    )[project.findProperty("target-platform")?.toString()]
    if (appAbi != null) {
        packaging {
            jniLibs {
                listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86")
                    .filterNot { it == appAbi }
                    .forEach { excludes += "**/$it/*.so" }
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("../../native/CMakeLists.txt")
            version = "3.22.1"
        }
    }
    sourceSets.getByName("main").assets.srcDir("../../native/notices")
    buildTypes {
        release {
            // Intermediate package only. Build-Android.ps1 signs distributed APKs
            // with the release lineage and verifies them before packaging.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
    // Same native SDK provided at runtime by flutter_webrtc.
    compileOnly("io.github.webrtc-sdk:android:150.7871.10")
}
