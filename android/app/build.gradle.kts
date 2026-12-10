import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()

if (keystorePropertiesFile.isFile) {
    keystorePropertiesFile.inputStream().use {
        keystoreProperties.load(it)
    }
}

android {
    namespace = "com.example.neuromedex"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true  // ✅ habilitar desugaring
    }

    defaultConfig {
        applicationId = "com.example.neuromedex"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    dependencies {
        implementation(platform("com.google.firebase:firebase-bom:34.4.0"))

        implementation("com.google.firebase:firebase-analytics")
        implementation("com.google.firebase:firebase-auth")
        implementation("com.google.firebase:firebase-firestore")
        coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.3") // ✅ ya estaba
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.isFile) {
                storeFile = file(
                    requireNotNull(
                        keystoreProperties.getProperty("storeFile")
                    )
                )
                storePassword = requireNotNull(
                    keystoreProperties.getProperty("storePassword")
                )
                keyPassword = requireNotNull(
                    keystoreProperties.getProperty("keyPassword")
                )
                keyAlias = requireNotNull(
                    keystoreProperties.getProperty("keyAlias")
                )
            }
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
        jvmTarget.set(
            org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11
        )
    }
}

flutter {
    source = "../.."
}


tasks.configureEach {
    if (name == "validateSigningRelease") {
        doFirst {
            check(keystorePropertiesFile.isFile) {
                "Faltan las credenciales de firma de produccion."
            }
        }
    }
}