-keep class io.flutter.** { *; }
-keep class com.mangrin.** { *; }
-keep class com.linusu.flutter_web_auth_2.** { *; }
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-dontwarn com.google.android.play.core.**
-dontwarn java.lang.invoke.StringConcatFactory
-dontwarn javax.annotation.**
-dontwarn org.slf4j.**
