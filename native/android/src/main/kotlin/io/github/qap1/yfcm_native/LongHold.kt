package io.github.qap1.yfcm_native

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.core.CameraControl

/** Light and focus of the newest frame. */
internal class Lit(result: TotalCaptureResult) {
    val iso: Int? = result.get(CaptureResult.SENSOR_SENSITIVITY)
    val time: Long? = result.get(CaptureResult.SENSOR_EXPOSURE_TIME)
    val focus: Float? = result.get(CaptureResult.LENS_FOCUS_DISTANCE)
}

/**
 * Keeps the camera as it is for long light: the same light, colour and focus for all frames, and each of them as long as it
 * may be. How the phone stands goes into the engine meanwhile, which lays the frames on each other with it.
 */
internal class LongHold(context: Context) : SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var live = 0

    /** Whether it holds now. */
    var on = false
        private set

    fun start(control: CameraControl, about: CameraCharacteristics?, seen: Lit?, wish: Double, live: Int) {
        val can = about?.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
        val byHand = CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR in can
        val isos = about?.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE)
        val times = about?.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
        val longest = about?.get(CameraCharacteristics.SENSOR_INFO_MAX_FRAME_DURATION) ?: 0L
        val near = about?.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f
        val iso = seen?.iso
        val time = seen?.time
        val focus = seen?.focus
        control.applyInteropAsync(
            Camera2Interop.forCameraControl { c ->
                c.setCaptureRequestOption(CaptureRequest.CONTROL_AWB_LOCK, true)
                if (byHand && isos != null && times != null && iso != null && time != null) {
                    val most = if (longest > 0) minOf(times.upper, longest) else times.upper
                    val (i, t) = Share.light(iso, time, (wish * 1e9).toLong(), isos.lower..isos.upper, times.lower..most)
                    c.setCaptureRequestOption(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_OFF)
                    c.setCaptureRequestOption(CaptureRequest.SENSOR_SENSITIVITY, i)
                    c.setCaptureRequestOption(CaptureRequest.SENSOR_EXPOSURE_TIME, t)
                    c.setCaptureRequestOption(CaptureRequest.SENSOR_FRAME_DURATION, t)
                } else {
                    // Its own light, held. Frames stay short, and more of them are added.
                    c.setCaptureRequestOption(CaptureRequest.CONTROL_AE_LOCK, true)
                }
                // A lens that looks for focus breathes, and then no frame fits on another.
                if (byHand && near > 0f && focus != null) {
                    c.setCaptureRequestOption(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_OFF)
                    c.setCaptureRequestOption(CaptureRequest.LENS_FOCUS_DISTANCE, focus)
                }
            },
        )
        this.live = live
        if (on) return
        on = true
        val turn = sensors.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR) ?: return
        sensors.registerListener(this, turn, SensorManager.SENSOR_DELAY_GAME)
    }

    /** Gives the camera back to itself. */
    fun stop(control: CameraControl?) {
        if (!on) return
        on = false
        sensors.unregisterListener(this)
        control?.applyInteropAsync(
            Camera2Interop.forCameraControl { c ->
                for (key in listOf(
                    CaptureRequest.CONTROL_AWB_LOCK,
                    CaptureRequest.CONTROL_AE_LOCK,
                    CaptureRequest.CONTROL_AE_MODE,
                    CaptureRequest.SENSOR_SENSITIVITY,
                    CaptureRequest.SENSOR_EXPOSURE_TIME,
                    CaptureRequest.SENSOR_FRAME_DURATION,
                    CaptureRequest.CONTROL_AF_MODE,
                    CaptureRequest.LENS_FOCUS_DISTANCE,
                )) {
                    c.clearCaptureRequestOption(key)
                }
            },
        )
    }

    override fun onSensorChanged(event: SensorEvent) {
        // Width first here, last in the engine. It brings the axes of the phone to those of the world.
        val q = FloatArray(4)
        SensorManager.getQuaternionFromVector(q, event.values)
        Native.motion(live, q[1], q[2], q[3], q[0])
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
