import java.net.URI
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val pocketDir = layout.projectDirectory.dir("pocket")
val prepareSpeech by tasks.registering {
    val checksums = file("speech.sha256")
    inputs.file(checksums)
    outputs.dir(pocketDir)
    doLast {
        val base = "https://huggingface.co/csukuangfj2/sherpa-onnx-pocket-tts-int8-2026-01-26/resolve/4145e1e8ec6c81dc73a28641c6ab031ab57ea5b3"
        fun File.sha256(): String {
            val digest = MessageDigest.getInstance("SHA-256")
            inputStream().buffered().use { input ->
                val buffer = ByteArray(65536)
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    digest.update(buffer, 0, read)
                }
            }
            return digest.digest().joinToString("") { "%02x".format(it) }
        }
        checksums.readLines().forEach { line ->
            val (expected, name) = line.split("  ")
            val target = pocketDir.file(name).asFile
            if (!target.exists() || target.sha256() != expected) {
                val url = if (name.startsWith("assets/asr/")) {
                    "https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-en-20M-2023-02-17/resolve/d42f2d9f7ca24806fb667456a18a9f1b60f70d16/${target.name}"
                } else when (target.name) {
                    "sherpa.aar" -> "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.12.39/sherpa-onnx-1.12.39.aar"
                    "bria.wav" -> "$base/test_wavs/bria.wav"
                    "Apache-2.0.txt" -> "https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v1.12.39/LICENSE"
                    "ORT-LICENSE.txt" -> "https://raw.githubusercontent.com/microsoft/onnxruntime/v1.23.2/LICENSE"
                    else -> "$base/${target.name}"
                }
                target.parentFile.mkdirs()
                val temp = File(target.parentFile, "${target.name}.part")
                try {
                    URI(url).toURL().openConnection().apply {
                        connectTimeout = 30000
                        readTimeout = 120000
                    }.getInputStream().use { input ->
                        temp.outputStream().use { input.copyTo(it) }
                    }
                    check(temp.sha256() == expected) { "Checksum mismatch: $name" }
                    Files.move(temp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
                } finally {
                    temp.delete()
                }
            }
        }
    }
}

tasks.named("preBuild") { dependsOn(prepareSpeech) }

android {
    namespace = "com.luna.luna"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion
    sourceSets.getByName("main").assets.srcDir(pocketDir.dir("assets"))
    androidResources.noCompress += "onnx"

    buildFeatures {
        aidl = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.luna.luna"
        minSdk = 26
        targetSdk = 34
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

dependencies {
    implementation(files(pocketDir.file("sherpa.aar")).builtBy(prepareSpeech))
    implementation("dev.rikka.shizuku:api:13.1.5")
    implementation("dev.rikka.shizuku:provider:13.1.5")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
