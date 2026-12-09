// HotMaps Android SDK — zero third-party dependencies (org.json + HttpURLConnection
// are in the Android platform), so it can never conflict with the host app's deps.
plugins {
    id("com.android.library")
    kotlin("android")
    `maven-publish`
}

group = "co.il.doogree"
version = "1.3.0"

android {
    namespace = "co.il.doogree.hotmaps"
    compileSdk = 34
    defaultConfig {
        minSdk = 21                       // covers ~99% of active devices
        consumerProguardFiles("consumer-rules.pro")
    }
    buildTypes {
        release { isMinifyEnabled = false }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
    }
    kotlinOptions { jvmTarget = "1.8" }
    sourceSets["main"].kotlin.srcDir("src/main/kotlin")
    publishing {
        singleVariant("release") { withSourcesJar() }
    }
}

dependencies {
    // Intentionally empty — no OkHttp, no Gson, no coroutines. Nothing to clash with.
}

// Published as co.il.doogree:hotmaps:<version>. `gradle :hotmaps:publishReleasePublicationToHotmapsRepository`
// writes a plain Maven layout into the dashboard's static files, served at
// https://hotmaps.doogree.co.il/maven (until Maven Central is set up).
afterEvaluate {
    publishing {
        publications {
            create<MavenPublication>("release") {
                from(components["release"])
                artifactId = "hotmaps"
                pom {
                    name.set("HotMaps Android SDK")
                    description.set("Session replay, LIVE view, crashes, freezes, rage/dead taps and heatmaps for Android apps.")
                    url.set("https://hotmaps.doogree.co.il/sdk")
                }
            }
        }
        repositories {
            maven {
                name = "hotmaps"
                url = uri(rootProject.file("../../packages/dashboard/public/maven"))
            }
        }
    }
}
