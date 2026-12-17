import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val dartDefines = mutableMapOf<String, String>()
if (project.hasProperty("dart-defines")) {
    project.property("dart-defines")
        .toString()
        .split(",")
        .filter { it.isNotBlank() }
        .forEach { encoded ->
            val decoded = String(Base64.getDecoder().decode(encoded), Charsets.UTF_8)
            val separatorIndex = decoded.indexOf('=')
            if (separatorIndex > 0) {
                val key = decoded.substring(0, separatorIndex)
                val value = decoded.substring(separatorIndex + 1)
                dartDefines[key] = value
            }
        }
}
val facebookAppId = dartDefines["FACEBOOK_APP_ID"]?.trim().orEmpty()
val facebookClientToken = dartDefines["FACEBOOK_CLIENT_TOKEN"]?.trim().orEmpty()
val facebookConfigured = facebookAppId.isNotEmpty() && facebookClientToken.isNotEmpty()

android {
    namespace = "tn.paniermalin.panier_malin"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Requis par flutter_local_notifications (alertes de budget, gestion 5).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        resValues = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "tn.paniermalin.panier_malin"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        resValue("string", "facebook_app_id", facebookAppId)
        resValue("string", "facebook_client_token", facebookClientToken)
        resValue(
            "string",
            "fb_login_protocol_scheme",
            if (facebookAppId.isNotEmpty()) "fb$facebookAppId" else "fb0",
        )
        manifestPlaceholders["facebookAutoInitEnabled"] =
            if (facebookConfigured) "true" else "false"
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
