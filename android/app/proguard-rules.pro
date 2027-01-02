# Core Flutter & Mangrin
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.mangrin.** { *; }
-keep class com.linusu.flutter_web_auth_2.** { *; }
-keep class androidx.biometric.** { *; }
-keep class androidx.core.content.FileProvider { *; }
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

# DartotsuExtensionBridge & Aniyomi / Mihon runtime
-keep class com.aayush262.** { *; }
-keep class eu.kanade.tachiyomi.** { *; }
-keep class com.lagradost.** { *; }
-keep class dev.isar.** { *; }
-keep class uy.kohesive.injekt.** { public protected *; }
-keepclassmembers class uy.kohesive.injekt.api.FullTypeReference {
    <init>(...);
}

# AndroidX UI & Preferences used by extension setupPreferenceScreen()
-keep class androidx.appcompat.** { *; }
-keep class androidx.preference.** { *; }
-keep class androidx.fragment.** { *; }
-keep class androidx.lifecycle.** { *; }
-keep class androidx.core.** { *; }
-keep class com.google.android.material.** { *; }

# Kotlin, Coroutines & Serialization
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,RuntimeVisibleAnnotations,AnnotationDefault
-keep,allowoptimization class kotlin.** { public protected *; }
-keep,allowoptimization class kotlinx.coroutines.** { public protected *; }
-keep class kotlinx.serialization.** { *; }
-if @kotlinx.serialization.Serializable class **
-keepclassmembers class <1> {
    static <1>$Companion Companion;
}
-if @kotlinx.serialization.Serializable class ** {
    static **$* *;
}
-keepclassmembers class <2>$<3> {
    kotlinx.serialization.KSerializer serializer(...);
}
-if @kotlinx.serialization.Serializable class ** {
    public static ** INSTANCE;
}
-keepclassmembers class <1> {
    public static <1> INSTANCE;
    kotlinx.serialization.KSerializer serializer(...);
}

# Networking, Parsing & Scripting used by extension APKs
-keep class okhttp3.** { *; }
-keep class okio.** { *; }
-keepnames class okhttp3.internal.publicsuffix.PublicSuffixDatabase
-keep class retrofit2.** { *; }
-keepclasseswithmembers class * {
    @retrofit2.http.* <methods>;
}
-keep class rx.** { *; }
-keep class org.jsoup.** { *; }
-keepclassmembers class org.jsoup.nodes.Document { *; }
-keep class com.google.gson.** { *; }
-keep class com.google.gson.reflect.TypeToken
-keep class * extends com.google.gson.reflect.TypeToken
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
    @com.fasterxml.jackson.annotation.JsonProperty <fields>;
}
-keep class com.fasterxml.jackson.** { *; }
-keepnames class com.fasterxml.jackson.databind.** { *; }
-keep class org.mozilla.** { *; }
-keep class app.cash.quickjs.** { *; }
-keep class org.schabi.newpipe.** { *; }
-keep class com.github.TeamNewPipe.** { *; }
-keep class me.xdrop.fuzzywuzzy.** { *; }

# Warnings
-dontwarn com.google.android.play.core.**
-dontwarn com.google.android.gms.**
-dontwarn okhttp3.internal.platform.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
-dontwarn com.fasterxml.jackson.databind.**
-dontwarn java.lang.invoke.StringConcatFactory
-dontwarn javax.annotation.**
-dontwarn org.slf4j.**
