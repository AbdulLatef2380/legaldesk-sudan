import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // يجب أن يُطبَّق بعد Android/Kotlin plugins مباشرة.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

android {
    namespace = "com.legaldesk.sudan"
    compileSdk = 34
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // ثابت: يطابق حزمة Kotlin الأصلية com.legaldesk.sudan في:
        // android/app/src/main/kotlin/com/legaldesk/sudan/*.kt
        applicationId = "com.legaldesk.sudan"
        // الحد الأدنى 23 (Android 6) يوازن توافق الأجهزة مع الحاجة لواجهات
        // Keystore/الأذونات الخاصة بـ Android 12+ المستخدمة في AlarmChannelHandler.
        minSdk = 23
        targetSdk = 34
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // إصدار debug فقط ضمن هذا المستودع. يجب استبدال هذا بمفتاح توقيع
        // حقيقي محفوظ خارج git قبل أي إصدار إنتاجي حقيقي (راجع
        // docs/RELEASE_CHECKLIST_AND_PILOT.md).
        getByName("debug") {}
        if (keyProps.containsKey("storeFile")) {
            create("release") {
                storeFile = rootProject.file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // يستخدم android/key.properties إن وجد، وإلا مفتاح debug (للتجربة فقط).
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
        debug {
            isMinifyEnabled = false
            applicationIdSuffix = ".debug"
        }
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/LICENSE",
                "META-INF/LICENSE.txt",
                "META-INF/NOTICE",
                "META-INF/NOTICE.txt",
            )
        }
    }

    lint {
        checkReleaseBuilds = false
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")

    // محرك Tesseract4Android المحلي (OCR عربي/إنجليزي دون اتصال) المستخدم في
    // TesseractBackend.kt. يتطلب مستودع JitPack المضاف في android/build.gradle.kts.
    // لا تُكرر هذا السطر عبر scripts/add_native_deps.sh بعد الآن؛ أُدمج هنا مباشرة.
    implementation("cz.adaptech.tesseract4android:tesseract4android:4.8.0")
}
