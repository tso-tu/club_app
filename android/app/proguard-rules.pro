# RAVEN ProGuard/R8 rules (release builds: isMinifyEnabled = true).

# Flutter's embedding classes are kept by the Flutter Gradle plugin itself.
-dontwarn io.flutter.**

# Keep the recording foreground service and the MainActivity method channels
# referenced from the manifest / invoked by class name from Dart.
-keep class com.raven.raven.** { *; }