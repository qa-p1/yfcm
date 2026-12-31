package io.github.qap1.yfcm

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import java.io.File
import java.io.IOException
import java.util.Calendar
import java.util.Locale
import org.json.JSONException
import org.json.JSONObject

/** What the app wrote for its widgets: `glance.json` and pictures beside it. `lib/around/glance.dart` makes them. */
internal class Glance private constructor(private val folder: File, private val said: JSONObject) {
    class Camera(val id: String, val name: String, val picture: File?)

    class Photo(val id: String, val picture: File, val words: String)

    fun word(key: String, usual: String): String = said.optJSONObject("words")?.optString(key).orEmpty().ifEmpty { usual }

    val last: Photo? get() = photo(said.optJSONObject("last"))

    /** Of this day in another year. */
    fun memory(day: Calendar): Photo? {
        val key = String.format(Locale.ROOT, "%02d-%02d", day.get(Calendar.MONTH) + 1, day.get(Calendar.DAY_OF_MONTH))
        return photo(said.optJSONObject("memories")?.optJSONObject(key))
    }

    val cameras: List<Camera>
        get() {
            val all = said.optJSONArray("cameras") ?: return emptyList()
            return (0 until all.length()).mapNotNull { all.optJSONObject(it) }.map { c ->
                Camera(c.optString("id"), c.optString("name"), if (c.isNull("picture")) null else File(folder, c.optString("picture")))
            }
        }

    private fun photo(j: JSONObject?): Photo? {
        val name = j?.optString("picture").orEmpty()
        return if (j == null || name.isEmpty()) null else Photo(j.optString("id"), File(folder, name), j.optString("words"))
    }

    companion object {
        fun read(context: Context): Glance {
            val folder = File(context.filesDir, "glance")
            val said = try {
                JSONObject(File(folder, "glance.json").readText())
            } catch (_: IOException) {
                JSONObject()
            } catch (_: JSONException) {
                JSONObject()
            }
            return Glance(folder, said)
        }

        /** No larger than needed: a widget may carry only a few megabytes. */
        fun open(file: File, longest: Int): Bitmap? {
            val o = BitmapFactory.Options()
            o.inJustDecodeBounds = true
            BitmapFactory.decodeFile(file.path, o)
            val side = maxOf(o.outWidth, o.outHeight)
            if (side <= 0) return null
            o.inJustDecodeBounds = false
            o.inSampleSize = 1
            while (side / o.inSampleSize > longest) o.inSampleSize *= 2
            return BitmapFactory.decodeFile(file.path, o)
        }
    }
}

internal fun Context.link(what: String, id: String = ""): PendingIntent {
    val to = Uri.parse(if (id.isEmpty()) "yfcm://$what" else "yfcm://$what/${Uri.encode(id)}")
    val intent = Intent(Intent.ACTION_VIEW, to, this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
}

abstract class YfcmWidget : AppWidgetProvider() {
    protected abstract fun draw(context: Context, id: Int): RemoteViews

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, draw(context, id))
    }

    /** The app says it when a photo or a favourite is new. */
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action != GLANCE) return
        val manager = AppWidgetManager.getInstance(context) ?: return
        onUpdate(context, manager, manager.getAppWidgetIds(ComponentName(context, javaClass)))
    }

    private companion object {
        const val GLANCE = "io.github.qap1.yfcm.GLANCE"
    }
}

/** One photo over the whole widget, or a sentence while there is none. */
abstract class PhotoWidget : YfcmWidget() {
    internal abstract fun photo(glance: Glance): Glance.Photo?

    internal abstract fun empty(glance: Glance): String

    override fun draw(context: Context, id: Int): RemoteViews {
        val glance = Glance.read(context)
        val photo = photo(glance)
        val picture = photo?.let { Glance.open(it.picture, 900) }
        val views = RemoteViews(context.packageName, R.layout.widget_photo)
        if (photo != null && picture != null) {
            views.setViewVisibility(R.id.photo, View.VISIBLE)
            views.setViewVisibility(R.id.empty, View.GONE)
            views.setViewVisibility(R.id.words, if (photo.words.isEmpty()) View.GONE else View.VISIBLE)
            views.setImageViewBitmap(R.id.photo, picture)
            views.setTextViewText(R.id.words, photo.words)
            views.setOnClickPendingIntent(android.R.id.background, context.link("roll", photo.id))
        } else {
            views.setViewVisibility(R.id.photo, View.GONE)
            views.setViewVisibility(R.id.words, View.GONE)
            views.setViewVisibility(R.id.empty, View.VISIBLE)
            views.setTextViewText(R.id.says, empty(glance))
            views.setOnClickPendingIntent(android.R.id.background, context.link("roll"))
        }
        return views
    }
}

class LastPhotoWidget : PhotoWidget() {
    internal override fun photo(glance: Glance) = glance.last

    internal override fun empty(glance: Glance) = glance.word("none", "Your next photo shows up here.")
}

/** Drawn anew several times a day, so that it changes soon after midnight. */
class MemoryWidget : PhotoWidget() {
    internal override fun photo(glance: Glance) = glance.memory(Calendar.getInstance())

    internal override fun empty(glance: Glance) = glance.word("quiet", "No photo of this day yet.")
}

/** Up to four favourites, each opens that camera. */
class CamerasWidget : YfcmWidget() {
    override fun draw(context: Context, id: Int): RemoteViews {
        val all = Glance.read(context).cameras.ifEmpty { Names.read(context).take(4) }
        val views = RemoteViews(context.packageName, R.layout.widget_cameras)
        views.removeAllViews(R.id.row)
        for (c in all.take(4)) views.addView(R.id.row, face(context, c, R.layout.widget_camera_cell))
        return views
    }
}

/** One camera that the person chose. */
class OneCameraWidget : YfcmWidget() {
    override fun draw(context: Context, id: Int): RemoteViews {
        val chosen = Names.of(context, id)
        val hearts = Glance.read(context).cameras
        val camera = hearts.firstOrNull { it.id == chosen }
            ?: Names.read(context).let { all -> all.firstOrNull { it.id == chosen } ?: hearts.firstOrNull() ?: all.firstOrNull() }
        return face(context, camera ?: Glance.Camera("", "yfcm", null), R.layout.widget_camera)
    }

    override fun onDeleted(context: Context, ids: IntArray) = Names.forget(context, ids)
}

private fun face(context: Context, camera: Glance.Camera, layout: Int): RemoteViews {
    val views = RemoteViews(context.packageName, layout)
    val drawn = camera.picture?.let { Glance.open(it, 300) }
    if (drawn == null) views.setImageViewResource(R.id.body, R.drawable.ic_note) else views.setImageViewBitmap(R.id.body, drawn)
    views.setTextViewText(R.id.name, camera.name)
    views.setOnClickPendingIntent(android.R.id.background, context.link("camera", camera.id))
    return views
}

/** The names of all cameras, out of the same file that the app reads, and which one each widget shows. */
internal object Names {
    private const val FILE = "flutter_assets/assets/cameras.jsonl"

    fun read(context: Context): List<Glance.Camera> = try {
        context.assets.open(FILE).bufferedReader().useLines { lines ->
            lines.filter { it.isNotBlank() }.map { JSONObject(it) }.map { Glance.Camera(it.getString("id"), it.getString("name"), null) }.toList()
        }
    } catch (_: IOException) {
        emptyList()
    } catch (_: JSONException) {
        emptyList()
    }

    private fun notes(context: Context) = context.getSharedPreferences("widgets", Context.MODE_PRIVATE)

    fun of(context: Context, widget: Int): String = notes(context).getString("$widget", null).orEmpty()

    fun choose(context: Context, widget: Int, camera: String) = notes(context).edit().putString("$widget", camera).apply()

    fun forget(context: Context, widgets: IntArray) {
        val to = notes(context).edit()
        widgets.forEach { to.remove("$it") }
        to.apply()
    }
}
