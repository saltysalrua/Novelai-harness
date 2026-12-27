import org.gradle.api.GradleException
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 正式签名配置：android/key.properties 存在且字段完整时启用（CI 由 Secrets 生成，本地可自行创建）；
// 当 Gradle 属性 requireReleaseSigning=true（如 CI 正式/预发布构建通过 ORG_GRADLE_PROJECT_requireReleaseSigning=true 传入）
// 且签名配置缺失或不完整时立即失败，禁止静默回退 debug 签名。
val requireReleaseSigning =
    findProperty("requireReleaseSigning")?.toString()?.equals("true", ignoreCase = true) == true
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasKeystorePropertiesFile = keystorePropertiesFile.exists()
if (hasKeystorePropertiesFile) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}
val releaseStoreFilePath = keystoreProperties.getProperty("storeFile")?.trim().orEmpty()
val releaseStorePassword = keystoreProperties.getProperty("storePassword")?.trim().orEmpty()
val releaseKeyAlias = keystoreProperties.getProperty("keyAlias")?.trim().orEmpty()
val releaseKeyPassword = keystoreProperties.getProperty("keyPassword")?.trim().orEmpty()
val hasCompleteReleaseSigning =
    hasKeystorePropertiesFile &&
        releaseStoreFilePath.isNotEmpty() &&
        releaseStorePassword.isNotEmpty() &&
        releaseKeyAlias.isNotEmpty() &&
        releaseKeyPassword.isNotEmpty() &&
        file(releaseStoreFilePath).exists()

if (requireReleaseSigning && !hasCompleteReleaseSigning) {
    throw GradleException(
        "Release signing is required (requireReleaseSigning=true), but android/key.properties " +
            "or required keystore fields (storeFile, storePassword, keyAlias, keyPassword) / keystore file are missing."
    )
}

android {
    namespace = "com.novelai.harness.novelai_harness"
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
        applicationId = "com.novelai.harness.novelai_harness"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasCompleteReleaseSigning) {
            create("release") {
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
                storeFile = file(releaseStoreFilePath)
                storePassword = releaseStorePassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig =
                if (hasCompleteReleaseSigning) {
                    signingConfigs.getByName("release")
                } else {
                    // 本地开发未配置签名且未启用 requireReleaseSigning 时回退 debug 密钥
                    signingConfigs.getByName("debug")
                }
        }
    }

    packaging {
        jniLibs {
            // 侧载分包场景启用传统压缩打包，将 libapp.so / libflutter.so / libsqlite3.so
            // 以 Deflate 压缩存进 APK，单包下载体积可减少约 15 MB。
            useLegacyPackaging = true
        }
        resources {
            excludes += setOf(
                "DebugProbesKt.bin",
                "META-INF/*.kotlin_module",
                "META-INF/LICENSE*",
                "META-INF/NOTICE*",
            )
        }
    }
}

flutter {
    source = "../.."
}
