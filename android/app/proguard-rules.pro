# R8 rules for the release build (see android/app/build.gradle.kts).
# Flutter and the Firebase / Google plugins ship their own keep rules; these
# cover the rest.
-keep class io.flutter.** { *; }
-dontwarn io.flutter.embedding.**
-dontwarn com.google.android.play.core.**
-keepattributes Signature, *Annotation*, InnerClasses, EnclosingMethod

# Receipt scan bundles only the Latin OCR model (keeps the app small); the
# plugin also references the optional Chinese/Devanagari/Japanese/Korean ones.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
