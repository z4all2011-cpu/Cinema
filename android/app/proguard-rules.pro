# ---------------------------------------------------------------------------
# R8 / ProGuard rules (release builds, isMinifyEnabled = true).
# Flutter's Gradle plugin and each Flutter plugin already contribute their own
# rules (flutter_proguard_rules.pro, jni, jni_flutter, media_kit_video,
# android_file_picker, ...). The rules below cover what is specific to this app.
# ---------------------------------------------------------------------------

# Keep line numbers for readable crash reports.
-keepattributes SourceFile,LineNumberTable,Signature,InnerClasses,EnclosingMethod,*Annotation*
-renamesourcefileattribute SourceFile

# Any class with JNI `native` methods: the native side binds by exact name.
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}

# Flutter deferred components (Play Core) are referenced by the engine but not bundled.
-dontwarn com.google.android.play.core.**

# --- Torrent streaming: TorrentStream-Android + libtorrent4j (SWIG-generated JNI) ---
# libtorrent4j's native lib resolves classes/fields/methods by name via JNI.
-keep class org.libtorrent4j.** { *; }
-keep class com.github.se_bastiaan.torrentstream.** { *; }

# --- media_kit (libmpv) ---
# MediaKitAndroidHelper is looked up by name from native code (FindClass); the video
# plugin and its texture/surface callbacks are called back from native threads.
-keep class com.alexmercerind.** { *; }
-keepclassmembers class io.flutter.embedding.engine.FlutterEngine {
    private io.flutter.embedding.engine.FlutterJNI flutterJNI;
}

# --- This app's native bridges (MethodChannel / EventChannel handlers, TorrentListener) ---
-keep class com.cinemaparty.cinema_party_app.** { *; }
