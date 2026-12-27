plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "net.endlessnet.endlessnet_client_ui"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"
    packaging.jniLibs.useLegacyPackaging = true
    packaging.jniLibs.excludes += "**/libendlessnet_rdp.so"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "net.endlessnet.endlessnet_client_ui"
        minSdk = 28
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val releaseKeystore = providers.environmentVariable("ENDLESSNET_ANDROID_KEYSTORE").orNull
    if (releaseKeystore != null) {
        signingConfigs.create("endlessnetRelease") {
            storeFile = file(releaseKeystore)
            storePassword = providers.environmentVariable("ENDLESSNET_ANDROID_STORE_PASSWORD").get()
            keyAlias = providers.environmentVariable("ENDLESSNET_ANDROID_KEY_ALIAS").get()
            keyPassword = providers.environmentVariable("ENDLESSNET_ANDROID_KEY_PASSWORD").get()
        }
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("endlessnetRelease")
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
