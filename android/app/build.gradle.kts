import java.io.File
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseStoreFilePath = providers.environmentVariable("ANDROID_RELEASE_STORE_FILE")
    .orNull
    ?.takeIf { it.isNotBlank() }
val releaseStorePassword = providers.environmentVariable("ANDROID_RELEASE_STORE_PASSWORD")
    .orNull
    ?.takeIf { it.isNotBlank() }
val releaseKeyAlias = providers.environmentVariable("ANDROID_RELEASE_KEY_ALIAS")
    .orNull
    ?.takeIf { it.isNotBlank() }
val releaseKeyPassword = providers.environmentVariable("ANDROID_RELEASE_KEY_PASSWORD")
    .orNull
    ?.takeIf { it.isNotBlank() }
val releaseKeystoreFile = releaseStoreFilePath?.let { File(it) }
val releaseKeystoreIsUsable =
    releaseKeystoreFile?.let { it.isAbsolute && it.isFile } == true
val releaseSigningConfigured =
    listOf(
        releaseStoreFilePath,
        releaseStorePassword,
        releaseKeyAlias,
        releaseKeyPassword,
    ).all { !it.isNullOrBlank() } &&
        releaseKeystoreIsUsable

val releaseArtifactRequested = gradle.startParameter.taskNames.any { taskName ->
    val task = taskName.substringAfterLast(':')
    task in setOf("assemble", "build", "bundle", "assembleRelease", "bundleRelease") ||
        task.startsWith("packageRelease") ||
        task.startsWith("signRelease")
}
if (releaseArtifactRequested && !releaseSigningConfigured) {
    throw GradleException(
        "Release signing is not configured. Set "
            + "ANDROID_RELEASE_STORE_FILE (absolute path to an existing "
            + "keystore), ANDROID_RELEASE_STORE_PASSWORD, "
            + "ANDROID_RELEASE_KEY_ALIAS, and "
            + "ANDROID_RELEASE_KEY_PASSWORD before building a release APK "
            + "or app bundle. Keep the keystore and credentials private; "
            + "see the Android release signing section in README.md.",
    )
}

android {
    namespace = "com.aiproductivity.ai_personal_productivity_assistant"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.aiproductivity.ai_personal_productivity_assistant"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            storeFile = releaseKeystoreFile
            storePassword = releaseStorePassword
            keyAlias = releaseKeyAlias
            keyPassword = releaseKeyPassword
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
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
