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
val checksums = file("speech.sha256")
val speechFiles = checksums.readLines().filter { it.isNotBlank() }
    .associate { it.substringAfter("  ") to it.substringBefore("  ") }
fun prepareFiles(taskName: String, models: Boolean) = tasks.register(taskName) {
    val files = speechFiles.filterKeys { it.startsWith("assets/") == models }
    inputs.file(checksums)
    outputs.files(files.keys.map { pocketDir.file(it) })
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
        files.forEach { (name, expected) ->
            val target = pocketDir.file(name).asFile
            if (!target.exists() || target.sha256() != expected) {
                val url = if (name.startsWith("assets/moonshine/")) {
                    "https://download.moonshine.ai/model/small-streaming-en/quantized_26_11_02/${target.name}"
                } else when (target.name) {
                    "moonshine.aar" -> "https://maven-central.storage-download.googleapis.com/maven2/ai/moonshine/moonshine-voice/0.1.6/moonshine-voice-0.1.6.aar"
                    "Moonshine-LICENSE.txt" -> "https://raw.githubusercontent.com/moonshine-ai/moonshine/v0.1.6/LICENSE"
                    "sherpa.aar" -> "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.12.33/sherpa-onnx-1.12.33.aar"
                    "bria.wav" -> "$base/test_wavs/bria.wav"
                    "Apache-2.0.txt" -> "https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v1.12.33/LICENSE"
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

val prepareSpeech = prepareFiles("prepareSpeech", false)
val prepareModels = prepareFiles("prepareModels", true)
val voiceAssets = layout.buildDirectory.dir("voiceAssets")
val prepareVoiceManifest by tasks.registering {
    dependsOn(prepareModels)
    inputs.files(prepareModels)
    inputs.file(checksums)
    outputs.dir(voiceAssets)
    doLast {
        val directory = voiceAssets.get().asFile
        directory.mkdirs()
        directory.resolve("voice-pack.txt").writeText(
            speechFiles.filterKeys { it.startsWith("assets/") }.entries.joinToString("\n") { (name, sha) ->
                "$sha ${pocketDir.file(name).asFile.length()} ${name.removePrefix("assets/")}"
            },
        )
    }
}
val voiceLicenses by tasks.registering(Sync::class) {
    dependsOn(prepareModels)
    from(pocketDir.dir("assets")) { include("**/LICENSE", "**/*LICENSE.txt", "**/Apache-2.0.txt") }
    into(layout.buildDirectory.dir("voiceLicenses"))
}
tasks.register<Zip>("voicePack") {
    dependsOn(prepareModels)
    from(pocketDir.dir("assets")) {
        include(speechFiles.keys.filter { it.startsWith("assets/") }.map { it.removePrefix("assets/") })
    }
    includeEmptyDirs = false
    isPreserveFileTimestamps = false
    isReproducibleFileOrder = true
    archiveFileName.set("Luna-Voice-English-v1.zip")
    destinationDirectory.set(layout.buildDirectory.dir("outputs/voice"))
}

// Share Sherpa's full ONNX runtime instead of packaging a second, reduced runtime.
val moonshineDir = layout.buildDirectory.dir("moonshine")
val unpackMoonshine by tasks.registering(Sync::class) {
    dependsOn(prepareSpeech)
    from(zipTree(pocketDir.file("moonshine.aar"))) {
        include("classes.jar", "jni/*/libmoonshine*.so")
    }
    into(moonshineDir)
}
tasks.named("preBuild") { dependsOn(unpackMoonshine, prepareVoiceManifest, voiceLicenses) }

android {
    namespace = "com.luna.luna"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion
    sourceSets.getByName("main").apply {
        assets.srcDir(voiceAssets.get().asFile)
        assets.srcDir(layout.buildDirectory.dir("voiceLicenses").get().asFile)
        jniLibs.srcDir(moonshineDir.get().dir("jni"))
    }
    packaging.jniLibs.useLegacyPackaging = true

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
    testImplementation("junit:junit:4.13.2")
    implementation(files(pocketDir.file("sherpa.aar")).builtBy(prepareSpeech))
    implementation(files(moonshineDir.map { it.file("classes.jar") }).builtBy(unpackMoonshine))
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
