# R8 rules for the release build (see android/app/build.gradle.kts).
# Flutter and the Firebase / Google plugins ship their own keep rules; these
# cover the rest.
-keep class io.flutter.** { *; }
-dontwarn io.flutter.embedding.**
-dontwarn com.google.android.play.core.**
-keepattributes Signature, *Annotation*, InnerClasses, EnclosingMethod
