# Keep privileged daemon, Shizuku UserService, AIDL interfaces, and assistant services intact for reflection/app_process
-keep class com.luna.luna.daemon.** { *; }
-keep class com.luna.luna.ILunaShizukuService { *; }
-keep class com.luna.luna.ILunaShizukuService$** { *; }
-keep class com.luna.luna.assistant.** { *; }
-keep class com.luna.luna.bridge.** { *; }
-keep class rikka.shizuku.** { *; }
-keep class moe.shizuku.** { *; }
-keep class com.k2fsa.sherpa.onnx.** { *; }
