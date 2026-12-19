import java.io.FileInputStream
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.isFile) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}

fun resolveSigningValue(propertyName: String, envName: String): String? {
    val fromFile = keystoreProperties.getProperty(propertyName)?.trim()
    if (!fromFile.isNullOrEmpty()) {
        return fromFile
    }
    val fromEnv = System.getenv(envName)?.trim()
    if (!fromEnv.isNullOrEmpty()) {
        return fromEnv
    }
    return null
}

val releaseStoreFilePath = resolveSigningValue("storeFile", "METRICASG_KEYSTORE_PATH")
val releaseStorePassword = resolveSigningValue("storePassword", "METRICASG_KEYSTORE_PASSWORD")
val releaseKeyAlias = resolveSigningValue("keyAlias", "METRICASG_KEY_ALIAS")
val releaseKeyPassword = resolveSigningValue("keyPassword", "METRICASG_KEY_PASSWORD")
val releaseStoreFile = releaseStoreFilePath?.let { rootProject.file(it) }

val missingReleaseSigningFields = buildList {
    if (releaseStoreFilePath == null) add("storeFile / METRICASG_KEYSTORE_PATH")
    if (releaseStorePassword == null) add("storePassword / METRICASG_KEYSTORE_PASSWORD")
    if (releaseKeyAlias == null) add("keyAlias / METRICASG_KEY_ALIAS")
    if (releaseKeyPassword == null) add("keyPassword / METRICASG_KEY_PASSWORD")
}
val isReleaseKeystorePresent = releaseStoreFile?.isFile == true

android {
    namespace = "com.metricasg.metric_asg"
    compileSdk = 35
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    defaultConfig {
        applicationId = "com.metricasg.metric_asg"
        minSdk = 24
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (missingReleaseSigningFields.isEmpty() && isReleaseKeystorePresent) {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

gradle.taskGraph.whenReady {
    val requiresReleaseSigning = allTasks.any { task ->
        task.project == project &&
            (task.name == "assembleRelease" ||
                task.name == "bundleRelease" ||
                task.name == "packageRelease" ||
                task.name == "packageReleaseBundle" ||
                task.name == "validateSigningRelease" ||
                task.name == "signReleaseBundle")
    }
    if (requiresReleaseSigning) {
        if (missingReleaseSigningFields.isNotEmpty()) {
            throw GradleException(
                "Release signing configuration is incomplete. Missing: " +
                    missingReleaseSigningFields.joinToString(", ") +
                    ". Provide android/key.properties or METRICASG_KEYSTORE_* environment variables."
            )
        }
        if (!isReleaseKeystorePresent) {
            throw GradleException(
                "Release signing keystore file does not exist at configured storeFile path."
            )
        }
    }
}

flutter {
    source = "../.."
}
