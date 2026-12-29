# Proguard / R8 rules for mobile_scanner and Google ML Kit

# Flutter Wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Google ML Kit Barcode Scanning
-keep class com.google.mlkit.** { *; }
-keep interface com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**

-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-dontwarn com.google.android.gms.internal.mlkit_vision_barcode.**

-keep class com.google.android.gms.vision.** { *; }
-dontwarn com.google.android.gms.vision.**

# Component Registrars and Service Loaders
-keep public class * extends com.google.firebase.components.ComponentRegistrar
-keep public class * extends com.google.mlkit.common.sdkinternal.model.BaseModelManager
-keep class com.google.android.datatransport.** { *; }
-dontwarn com.google.android.datatransport.**

# Mobile Scanner
-keep class dev.steenbakker.mobile_scanner.** { *; }
-dontwarn dev.steenbakker.mobile_scanner.**

# CameraX
-keep class androidx.camera.** { *; }
-dontwarn androidx.camera.**
