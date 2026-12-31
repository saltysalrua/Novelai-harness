import org.gradle.api.GradleException
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 正式签名配置：android/key.properties 存在且字段完整时启用（CI 由 Secrets 生成，本地可自行创建）；
// 仅在未提供 android/key.properties 且未启用 requireReleaseSigning=true 时允许本地回退 debug 签名；
// 若已配置 android/key.properties 但字段缺失/keystore 路径无效，或启用了 requireReleaseSigning=true
// 且签名不完整，则禁止静默回退 debug 签名并使 release 构建明确失败。
val requireReleaseSigning =
    findProperty("requireReleaseSigning")?.toString()?.equals("true", ignoreCase = true) == true
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasKeystorePropertiesFile = keystorePropertiesFile.exists()
if (hasKeystorePropertiesFile) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}
val releaseStoreFilePath = keystoreProperties.getProperty("storeFile")?.trim().orEmpty()
val releaseStorePassword = keystoreProperties.getProperty("storePassword").orEmpty()
val releaseKeyAlias = keystoreProperties.getProperty("keyAlias")?.trim().orEmpty()
val releaseKeyPassword = keystoreProperties.getProperty("keyPassword").orEmpty()
val releaseStoreFile = if (releaseStoreFilePath.isNotEmpty()) file(releaseStoreFilePath) else null
val releaseSigningErrors = buildList {
    if (!hasKeystorePropertiesFile) {
        add("android/key.properties does not exist")
    } else {
        if (releaseStoreFilePath.isEmpty()) add("missing or empty 'storeFile'")
        if (releaseStorePassword.isEmpty()) add("missing or empty 'storePassword'")
        if (releaseKeyAlias.isEmpty()) add("missing or empty 'keyAlias'")
        if (releaseKeyPassword.isEmpty()) add("missing or empty 'keyPassword'")
        if (releaseStoreFile != null && !releaseStoreFile.isFile) {
            add("keystore file not found at '${releaseStoreFile.path}'")
        }
    }
}
val hasCompleteReleaseSigning = releaseSigningErrors.isEmpty()

if (requireReleaseSigning && !hasCompleteReleaseSigning) {
    throw GradleException(
        "Release signing is required (requireReleaseSigning=true), but configuration is invalid: " +
            releaseSigningErrors.joinToString("; "),
    )
}

if (hasKeystorePropertiesFile && !hasCompleteReleaseSigning) {
    gradle.taskGraph.whenReady {
        val runsReleaseTask = allTasks.any { it.name.contains("release", ignoreCase = true) }
        if (runsReleaseTask) {
            throw GradleException(
                "android/key.properties is present, but release signing configuration is invalid: " +
                    releaseSigningErrors.joinToString("; ") +
                    ". Refusing to fall back to debug signing.",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
        allWarningsAsErrors.set(true)
    }
}

android {
    namespace = "com.novelai.harness.novelai_harness"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    lint {
        abortOnError = true
        checkReleaseBuilds = true
        warningsAsErrors = false
        checkDependencies = false
        textReport = true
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
                storeFile = releaseStoreFile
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
                when {
                    hasCompleteReleaseSigning -> signingConfigs.getByName("release")
                    !hasKeystorePropertiesFile && !requireReleaseSigning ->
                        // 仅在本地未配置 key.properties 且未启用 requireReleaseSigning 时回退 debug 密钥
                        signingConfigs.getByName("debug")
                    else -> null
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
