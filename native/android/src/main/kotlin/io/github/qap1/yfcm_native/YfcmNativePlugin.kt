package io.github.qap1.yfcm_native

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import io.flutter.view.TextureRegistry
import java.util.concurrent.Executors

/** The door between Dart and the camera. Dart asks over `yfcm/capture` and hears what happens over `yfcm/states`. */
class YfcmNativePlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    PluginRegistry.RequestPermissionsResultListener {
    private lateinit var context: Context
    private lateinit var textures: TextureRegistry
    private lateinit var door: MethodChannel
    private lateinit var paper: MethodChannel
    private lateinit var states: EventChannel
    private lateinit var tilt: EventChannel
    private lateinit var shake: EventChannel
    private lateinit var sway: EventChannel
    private lateinit var cameras: Cameras
    private lateinit var camera: CameraSession
    private lateinit var photos: Photos
    private lateinit var roll: RollDoors
    private lateinit var around: Around
    private lateinit var senses: Senses
    private val main = Handler(Looper.getMainLooper())

    /** For what takes a moment: asking the phone about its cameras, copying into the photos. */
    private val work = Executors.newSingleThreadExecutor { Thread(it, "yfcm.work") }
    private val lives = HashMap<Long, LiveTexture>()
    private var sink: EventChannel.EventSink? = null
    private var binding: ActivityPluginBinding? = null
    private val activity: Activity? get() = binding?.activity

    /** Who waits for the answer to a permission, by the number of the question. */
    private val asking = HashMap<Int, MutableList<(Boolean) -> Unit>>()

    /** What was asked for since the app started. A person who said no is not asked again and again. */
    private val asked = HashSet<Int>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        textures = binding.textureRegistry
        Native.start(Opener())
        FilmMaker().start()
        cameras = Cameras(context)
        camera = CameraSession(
            context, cameras,
            say = ::say,
            screen = { live -> lives.values.firstOrNull { it.live == live } },
            allowed = { then -> permit(CAMERA, Manifest.permission.CAMERA, then) },
        )
        door = MethodChannel(binding.binaryMessenger, "yfcm/capture").also { it.setMethodCallHandler(this) }
        paper = MethodChannel(binding.binaryMessenger, "yfcm/paper").also {
            it.setMethodCallHandler(PaperDoor { activity })
        }
        states = EventChannel(binding.binaryMessenger, "yfcm/states").also { it.setStreamHandler(this) }
        tilt = EventChannel(binding.binaryMessenger, "yfcm/tilt").also { it.setStreamHandler(Tilt(context)) }
        shake = EventChannel(binding.binaryMessenger, "yfcm/shake").also { it.setStreamHandler(Shake(context)) }
        sway = EventChannel(binding.binaryMessenger, "yfcm/steady").also { it.setStreamHandler(Sway(context)) }
        photos = Photos(context, binding.binaryMessenger, work, main)
        roll = RollDoors(context, binding.binaryMessenger, main)
        around = Around(context, binding.binaryMessenger, work, main) { activity }
        senses = Senses(context, binding.binaryMessenger) { then -> permit(EARS, Senses.RIGHT, then) }
        // Both save time for the first picture.
        work.execute { cameras.lenses }
        camera.warmUp()
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        Keys.press = null
        camera.end()
        lives.values.forEach { it.end() }
        lives.clear()
        door.setMethodCallHandler(null)
        photos.end()
        roll.end()
        around.end()
        senses.end()
        paper.setMethodCallHandler(null)
        states.setStreamHandler(null)
        tilt.setStreamHandler(null)
        shake.setStreamHandler(null)
        sway.setStreamHandler(null)
        sink = null
        work.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addRequestPermissionsResultListener(this)
        photos.attach(binding)
        roll.attach(binding)
    }

    override fun onDetachedFromActivity() {
        photos.detach(true)
        roll.detach(true)
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        // An answer cannot come any more.
        asking.values.flatten().also { asking.clear() }.forEach { it(false) }
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() {
        photos.detach(false)
        roll.detach(false)
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "texture" -> {
                val t = LiveTexture((call.arguments as Number).toInt(), textures, camera.paint)
                lives[t.id] = t
                result.success(t.id)
            }
            "textureEnd" -> {
                lives.remove((call.arguments as Number).toLong())?.end()
                result.success(null)
            }
            "lenses" -> later(result) { lenses() }
            "open" -> camera.open(args(call)) { why ->
                if (why == null) result.success(null) else result.error(why, null, null)
            }
            "set" -> {
                camera.set(args(call))
                result.success(null)
            }
            "take" -> camera.photo(call.argument<String>("folder") ?: "", call.argument<Boolean>("raw") ?: false) { files, why ->
                if (files != null) result.success(files) else result.error(why ?: "failed", null, null)
            }
            "row" -> camera.row(call.argument<String>("folder") ?: "", call.argument<List<Map<String, Any?>>>("steps") ?: emptyList()) { all, why ->
                if (all != null) result.success(all) else result.error(why ?: "failed", null, null)
            }
            "grey" -> result.success(camera.grey(call.arguments as? List<*> ?: emptyList<Any>()))
            "keys" -> {
                Keys.on = call.arguments as? Boolean ?: true
                result.success(null)
            }
            "close" -> camera.close { result.success(null) }
            "facts" -> {
                val now = camera.facts()
                later(result) { cameras.facts() + now }
            }
            "memory" -> later(result) { memory() }
            // The shots stay with the app. Finished photos are for everybody and go into the photos of the phone.
            "places" -> result.success(mapOf("data" to context.filesDir.path, "cache" to context.cacheDir.path))
            "addToPhotos" -> addToPhotos(call, result)
            "share" -> share(call.argument<List<String>>("paths") ?: emptyList(), result)
            "settings" -> {
                show(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun say(what: Map<String, Any>) {
        // The volume keys belong to the shutter only while there is a picture.
        what["status"]?.let { now -> Keys.press = if (now == "running") { how -> say(mapOf("button" to how)) } else null }
        sink?.success(what)
    }

    private fun args(call: MethodCall): Map<String, Any?> =
        (call.arguments as? Map<*, *>)?.entries?.associate { it.key.toString() to it.value } ?: emptyMap()

    /** Does something away from the main thread and answers on it. */
    private fun later(result: MethodChannel.Result, what: () -> Any?) = work.execute {
        val said = try {
            Result.success(what())
        } catch (e: RuntimeException) {
            Result.failure(e)
        }
        main.post { said.fold({ result.success(it) }, { result.error("failed", it.message, null) }) }
    }

    private fun lenses(): List<Map<String, Any?>> {
        val all = cameras.lenses
        val near = cameras.near()
        return all.all.map {
            mapOf(
                "id" to it.id,
                "side" to it.cam.side,
                "factor" to it.factor,
                "focal35" to Math.round(it.focal35).toInt(),
                "flash" to it.cam.flash,
                "focus" to it.cam.focus,
                "raw" to Choice(it.cam, it.ratio, 1.0).raw,
                "maxZoom" to all.most(it.cam.side),
                "name" to "",
                "pro" to cameras.hands(it.cam.id)?.words(
                    closeUp = it.cam.side == Lenses.BACK && near != null,
                    rawHere = Choice(it.cam, it.ratio, 1.0).raw,
                ),
            )
        }
    }

    /** Megabytes that this app uses, shared ones by their part. */
    private fun memory(): Double {
        val info = Debug.MemoryInfo()
        Debug.getMemoryInfo(info)
        return info.totalPss / 1024.0
    }

    private fun addToPhotos(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: ""
        val name = call.argument<String>("name") ?: path.substringAfterLast('/')
        val add = { later(result) { Album.add(context, path, name) } }
        if (!Album.needsPermission) return add()
        permit(PHOTOS, Manifest.permission.WRITE_EXTERNAL_STORAGE) { ok -> if (ok) add() else result.success("refused") }
    }

    private fun share(paths: List<String>, result: MethodChannel.Result) {
        val ok = paths.isNotEmpty() && try {
            show(Files.sheet(activity ?: context, paths))
        } catch (_: IllegalArgumentException) {
            // A file outside the places of yfcm.
            false
        }
        if (ok) result.success(null) else result.error("share", null, null)
    }

    private fun show(intent: Intent): Boolean = try {
        val from = activity
        if (from == null) context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) else from.startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    // ---- permissions

    private fun permit(number: Int, name: String, then: (Boolean) -> Unit) {
        if (ContextCompat.checkSelfPermission(context, name) == PackageManager.PERMISSION_GRANTED) return then(true)
        asking[number]?.let {
            it += then
            return
        }
        val from = activity
        if (from == null || !asked.add(number)) return then(false)
        asking[number] = mutableListOf(then)
        Around.asked(context, name)
        from.requestPermissions(arrayOf(name), number)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray): Boolean {
        val waiting = asking.remove(requestCode) ?: return false
        // Empty when the question was interrupted. Then it may be asked again.
        if (grantResults.isEmpty()) asked.remove(requestCode)
        val ok = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        waiting.forEach { it(ok) }
        return true
    }

    private companion object {
        const val CAMERA = 7101
        const val PHOTOS = 7102
        const val EARS = 7104
    }
}
