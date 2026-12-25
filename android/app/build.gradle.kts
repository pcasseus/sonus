import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Sonus 1.7 audio QA: the QA-only PCM capture (docs/sonus-1.7/
// SONUS_1_7_AUDIO_CAPTURE_QA.md) is compiled in only for the qa flavor and
// only when asked: `--dart-define=SONUS_PCM_CAPTURE=true` (Flutter passes
// dart-defines to Gradle base64-encoded) or `-PsonusPcmCapture=true`. The
// prod flavor's BuildConfig field is always false and its source set has
// no capture code (src/prod/kotlin/.../PcmCaptureGate.kt).
val sonusPcmCapture: Boolean = run {
    val property = project.findProperty("sonusPcmCapture")?.toString() == "true"
    val defines = project.findProperty("dart-defines")?.toString().orEmpty()
        .split(",")
        .filter { it.isNotBlank() }
        .mapNotNull { define: String -> runCatching { String(Base64.getDecoder().decode(define)) }.getOrNull() }
    property || "SONUS_PCM_CAPTURE=true" in defines
}

android {
    namespace = "com.sonus.sonus_next"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.sonus.sonus_next"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Sonus 1.7 AutoLyrics (AL3): the on-device recogniser,
        // libsonus_asr.so (whisper.cpp, CPU only; src/main/cpp). Built for
        // 64-bit ARM phones and the x86_64 emulator only: on any other ABI
        // the library is absent and AutoLyrics has no engine.
        externalNativeBuild {
            cmake {
                abiFilters("arm64-v8a", "x86_64")
                targets("sonus_asr")
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    // Two installs of Sonus (App Update 1.2 device QA):
    // - prod: the app as it has always been, com.sonus.sonus_next;
    // - qa: com.sonus.sonus_next.qa, "Sonus QA", beside it. A separate package
    //   has its own database, preferences, artwork and sign-in state, so QA
    //   can never touch the real library. tool/build-qa.ps1 builds it with no
    //   account settings, so it has no cloud at all.
    flavorDimensions += "distribution"
    productFlavors {
        create("prod") {
            dimension = "distribution"
            manifestPlaceholders["appLabel"] = "Sonus"
            // Never true in prod, whatever the build is asked for.
            buildConfigField("boolean", "SONUS_PCM_CAPTURE", "false")
        }
        create("qa") {
            dimension = "distribution"
            applicationIdSuffix = ".qa"
            manifestPlaceholders["appLabel"] = "Sonus QA"
            buildConfigField("boolean", "SONUS_PCM_CAPTURE", sonusPcmCapture.toString())
        }
    }

    buildFeatures {
        // For SONUS_PCM_CAPTURE above.
        buildConfig = true
    }

    testOptions {
        unitTests.all { test ->
            // App Update 1.7 F2: offline mixer renders (WAV evidence) are
            // written only when asked: -PsonusMixEvidenceDir=<folder>.
            project.findProperty("sonusMixEvidenceDir")?.let {
                test.systemProperty("sonus.mixEvidenceDir", it.toString())
            }
        }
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

dependencies {
    // App Update 1.7 Audio Lab (F0-1): JVM unit tests for the audio decode
    // pipeline (src/test). Test-only; nothing is added to the app itself.
    testImplementation("junit:junit:4.13.2")

    // App Update 1.7 (F2, plan §1 / feasibility C2): the two-deck mix engine
    // builds ExoPlayer decks with its own AudioSink, so the app compiles
    // against Media3 directly. Pinned to the 1.4.1 that just_audio already
    // ships in this build, so no new library enters the APK.
    implementation("androidx.media3:media3-exoplayer:1.4.1")

    // Sonus 1.7 AutoLyrics: automatic recognition that survives the app
    // being closed (SONUS_1_7_AUTOLYRICS_AL5.md §11). WorkManager is
    // Apache-2.0 and the platform's supported way to run deferrable work
    // under charging/storage constraints; it needs no network, notification
    // or runtime permission. Plain Worker only (no -ktx/coroutines).
    implementation("androidx.work:work-runtime:2.9.1")
}
