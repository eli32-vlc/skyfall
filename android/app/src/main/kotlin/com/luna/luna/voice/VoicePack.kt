package com.luna.luna.voice

import java.io.File
import java.io.InputStream
import java.security.MessageDigest
import java.util.zip.ZipInputStream

class VoicePack(private val parent: File, private val manifest: String) {
    private data class Asset(val sha256: String, val bytes: Long)

    private val assets = manifest.lineSequence().filter { it.isNotBlank() }.associate {
        val (sha, size, name) = it.split(' ')
        name to Asset(sha, size.toLong())
    }
    val directory = File(parent, "voice-en-v1")
    private val staging = File(parent, "voice-en-v1.part")
    private val total = assets.values.sumOf { it.bytes }

    fun installed(): Boolean {
        val marker = File(directory, "verified")
        return marker.isFile && marker.readText() == manifest &&
            assets.all { (name, asset) -> File(directory, name).length() == asset.bytes }
    }

    fun install(input: InputStream, progress: (Int) -> Unit) {
        staging.deleteRecursively()
        check(staging.mkdir())
        try {
            val remaining = assets.toMutableMap()
            val dirs = mutableSetOf("pocket/", "moonshine/")
            val buffer = ByteArray(65536)
            var copied = 0L
            var percent = 0
            progress(0)
            ZipInputStream(input.buffered(65536)).use { zip ->
                while (true) {
                    val entry = zip.nextEntry ?: break
                    if (entry.isDirectory) {
                        require(dirs.remove(entry.name) && zip.read() == -1)
                        continue
                    }
                    // Only names and sizes pinned in the signed APK are accepted.
                    val asset = requireNotNull(remaining.remove(entry.name))
                    val file = File(staging, entry.name)
                    file.parentFile!!.mkdirs()
                    val digest = MessageDigest.getInstance("SHA-256")
                    var size = 0L
                    file.outputStream().use { output ->
                        while (true) {
                            val n = zip.read(buffer)
                            if (n == -1) break
                            size += n
                            require(size <= asset.bytes)
                            digest.update(buffer, 0, n)
                            output.write(buffer, 0, n)
                            copied += n
                            val next = (copied * 99 / total).toInt()
                            if (next > percent) {
                                percent = next
                                progress(next)
                            }
                        }
                    }
                    require(size == asset.bytes &&
                        digest.digest().joinToString("") { "%02x".format(it) } == asset.sha256)
                }
            }
            require(remaining.isEmpty())
            File(staging, "verified").writeText(manifest)
            if (!installed()) {
                check(directory.deleteRecursively())
                check(staging.renameTo(directory))
            }
            progress(100)
        } finally {
            staging.deleteRecursively()
        }
    }
}
