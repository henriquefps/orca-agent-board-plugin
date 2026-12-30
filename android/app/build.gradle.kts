import groovy.json.JsonSlurper

plugins { id("com.android.application") }

// Signing and Firebase come from the environment (scripts/build.sh takes them from skv) and may be absent: the app
// then builds unsigned or without notifications (README.md).
fun env(name: String): String? = System.getenv(name)?.takeIf { it.isNotBlank() }

android {
    namespace = "dev.hfps.orcaagents"
    compileSdk = 37

    defaultConfig {
        applicationId = "dev.hfps.orcaagents"
        // 31: ECDH with a key kept in the Keystore, and notification buttons that ask to unlock.
        minSdk = 31
        targetSdk = 36
        versionCode = (findProperty("appVersion") as String?)?.toInt() ?: 1
        versionName = "1.0.$versionCode"

        // The four values Firebase reads at start, from the project's google-services.json (what Google's Gradle plugin
        // does, without a copy of the file in the project).
        env("GOOGLE_SERVICES_JSON")?.let { path ->
            @Suppress("UNCHECKED_CAST")
            val json = JsonSlurper().parse(file(path)) as Map<String, Any>
            val project = json["project_info"] as Map<*, *>
            val client = (json["client"] as List<*>).map { it as Map<*, *> }.firstOrNull {
                ((it["client_info"] as Map<*, *>)["android_client_info"] as Map<*, *>)["package_name"] == applicationId
            } ?: error("GOOGLE_SERVICES_JSON has no Android app $applicationId")
            resValue("string", "google_app_id", (client["client_info"] as Map<*, *>)["mobilesdk_app_id"] as String)
            resValue("string", "google_api_key", ((client["api_key"] as List<*>).first() as Map<*, *>)["current_key"] as String)
            resValue("string", "gcm_defaultSenderId", project["project_number"] as String)
            resValue("string", "project_id", project["project_id"] as String)
        }
    }

    buildFeatures { buildConfig = true; resValues = true }

    signingConfigs {
        env("ANDROID_KEYSTORE")?.let { path ->
            create("release") {
                storeFile = file(path)
                storePassword = env("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = "orca-agents"
                keyPassword = env("ANDROID_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.findByName("release")
        }
    }

    // Robolectric's Android, for the notifications the tests build.
    testOptions { unitTests.isIncludeAndroidResources = true }

    lint { warningsAsErrors = false; abortOnError = true }
}

// The bots' icons (scripts/icons.mjs), when this computer has them.
val icons = rootProject.file("icons")
if (icons.exists()) {
    android.sourceSets["main"].res.srcDir(File(icons, "res"))
    androidComponents.onVariants { it.sources.manifests.addStaticManifestFile(File(icons, "AndroidManifest.xml").path) }
}

dependencies {
    implementation("com.capacitorjs:core:9.2.0")
    // Capacitor's own, which its module does not pass on.
    implementation("androidx.appcompat:appcompat:1.8.0")
    implementation("androidx.core:core-ktx:1.19.1")
    implementation("com.google.firebase:firebase-messaging:26.0.3")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    testImplementation("org.robolectric:robolectric:4.18.1")
}
