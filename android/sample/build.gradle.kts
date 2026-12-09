// Minimal sample app that exercises the SDK end-to-end (no AndroidX — nothing to download).
plugins {
    id("com.android.application")
    kotlin("android")
}
android {
    namespace = "co.il.doogree.hotmaps.sample"
    compileSdk = 34
    defaultConfig {
        applicationId = "co.il.doogree.hotmaps.sample"
        minSdk = 21
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
    }
    kotlinOptions { jvmTarget = "1.8" }
    sourceSets["main"].kotlin.srcDir("src/main/kotlin")
}
dependencies { implementation(project(":hotmaps")) }
