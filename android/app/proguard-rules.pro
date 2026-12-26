-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.mangrin.** { *; }
-keep class com.linusu.flutter_web_auth_2.** { *; }
-keep class androidx.biometric.** { *; }
-keep class androidx.core.content.FileProvider { *; }
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-dontwarn com.google.android.play.core.**
-dontwarn com.google.android.gms.**
-dontwarn java.lang.invoke.StringConcatFactory
-dontwarn javax.annotation.**
-dontwarn org.slf4j.**
-dontwarn org.bouncycastle.**
