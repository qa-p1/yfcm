package io.github.qap1.yfcm_native

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.OrientationEventListener
import io.flutter.plugin.common.EventChannel

/** Degrees between the horizon and the picture, for the level. It runs only while somebody listens. */
internal class Tilt(context: Context) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        val gravity = sensors.getDefaultSensor(Sensor.TYPE_GRAVITY) ?: sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        sink = events
        // 30 times a second, on the main thread.
        if (gravity != null) sensors.registerListener(this, gravity, 33_000)
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        val v = event.values
        Turns.tilt(v[0], v[1], v[2])?.let { sink?.success(it) }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}

/** Each time the phone is shaken: how strong, 0 to 1. It runs only while an instant photo comes. */
internal class Shake(context: Context) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null
    private var shakes = Shakes()

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        // Phones without a gyroscope have no such sensor. There the photo comes by itself or at once.
        val push = sensors.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION) ?: return
        sink = events
        shakes = Shakes()
        sensors.registerListener(this, push, SensorManager.SENSOR_DELAY_GAME)
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        val v = event.values
        shakes.push(v[0], v[1], v[2], event.timestamp)?.let { sink?.success(it) }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}

/** How the phone is held, and whether it looks somewhere else since a place was tapped. */
internal class Motion(context: Context, private val turned: () -> Unit, private val wandered: () -> Unit) :
    SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val gyro: Sensor? = sensors.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    private val wander = Wander()
    private var watching = false

    /** Quarters clockwise that the phone is turned. */
    var held = 0
        private set

    private val way = object : OrientationEventListener(context, SensorManager.SENSOR_DELAY_UI) {
        override fun onOrientationChanged(orientation: Int) {
            held = Turns.held(orientation, held)
            turned()
        }
    }

    fun start() {
        if (way.canDetectOrientation()) way.enable()
    }

    fun stop() {
        way.disable()
        watch(false)
    }

    /** Starts to look for a move away from here, or stops. */
    fun watch(on: Boolean) {
        wander.start()
        if (on == watching || gyro == null) return
        watching = on
        if (on) sensors.registerListener(this, gyro, SensorManager.SENSOR_DELAY_UI) else sensors.unregisterListener(this)
    }

    override fun onSensorChanged(event: SensorEvent) {
        val v = event.values
        if (watching && wander.turned(v[0], v[1], v[2], event.timestamp)) {
            watch(false)
            wandered()
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
