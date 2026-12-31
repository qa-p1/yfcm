package io.github.qap1.yfcm_native

import android.content.ClipData
import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.system.ErrnoException
import android.system.OsConstants
import androidx.core.content.FileProvider
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile

/** Shows the files of yfcm to other apps, only those that a person shares. A class of its own, so that no other plugin's provider gets in the way. */
class YfcmFiles : FileProvider()

internal object Files {
    /** Whole or not there: the camera wrote [part], now it goes onto the disk and then gets its right name. */
    fun keep(part: File, to: File) {
        RandomAccessFile(part, "rw").use { it.fd.sync() }
        if (!part.renameTo(to)) throw IOException("cannot be renamed to ${to.name}")
    }

    /** True when the reason is that the disk is full. */
    fun isFull(e: Throwable?, folder: File): Boolean {
        var why = e
        while (why != null) {
            if (why is ErrnoException && why.errno == OsConstants.ENOSPC) return true
            if (why.message?.contains("ENOSPC") == true) return true
            why = why.cause
        }
        return folder.usableSpace in 1 until 8_000_000L
    }

    fun type(name: String): String = when (name.substringAfterLast('.').lowercase()) {
        "jpg", "jpeg" -> "image/jpeg"
        "png" -> "image/png"
        "heic", "heif" -> "image/heic"
        "webp" -> "image/webp"
        "gif" -> "image/gif"
        "dng" -> "image/x-adobe-dng"
        "mp4" -> "video/mp4"
        "mov" -> "video/quicktime"
        "zip" -> "application/zip"
        "json" -> "application/json"
        "tif", "tiff" -> "image/tiff"
        else -> "application/octet-stream"
    }

    /** The sheet of the system for handing files to other apps. */
    fun sheet(context: Context, paths: List<String>): Intent {
        val all = paths.map { FileProvider.getUriForFile(context, "${context.packageName}.yfcm.files", File(it)) }
        val types = paths.map { type(it) }.distinct()
        val kinds = types.map { it.substringBefore('/') }.distinct()
        val send = Intent(if (all.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE)
        send.type = types.singleOrNull() ?: kinds.singleOrNull()?.let { "$it/*" } ?: "*/*"
        if (all.size == 1) {
            send.putExtra(Intent.EXTRA_STREAM, all.first())
        } else {
            send.putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(all))
        }
        // The right to read goes along with the clip, also for the small picture in the sheet.
        val clip = ClipData.newUri(context.contentResolver, "yfcm", all.first())
        all.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
        send.clipData = clip
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        return Intent.createChooser(send, null)
    }
}

/** The photos of the system. */
internal object Album {
    private const val NAME = "yfcm"

    /** Before Android 10 the photos were a folder, and a permission stood before it. */
    val needsPermission get() = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q

    /** Adds a finished picture or film to `Pictures/yfcm`. Says "ok", "refused" or "failed". Not for the main thread. */
    fun add(context: Context, path: String, name: String): String {
        val from = File(path)
        return try {
            if (needsPermission) old(context, from, name) else add(context.contentResolver, from, name)
        } catch (_: SecurityException) {
            "refused"
        } catch (_: IOException) {
            "failed"
        } catch (_: RuntimeException) {
            "failed"
        }
    }

    private fun add(resolver: ContentResolver, from: File, name: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return "failed"
        val type = Files.type(name)
        val all: Uri = if (type.startsWith("video/")) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        } else {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        }
        val values = ContentValues()
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, name)
        values.put(MediaStore.MediaColumns.MIME_TYPE, type)
        values.put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/$NAME")
        // Other apps see it only when it is whole.
        values.put(MediaStore.MediaColumns.IS_PENDING, 1)
        val made = resolver.insert(all, values) ?: return "failed"
        try {
            val out = resolver.openOutputStream(made) ?: throw IOException("no place for it")
            out.use { to -> from.inputStream().use { it.copyTo(to, 1 shl 16) } }
            val ready = ContentValues()
            ready.put(MediaStore.MediaColumns.IS_PENDING, 0)
            if (resolver.update(made, ready, null, null) != 1) throw IOException("not shown")
        } catch (e: Exception) {
            try {
                resolver.delete(made, null, null)
            } catch (_: RuntimeException) {
                // The system cleans up what was never finished.
            }
            throw e
        }
        return "ok"
    }

    @Suppress("DEPRECATION")
    private fun old(context: Context, from: File, name: String): String {
        val folder = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), NAME)
        if (!folder.isDirectory && !folder.mkdirs()) return "failed"
        var to = File(folder, name)
        var n = 2
        while (to.exists()) to = File(folder, "${name.substringBeforeLast('.')}-${n++}.${name.substringAfterLast('.')}")
        val part = File(folder, ".${to.name}.part")
        try {
            from.copyTo(part, overwrite = true)
            Files.keep(part, to)
        } finally {
            part.delete()
        }
        MediaScannerConnection.scanFile(context, arrayOf(to.path), arrayOf(Files.type(name)), null)
        return "ok"
    }
}
