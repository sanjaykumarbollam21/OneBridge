package com.onebridge.assistant

import android.webkit.MimeTypeMap
import java.io.File

object OneBridgeFileUtils {
    private val EXTENSION_MIME_MAP = mapOf(
        "apk" to "application/vnd.android.package-archive",
        "pdf" to "application/pdf",
        "jpg" to "image/jpeg",
        "jpeg" to "image/jpeg",
        "png" to "image/png",
        "webp" to "image/webp",
        "gif" to "image/gif",
        "mp4" to "video/mp4",
        "mp3" to "audio/mpeg",
        "wav" to "audio/wav",
        "m4a" to "audio/mp4",
        "zip" to "application/zip",
        "txt" to "text/plain",
        "json" to "application/json",
        "csv" to "text/csv",
        "doc" to "application/msword",
        "docx" to "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "xls" to "application/vnd.ms-excel",
        "xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "ppt" to "application/vnd.ms-powerpoint",
        "pptx" to "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    )

    fun sanitizeFileName(rawName: String, fallback: String = "onebridge_file"): String {
        val base = File(rawName).name
            .replace(Regex("[\\\\/:*?\"<>|]"), "_")
            .trim()
        return base.ifBlank { fallback }
    }

    fun splitBaseAndExtension(fileName: String): Pair<String, String> {
        val dot = fileName.lastIndexOf('.')
        if (dot <= 0 || dot >= fileName.length - 1) {
            return fileName to ""
        }
        return fileName.substring(0, dot) to fileName.substring(dot)
    }

    fun nextUniqueFileName(desiredName: String, exists: (String) -> Boolean): String {
        val sanitized = sanitizeFileName(desiredName)
        if (!exists(sanitized)) return sanitized
        val (stem, ext) = splitBaseAndExtension(sanitized)
        var counter = 1
        while (counter < 10000) {
            val candidate = "$stem ($counter)$ext"
            if (!exists(candidate)) return candidate
            counter += 1
        }
        return "${stem}_${System.currentTimeMillis()}$ext"
    }

    fun resolveMimeType(fileName: String, providedMime: String? = null): String {
        val cleanProvided = providedMime?.trim()?.lowercase().orEmpty()
        if (cleanProvided.isNotEmpty() && cleanProvided != "application/octet-stream" && cleanProvided != "*/*") {
            return cleanProvided
        }
        val (_, extWithDot) = splitBaseAndExtension(sanitizeFileName(fileName))
        val ext = extWithDot.removePrefix(".").lowercase()
        if (ext.isNotEmpty()) {
            EXTENSION_MIME_MAP[ext]?.let { return it }
            try {
                MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)?.let {
                    if (it.isNotBlank()) return it
                }
            } catch (_: Throwable) {
                // Ignore in local JVM unit tests where Android MimeTypeMap is stubbed.
            }
        }
        return "application/octet-stream"
    }
}

