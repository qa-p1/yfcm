package io.github.qap1.yfcm_native

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Handler
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executor
import org.json.JSONException
import org.json.JSONObject

/**
 * What Android offers around the app: the long press on the icon, widgets, what yfcm may use, and the errands. Dart asks over
 * `yfcm/around`. What a person starts outside comes to Dart as a link, over `yfcm/handed` in `Photos.kt`.
 */
internal class Around(
    private val context: Context,
    messenger: BinaryMessenger,
    private val work: Executor,
    private val main: Handler,
    private val activity: () -> Activity?,
) : MethodChannel.MethodCallHandler {
    private val door = MethodChannel(messenger, "yfcm/around").also { it.setMethodCallHandler(this) }

    fun end() = door.setMethodCallHandler(null)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "allowed" -> result.success(allowed())
            "openAllowed" -> {
                show(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
                result.success(null)
            }
            "open" -> {
                val to = Uri.parse(call.arguments as? String ?: "")
                if (to.scheme == "https" && show(Intent(Intent.ACTION_VIEW, to))) {
                    result.success(null)
                } else {
                    result.error("open", null, null)
                }
            }
            "glance" -> {
                val folder = File(call.arguments as? String ?: "")
                work.execute {
                    val cameras = favourites(folder)
                    main.post {
                        behindTheIcon(cameras)
                        // The widgets live in the app and read the folder themselves.
                        context.sendBroadcast(Intent(GLANCE).setPackage(context.packageName))
                        result.success(null)
                    }
                }
            }
            "tookPhotos" -> {
                result.success(Errand.tookPhotos)
                Errand.tookPhotos = false
            }
            "unlock" -> {
                val errand = activity() as? Errand ?: return result.success(false)
                errand.unlock { result.success(it) }
            }
            "answer" -> {
                val errand = activity() as? Errand ?: return result.error("answer", null, null)
                val path = call.arguments as? String ?: ""
                work.execute {
                    val ok = errand.answer(path)
                    main.post { if (ok) result.success(null) else result.error("answer", null, null) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun show(intent: Intent): Boolean = try {
        (activity() ?: context).startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    // ---- what yfcm may use

    private fun allowed(): Map<String, String> {
        val wanted = try {
            context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS).requestedPermissions
        } catch (_: PackageManager.NameNotFoundException) {
            null
        }.orEmpty().toSet()
        val out = LinkedHashMap<String, String>()
        out["camera"] = said(Manifest.permission.CAMERA)
        out["microphone"] = said(Manifest.permission.RECORD_AUDIO)
        // Since Android 10 an app may add photos of its own without a question.
        if (Album.needsPermission) out["photos"] = said(Manifest.permission.WRITE_EXTERNAL_STORAGE)
        val exact = Manifest.permission.ACCESS_FINE_LOCATION
        val about = Manifest.permission.ACCESS_COARSE_LOCATION
        if (exact in wanted || about in wanted) {
            out["place"] = listOf(exact, about).filter { it in wanted }.map { said(it) }.let { all ->
                if ("yes" in all) "yes" else if ("no" in all) "no" else "later"
            }
        }
        return out
    }

    private fun said(right: String): String = when {
        context.checkSelfPermission(right) == PackageManager.PERMISSION_GRANTED -> "yes"
        activity()?.shouldShowRequestPermissionRationale(right) == true -> "no"
        notes(context).getBoolean(right, false) -> "no"
        else -> "later"
    }

    // ---- the long press on the icon

    private class Favourite(val id: String, val name: String, val icon: Icon)

    private fun favourites(folder: File): List<Favourite> = try {
        val all = JSONObject(File(folder, "glance.json").readText()).getJSONArray("cameras")
        (0 until all.length()).map { all.getJSONObject(it) }.map { c ->
            val name = c.optString("picture").takeIf { it.isNotEmpty() && it != "null" }
            val drawn = name?.let { BitmapFactory.decodeFile(File(folder, it).path) }
            val icon = if (drawn == null) Icon.createWithResource(context, context.applicationInfo.icon) else Icon.createWithAdaptiveBitmap(onGround(drawn))
            Favourite(c.getString("id"), c.getString("name"), icon)
        }
    } catch (_: IOException) {
        emptyList()
    } catch (_: JSONException) {
        emptyList()
    }

    /** The launcher cuts its own shape out, and only the middle two thirds are always seen. */
    private fun onGround(camera: Bitmap): Bitmap {
        val side = 324
        val out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        canvas.drawColor(GROUND)
        val by = side * 0.54f / maxOf(camera.width, camera.height)
        val w = camera.width * by
        val h = camera.height * by
        val at = RectF((side - w) / 2, (side - h) / 2, (side + w) / 2, (side + h) / 2)
        canvas.drawBitmap(camera, null, at, Paint(Paint.FILTER_BITMAP_FLAG))
        return out
    }

    private fun behindTheIcon(cameras: List<Favourite>) {
        val shortcuts = context.getSystemService(ShortcutManager::class.java) ?: return
        val app = context.packageManager.getLaunchIntentForPackage(context.packageName)?.component ?: return
        val most = minOf(4, shortcuts.maxShortcutCountPerActivity)
        try {
            shortcuts.dynamicShortcuts = cameras.take(most).mapIndexed { i, c ->
                ShortcutInfo.Builder(context, "camera-${c.id}")
                    .setShortLabel(c.name)
                    .setIcon(c.icon)
                    .setRank(i)
                    .setIntent(Intent(Intent.ACTION_VIEW, Uri.parse("yfcm://camera/${Uri.encode(c.id)}")).setComponent(app))
                    .build()
            }
        } catch (_: IllegalStateException) {
            // The phone was not unlocked yet since it started. The next change brings them.
        }
    }

    companion object {
        /** The folder with what widgets show is new. */
        const val GLANCE = "io.github.qap1.yfcm.GLANCE"
        private const val GROUND = 0xFFF3ECEA.toInt()

        private fun notes(context: Context) = context.getSharedPreferences("asked", Context.MODE_PRIVATE)

        /** Android says no difference between never asked and refused for good, so yfcm remembers that it asked. */
        fun asked(context: Context, right: String) = notes(context).edit().putBoolean(right, true).apply()
    }
}
