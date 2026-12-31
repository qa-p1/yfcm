package io.github.qap1.yfcm_native

import android.Manifest
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.database.ContentObserver
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.provider.MediaStore
import android.util.Size
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.concurrent.ExecutorService

/**
 * The photos of the phone, only to look at. Nothing is copied, changed or deleted. A photo is copied into the cache only
 * when somebody edits it.
 */
internal class Library(
    private val context: Context,
    private val screen: Screen,
    private val work: ExecutorService,
    private val main: Handler,
) : MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null
    private var asked = false
    private val resolver: ContentResolver get() = context.contentResolver

    /** Many changes come at once. The page needs to hear of them one time. */
    private val tell = Runnable { sink?.success(null) }
    private val observer = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean) {
            main.removeCallbacks(tell)
            main.postDelayed(tell, 800)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "access" -> access(call.argument<Boolean>("ask") ?: false, result)
            "list" -> later(result) { list() }
            "small" -> {
                val uri = uri(call) ?: return result.success(null)
                val px = call.argument<Int>("px") ?: 256
                later(result) { small(uri, px, call.argument<Boolean>("film") ?: false) }
            }
            "file" -> {
                val uri = uri(call) ?: return result.success(null)
                val folder = File(call.argument<String>("folder") ?: "")
                later(result) { copy(uri, folder) }
            }
            // On Android 14 the same question opens the window to choose more photos.
            "more" -> screen.permit(wanted) { result.success(null) }
            else -> result.notImplemented()
        }
    }

    // ---- what yfcm may see

    private val wanted: List<String>
        get() = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> listOf(
                Manifest.permission.READ_MEDIA_IMAGES,
                Manifest.permission.READ_MEDIA_VIDEO,
                Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED,
            )
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                listOf(Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO)
            else -> listOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }

    private fun state(): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (screen.has(Manifest.permission.READ_MEDIA_IMAGES)) return "all"
        } else if (screen.has(Manifest.permission.READ_EXTERNAL_STORAGE)) {
            return "all"
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            screen.has(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)
        ) {
            return "some"
        }
        // Android does not tell "never asked" from "said no for good", so yfcm asks once in each run.
        return if (asked) "refused" else "ask"
    }

    private fun access(ask: Boolean, result: MethodChannel.Result) {
        val now = state()
        if (!ask || now == "all" || now == "some") return result.success(now)
        screen.permit(wanted) {
            asked = true
            result.success(state())
        }
    }

    // ---- the photos

    private val images: Uri = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
    private val films: Uri = MediaStore.Video.Media.EXTERNAL_CONTENT_URI

    /** `i12` is a photo, `v12` a film: both count from one. */
    private fun uri(call: MethodCall): Uri? {
        val id = call.argument<String>("id") ?: return null
        val number = id.drop(1).toLongOrNull() ?: return null
        return ContentUris.withAppendedId(if (id.startsWith("v")) films else images, number)
    }

    /** All of them, the newest first, as three rows of the same length. */
    private fun list(): Map<String, Any> {
        val found = ArrayList<Triple<String, Long, Boolean>>()
        for ((from, sign) in listOf(images to 'i', films to 'v')) {
            val columns = arrayOf(
                MediaStore.MediaColumns._ID,
                // The same name for photos and films, though Android 9 knows it only in their own tables.
                "datetaken",
                MediaStore.MediaColumns.DATE_MODIFIED,
            )
            try {
                resolver.query(from, columns, null, null, null)?.use { c ->
                    while (c.moveToNext()) {
                        val taken = if (c.isNull(1)) 0 else c.getLong(1)
                        found += Triple("$sign${c.getLong(0)}", if (taken > 0) taken else c.getLong(2) * 1000, sign == 'v')
                    }
                }
            } catch (_: SecurityException) {
                // Photos may be allowed and films not.
            }
        }
        found.sortByDescending { it.second }
        return mapOf(
            "ids" to found.map { it.first },
            "times" to LongArray(found.size) { found[it].second },
            "films" to ByteArray(found.size) { if (found[it].third) 1 else 0 },
        )
    }

    /** The small picture that the phone has made already, or makes now. */
    private fun small(uri: Uri, px: Int, film: Boolean): ByteArray? {
        val picture = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                resolver.loadThumbnail(uri, Size(px, px), null)
            } else {
                old(ContentUris.parseId(uri), film)
            }
        } catch (_: IOException) {
            null
        } ?: return null
        val out = ByteArrayOutputStream(px * px / 4)
        picture.compress(Bitmap.CompressFormat.JPEG, 86, out)
        picture.recycle()
        return out.toByteArray()
    }

    @Suppress("DEPRECATION")
    private fun old(id: Long, film: Boolean): Bitmap? = if (film) {
        MediaStore.Video.Thumbnails.getThumbnail(resolver, id, MediaStore.Video.Thumbnails.MINI_KIND, null)
    } else {
        MediaStore.Images.Thumbnails.getThumbnail(resolver, id, MediaStore.Images.Thumbnails.MINI_KIND, null)
    }

    private fun copy(uri: Uri, folder: File): String? {
        val type = resolver.getType(uri) ?: ""
        val ending = when {
            type == "image/jpeg" -> "jpg"
            type == "image/x-adobe-dng" -> "dng"
            type == "video/quicktime" -> "mov"
            else -> type.substringAfterLast('/').substringAfterLast('-').ifEmpty { "jpg" }
        }
        val to = File(folder, "library-${System.nanoTime()}.$ending")
        return try {
            folder.mkdirs()
            val from = resolver.openInputStream(uri) ?: return null
            from.use { source -> to.outputStream().use { source.copyTo(it, 1 shl 16) } }
            to.path
        } catch (_: IOException) {
            to.delete()
            null
        }
    }

    // ---- changes

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        resolver.registerContentObserver(images, true, observer)
        resolver.registerContentObserver(films, true, observer)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        main.removeCallbacks(tell)
        resolver.unregisterContentObserver(observer)
    }

    private fun later(result: MethodChannel.Result, what: () -> Any?) = work.execute {
        val said = try {
            Result.success(what())
        } catch (e: RuntimeException) {
            Result.failure(e)
        }
        main.post { said.fold({ result.success(it) }, { result.error("failed", it.message, null) }) }
    }
}
