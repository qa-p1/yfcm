package io.github.qap1.yfcm_native

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.core.content.IntentCompat
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executor

/**
 * What comes in from outside: photos of the phone, the clipboard, and files and links that another app hands over.
 * Everything is copied into the cache first, and the photos themselves stay as they are. No permission is needed, because
 * the person picks in a window of the system and yfcm sees only what was picked.
 */
internal class Photos(
    private val context: Context,
    messenger: BinaryMessenger,
    private val work: Executor,
    private val main: Handler,
) : MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    PluginRegistry.ActivityResultListener,
    PluginRegistry.NewIntentListener {
    private val door = MethodChannel(messenger, "yfcm/photos").also { it.setMethodCallHandler(this) }
    private val handed = EventChannel(messenger, "yfcm/handed").also { it.setStreamHandler(this) }
    private var binding: ActivityPluginBinding? = null
    private var waiting: MethodChannel.Result? = null
    private var sink: EventChannel.EventSink? = null

    /** Handed over before Dart was listening. */
    private val early = ArrayList<String>()

    fun attach(to: ActivityPluginBinding) {
        binding = to
        to.addActivityResultListener(this)
        to.addOnNewIntentListener(this)
        to.activity.intent?.let { take(it) }
    }

    /** [gone] says that no answer can come any more. */
    fun detach(gone: Boolean) {
        binding?.removeActivityResultListener(this)
        binding?.removeOnNewIntentListener(this)
        binding = null
        if (gone) answer(emptyList())
    }

    fun end() {
        door.setMethodCallHandler(null)
        handed.setStreamHandler(null)
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickPhotos" -> pick(call.argument<Int>("most") ?: 0, call.argument<String>("kind") ?: "photos", result)
            "pastePhoto" -> paste(result)
            // Android has no way for an app to write a HEIF file by itself, and none to find a person without a library that
            // belongs to somebody.
            "canHeif", "canFindPerson" -> result.success(false)
            else -> result.notImplemented()
        }
    }

    // ---- the library

    /** [kind] is `photos`, `films` or `any`. */
    private fun pick(most: Int, kind: String, result: MethodChannel.Result) {
        val activity = binding?.activity
        if (activity == null || waiting != null) return result.success(emptyList<String>())
        waiting = result
        for (wish in listOfNotNull(library(most, kind), documents(most, kind))) {
            try {
                activity.startActivityForResult(wish, PICK)
                return
            } catch (_: ActivityNotFoundException) {
                // The next one is older and there on every phone.
            }
        }
        answer(emptyList())
    }

    /** The window for photos, since Android 13. */
    private fun library(most: Int, kind: String): Intent? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return null
        val wish = Intent(MediaStore.ACTION_PICK_IMAGES)
        // Without a type the window shows photos and films.
        if (kind != "any") wish.type = if (kind == "films") "video/*" else "image/*"
        val limit = MediaStore.getPickImagesMaxLimit()
        val many = if (most == 0) limit else minOf(most, limit)
        // One is the usual number, and asking for one is an error.
        if (many > 1) wish.putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, many)
        return wish
    }

    private fun documents(most: Int, kind: String): Intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
        .addCategory(Intent.CATEGORY_OPENABLE)
        .setType(if (kind == "films") "video/*" else if (kind == "any") "*/*" else "image/*")
        .also { if (kind == "any") it.putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*")) }
        .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, most != 1)

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK) return false
        val found = LinkedHashSet<Uri>()
        if (resultCode == Activity.RESULT_OK && data != null) {
            data.data?.let { found += it }
            data.clipData?.let { c -> for (i in 0 until c.itemCount) c.getItemAt(i).uri?.let { found += it } }
        }
        copied(found.toList()) { answer(it) }
        return true
    }

    private fun answer(files: List<String>) {
        val to = waiting ?: return
        waiting = null
        to.success(files)
    }

    private fun paste(result: MethodChannel.Result) {
        val board = context.getSystemService(ClipboardManager::class.java)
        val clip = board?.primaryClip
        val uri = if (clip == null || clip.itemCount == 0) null else clip.getItemAt(0).uri
        val photo = uri?.takeIf { context.contentResolver.getType(it)?.startsWith("image/") == true }
        if (photo == null) return result.success(null)
        copied(listOf(photo)) { result.success(it.firstOrNull()) }
    }

    // ---- copies

    /** Copies all of them away from the main thread, in their order. What cannot be read is left out. */
    private fun copied(all: List<Uri>, then: (List<String>) -> Unit) = work.execute {
        val out = all.mapNotNull { keep(it) }
        main.post { then(out) }
    }

    private fun keep(uri: Uri): String? = try {
        val folder = File(context.cacheDir, "in/${UUID.randomUUID()}")
        if (!folder.mkdirs()) throw IOException("no folder")
        val to = File(folder, name(uri))
        val from = context.contentResolver.openInputStream(uri) ?: throw IOException("nothing there")
        from.use { source -> to.outputStream().use { source.copyTo(it, 1 shl 16) } }
        to.path
    } catch (_: IOException) {
        null
    } catch (_: RuntimeException) {
        // Whoever handed it over took the right to read away again, or it is no real address.
        null
    }

    /** Its own name, because the ending says what it is. */
    private fun name(uri: Uri): String {
        val said = context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst() && !it.isNull(0)) it.getString(0) else null
        } ?: uri.lastPathSegment ?: "photo"
        // Nobody else decides where a file of yfcm goes.
        val plain = said.substringAfterLast('/').substringAfterLast('\\').trimStart('.').takeLast(120).ifEmpty { "photo" }
        if (plain.contains('.')) return plain
        val type = context.contentResolver.getType(uri)
        val ending = MimeTypeMap.getSingleton().getExtensionFromMimeType(type) ?: "jpg"
        return "$plain.$ending"
    }

    // ---- open in, and links

    override fun onNewIntent(intent: Intent): Boolean = take(intent)

    private fun take(intent: Intent): Boolean {
        // The same intent comes again when the phone starts yfcm anew from the list of apps.
        if (intent.getBooleanExtra(TAKEN, false) || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return false
        automation(intent)?.let {
            intent.putExtra(TAKEN, true)
            copied(it.files) { files -> tell(listOf(it.link) + files) }
            return true
        }
        val found: List<Uri> = when (intent.action) {
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            Intent.ACTION_SEND -> listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
            Intent.ACTION_SEND_MULTIPLE ->
                IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java) ?: emptyList()
            else -> emptyList()
        }
        if (found.isEmpty()) return false
        intent.putExtra(TAKEN, true)
        val (links, files) = found.partition { it.scheme == "yfcm" }
        copied(files.filter { offered(it) }) {
            tell(links.map { l -> l.toString() } + it)
        }
        return true
    }

    private class Wish(val link: String, val files: List<Uri>)

    /**
     * The words of yfcm for apps that automate things, and the one with which the phone opens its camera. They become the same
     * links that everybody else uses: `io.github.qap1.yfcm.action.SHOOT` with the words `camera` and `timer`, `CAMERA`, `FILM`,
     * `STEAL` and `DEVELOP` with photos, `ROLL` and `BOOTH`.
     */
    private fun automation(intent: Intent): Wish? {
        val action = intent.action ?: return null
        if (action == MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA) return Wish("yfcm://camera", emptyList())
        if (action == MediaStore.INTENT_ACTION_VIDEO_CAMERA) return Wish("yfcm://film", emptyList())
        if (!action.startsWith(ACTIONS)) return null
        val what = action.removePrefix(ACTIONS).lowercase()
        if (what !in setOf("shoot", "camera", "film", "steal", "develop", "roll", "booth")) return null
        val camera = intent.getStringExtra("camera").orEmpty()
        val link = Uri.Builder().scheme("yfcm").authority(what)
        if (what == "camera" && camera.isNotEmpty()) link.appendPath(camera) else if (camera.isNotEmpty()) link.appendQueryParameter("camera", camera)
        // Some of these apps send every number as words.
        val timer = intent.getStringExtra("timer") ?: intent.getIntExtra("timer", -1).takeIf { it >= 0 }?.toString()
        if (timer != null) link.appendQueryParameter("timer", timer)
        val files = if (what == "steal" || what == "develop") {
            val many = if (intent.hasExtra(Intent.EXTRA_STREAM)) {
                IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
                    ?: listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
            } else {
                listOfNotNull(intent.data)
            }
            many.filter { offered(it) }
        } else {
            emptyList()
        }
        return Wish(link.build().toString(), files)
    }

    /** Only what an app offers, never a path that could lead into the folder of yfcm itself. */
    private fun offered(uri: Uri) = uri.scheme == "content" && uri.authority != "${context.packageName}.yfcm.files"

    private fun tell(got: List<String>) {
        if (got.isEmpty()) return
        val to = sink
        if (to != null) to.success(got) else early += got
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        if (early.isNotEmpty()) {
            events?.success(ArrayList(early))
            early.clear()
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private companion object {
        const val PICK = 7103
        const val TAKEN = "yfcm.taken"
        const val ACTIONS = "io.github.qap1.yfcm.action."
    }
}
