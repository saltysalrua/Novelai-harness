# 保留 shared_preferences Pigeon JNI 反射调用的 Kotlin 类与成员，
# 防止 Android Release 构建 R8 裁剪导致 NoSuchMethodError。
-keep class io.flutter.plugins.sharedpreferences.** { *; }
-keepclassmembers class io.flutter.plugins.sharedpreferences.** { *; }

# 保留宿主应用 MethodChannel / MediaStore 原生桥接类
-keep class com.novelai.harness.novelai_harness.** { *; }
-keepclassmembers class com.novelai.harness.novelai_harness.** { *; }
