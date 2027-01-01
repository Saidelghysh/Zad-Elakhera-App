plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.saidelghysh.zad_elakhera"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.saidelghysh.zad_elakhera"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs {
            // Compress native libraries in the APK so the direct-download
            // file stays below the browser upload size limit. All ABIs are
            // kept; Android extracts the libraries at install time.
            useLegacyPackaging = true
        }
    }

    // Release signing: the SAME persistent key that signs the published
    // app (CI fingerprint guard verifies SHA-256 C4FC31A0...DF72 before any
    // publish), supplied through environment variables by CI secrets:
    // KEYSTORE_PASSWORD / KEY_ALIAS / KEY_PASSWORD with the keystore decoded
    // to android/app/upload-keystore.jks. The key itself is never committed.
    // When the key is absent (local checkout without secrets) the release
    // build falls back to debug signing for testing only; such a build
    // cannot install over the published app and CI blocks publishing it.
    // Play step when registering: upload an AAB signed with this same key
    // (or enrol in Play App Signing using this key as the upload key) so
    // existing installs keep updating in place.
    val releaseKeystore = file("upload-keystore.jks")
    val hasReleaseSigning = releaseKeystore.exists() &&
        !System.getenv("KEYSTORE_PASSWORD").isNullOrEmpty() &&
        !System.getenv("KEY_ALIAS").isNullOrEmpty() &&
        !System.getenv("KEY_PASSWORD").isNullOrEmpty()

    signingConfigs {
        create("release") {
            if (hasReleaseSigning) {
                storeFile = releaseKeystore
                storePassword = System.getenv("KEYSTORE_PASSWORD")
                keyAlias = System.getenv("KEY_ALIAS")
                keyPassword = System.getenv("KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // R8 minification was previously injected by CI at build time;
            // keep it explicit here and add resource shrinking. Runtime-
            // referenced resources (drawable/ic_stat_zad, raw adhan sounds,
            // widget layout) are protected by res/raw/keep.xml, and
            // manifest receivers/widget by proguard-rules.pro. Signing is
            // unchanged, so install-over updates are unaffected.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = signingConfigs.getByName(
                if (hasReleaseSigning) "release" else "debug"
            )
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
