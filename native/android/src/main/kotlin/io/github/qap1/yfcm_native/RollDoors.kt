package io.github.qap1.yfcm_native

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Handler
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.util.concurrent.Executors

/** What the roll asks the phone for: its photos, a lock, what is in a picture, where it is, and the other yf apps. */
internal class RollDoors(context: Context, messenger: BinaryMessenger, main: Handler) {
    private val screen = Screen(context)

    /** A thread of its own, because small pictures come by the hundred and must not hold up a photo. */
    private val work = Executors.newFixedThreadPool(3) { Thread(it, "yfcm.roll") }
    private val library = Library(context, screen, work, main)
    private val place = PlaceDoor(context, screen)
    private val doors = mapOf(
        "yfcm/library" to library,
        "yfcm/private" to PrivateDoor(context, screen, work, main),
        "yfcm/sight" to Sight(context, work, main),
        "yfcm/place" to place,
        "yfcm/friends" to Friends(context, screen),
    ).map { (name, who) -> MethodChannel(messenger, name).also { it.setMethodCallHandler(who) } }
    private val changes = EventChannel(messenger, "yfcm/library/changes").also { it.setStreamHandler(library) }

    fun attach(to: ActivityPluginBinding) = screen.attach(to)

    /** [gone] says that no answer can come any more. */
    fun detach(gone: Boolean) = screen.detach(gone)

    fun end() {
        doors.forEach { it.setMethodCallHandler(null) }
        changes.setStreamHandler(null)
        library.onCancel(null)
        place.end()
        work.shutdown()
    }
}

/** The page that is on the screen, for questions of the system that need one. */
internal class Screen(private val context: Context) :
    PluginRegistry.RequestPermissionsResultListener,
    PluginRegistry.ActivityResultListener {
    private var binding: ActivityPluginBinding? = null
    private val permits = HashMap<Int, () -> Unit>()
    private val answers = HashMap<Int, (Boolean) -> Unit>()
    private var number = 7200

    val activity: Activity? get() = binding?.activity

    /** Told of each new page, because flags of a window go with it. */
    var onAttach: ((Activity) -> Unit)? = null

    fun attach(to: ActivityPluginBinding) {
        binding = to
        to.addRequestPermissionsResultListener(this)
        to.addActivityResultListener(this)
        onAttach?.invoke(to.activity)
    }

    fun detach(gone: Boolean) {
        binding?.removeRequestPermissionsResultListener(this)
        binding?.removeActivityResultListener(this)
        binding = null
        if (!gone) return
        val left = permits.values.toList()
        val open = answers.values.toList()
        permits.clear()
        answers.clear()
        left.forEach { it() }
        open.forEach { it(false) }
    }

    fun has(name: String) = ContextCompat.checkSelfPermission(context, name) == PackageManager.PERMISSION_GRANTED

    /** Asks for permissions, and says when the person has answered, whatever they said. */
    fun permit(names: List<String>, then: () -> Unit) {
        val from = activity ?: return then()
        val n = next()
        permits[n] = then
        from.requestPermissions(names.toTypedArray(), n)
    }

    /** Opens a window of the system and says whether the person agreed. */
    fun ask(open: (Activity, Int) -> Unit, then: (Boolean) -> Unit) {
        val from = activity ?: return then(false)
        val n = next()
        answers[n] = then
        try {
            open(from, n)
        } catch (_: Exception) {
            // `SendIntentException` and what a phone without this window throws.
            answers.remove(n)
            then(false)
        }
    }

    private fun next(): Int {
        number = if (number >= 7999) 7200 else number + 1
        return number
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray): Boolean {
        val then = permits.remove(requestCode) ?: return false
        then()
        return true
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val then = answers.remove(requestCode) ?: return false
        then(resultCode == Activity.RESULT_OK)
        return true
    }
}
