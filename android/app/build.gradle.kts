plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.tahmeel.downloader"
    // القيم مثبتة صراحةً (مطابقة لافتراضات Flutter 3.50.1): الهدف 36، الأدنى 24.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.tahmeel.downloader"
        minSdk = 24
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // ملاحظة: لا نضع ndk.abiFilters هنا — مع تفعيل splits.abi
        // يمنع Android Gradle Plugin وجود الاثنين معًا
        // ("Conflicting configuration ... in ndk abiFilters cannot be
        // present when splits abi filters are set")، وقائمة
        // المعماريات نفسها معرّفة في splits أدناه.
    }

    // لا نضع splits.abi هنا إطلاقًا: إضافة Flutter لـ Gradle
    // (FlutterPlugin.configureAbis) تضيف ndk.abiFilters تلقائيًا
    // عندما لا يُمرَّر ‎--split-per-abi‎، وأي splits يدوي هنا
    // يتعارض معها ويفشل البناء ("Conflicting configuration ...
    // in ndk abiFilters cannot be present when splits abi
    // filters are set"). التقسيم يتم عبر أمر البناء نفسه:
    // `flutter build apk --release --split-per-abi` في
    // .github/workflows/build-apk.yml، فيتولى الإضافة ضبط
    // splits بنفسه ولا يضيف abiFilters.

    // تعبئة المكتبات الأصلية بالطريقة القديمة: مكتبة youtubedl-android
    // تشحن ملفات ‎.zip.so‎ (أرشيفات مضغوطة متنكرة كمكتبات أصلية:
    // libffmpeg.zip.so و libpython.zip.so)؛ أداة التعبئة الحديثة
    // تحاول تجريدها بـ llvm-strip وتفشل لأنها ليست ملفات كائن
    // صالحة. مع useLegacyPackaging تُخزَّن كما هي دون ضغط وتُستخرج
    // عند التثبيت، وهذا ما تتوقعه المكتبة (تقرؤها من nativeLibraryDir).
    // ملاحظة: لا نضع ‎android:extractNativeLibs="true"‎ في
    // AndroidManifest.xml — أدوات البناء الحديثة ترفضه هناك
    // وتطلب هذا الإعداد بدلًا منه.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    // محرك الاستخراج المدمج: yt-dlp + Python 3.8 (GPLv3).
    // FFmpeg لدمج الصوت+الفيديو واستخراج MP3.
    implementation("com.github.yausername.youtubedl-android:library:0.14.+")
    implementation("com.github.yausername.youtubedl-android:ffmpeg:0.14.+")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
