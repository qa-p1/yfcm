package io.github.qap1.yfcm_native

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import java.io.File
import kotlin.math.sqrt

/**
 * Several photos with one press, each with its own light or its own distance. Everything runs on the main thread. [step]
 * asks the camera for the next one and gives back what tells that it has followed, [take] takes one photo into a folder.
 */
internal class PhotoRow(
    private val folder: File,
    private val steps: List<Map<String, Any?>>,
    private val step: (ev: Double, focus: Double?) -> () -> Boolean,
    private val take: (into: File, then: (Map<String, Any>?, String?) -> Unit) -> Unit,
    private val done: (List<Map<String, Any>>?, String?) -> Unit,
) {
    private val main = Handler(Looper.getMainLooper())
    private val all = mutableListOf<Map<String, Any>>()
    private var ready: (() -> Boolean)? = null
    private var over = false

    fun start() = next()

    private fun next() {
        val s = steps[all.size]
        val at = all.size
        ready = step((s["ev"] as? Number)?.toDouble() ?: 0.0, (s["focus"] as? Number)?.toDouble())
        // Frames that stop to come must not stop the row.
        main.postDelayed({ if (!over && all.size == at) shoot() }, 2500)
    }

    /** Called with every frame. */
    fun look() {
        if (ready?.invoke() == true) shoot()
    }

    private fun shoot() {
        if (ready == null) return
        ready = null
        val i = all.size
        // Each photo has the same name, so each gets a folder until it is there.
        val into = if (i == 0) folder else File(folder, "next-$i").also { it.mkdirs() }
        take(into) { files, why ->
            if (over) return@take
            val path = files?.get("path") as? String ?: return@take end(why ?: "failed")
            val from = File(path)
            val to = if (i == 0) from else File(folder, "${i + 1}.${from.extension}")
            if (i > 0) {
                if (!from.renameTo(to)) return@take end("save")
                into.deleteRecursively()
            }
            all += mapOf("path" to to.path, "quarters" to (files["quarters"] ?: 0))
            if (all.size == steps.size) end(null) else next()
        }
    }

    private fun end(why: String?) {
        over = true
        ready = null
        if (why == null) done(all, null) else done(null, why)
    }
}

/** How fast the phone turns, in degrees a second, for the steady shot. It runs only while the shutter waits. */
internal class Sway(context: Context) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        // Without a gyroscope nothing comes, and the photo is taken after the longest wait.
        val gyro = sensors.getDefaultSensor(Sensor.TYPE_GYROSCOPE) ?: return
        sink = events
        // A hundred times a second. More would need a permission.
        sensors.registerListener(this, gyro, 10_000)
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        val (x, y, z) = event.values
        sink?.success(Math.toDegrees(sqrt((x * x + y * y + z * z).toDouble())))
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
