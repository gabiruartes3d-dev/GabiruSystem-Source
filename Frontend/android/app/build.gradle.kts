plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val gabiruKeystorePath = System.getenv("GABIRU_KEYSTORE_PATH")
val gabiruKeystorePassword = System.getenv("GABIRU_KEYSTORE_PASSWORD")
val gabiruKeyAlias = System.getenv("GABIRU_KEY_ALIAS") ?: "gabiru-release"
val gabiruKeyPassword = System.getenv("GABIRU_KEY_PASSWORD")
val gabiruSigningConfigured = listOf(
    gabiruKeystorePath,
    gabiruKeystorePassword,
    gabiruKeyPassword,
).all { !it.isNullOrBlank() }

android {
    namespace = "br.com.gabiru.gabiru_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "br.com.gabiru.gabiru_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (gabiruSigningConfigured) {
            create("gabiruRelease") {
                storeFile = file(gabiruKeystorePath!!)
                storePassword = gabiruKeystorePassword
                keyAlias = gabiruKeyAlias
                keyPassword = gabiruKeyPassword
            }
        }
    }

    flavorDimensions += "distribution"
    productFlavors {
        create("direct") {
            dimension = "distribution"
            applicationIdSuffix = ""
        }
        create("play") {
            dimension = "distribution"
        }
    }

    buildTypes {
        release {
            if (!gabiruSigningConfigured) {
                throw GradleException(
                    "Assinatura release ausente. Configure GABIRU_KEYSTORE_PATH, " +
                        "GABIRU_KEYSTORE_PASSWORD e GABIRU_KEY_PASSWORD."
                )
            }
            signingConfig = signingConfigs.getByName("gabiruRelease")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
