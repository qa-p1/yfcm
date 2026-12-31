package io.github.qap1.yfcm_native

import android.graphics.ImageFormat
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.hardware.camera2.params.ColorSpaceTransform
import android.hardware.camera2.params.RggbChannelVector
import android.os.Build
import android.os.SystemClock
import android.util.Rational
import androidx.camera.camera2.interop.CameraControlCamera2Interop
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.core.Camera
import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/** What Dart asked for, see `ProAsk` in `lib/core/capture/pro.dart`. Null stays with the phone. */
internal data class Ask(
    val iso: Double? = null,
    val shutter: Double? = null,
    val focus: Double? = null,
    val aperture: Double? = null,
    val kelvin: Double? = null,
    val tint: Double = 0.0,
    val meter: String = "whole",
    val kind: String = "auto",
    val format: String = "usual",
    val size: Int = 0,
    val closeUp: String = "auto",
) {
    val light get() = iso != null || shutter != null
    val raw get() = kind == "natural" || format == "raw" || format == "both"

    companion object {
        fun read(m: Map<*, *>): Ask {
            fun number(k: String) = (m[k] as? Number)?.toDouble()
            return Ask(
                number("iso"), number("shutter"), number("focus"), number("aperture"), number("kelvin"), number("tint") ?: 0.0,
                m["meter"] as? String ?: "whole", m["kind"] as? String ?: "auto", m["format"] as? String ?: "usual",
                (m["size"] as? Number)?.toInt() ?: 0, m["closeUp"] as? String ?: "auto",
            )
        }
    }
}

/** What of the light and the lens a camera lets us hold, and in which numbers. */
internal class Hands(c: CameraCharacteristics, val sizes: List<Int>) {
    private val can = c.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
    private val sensor = CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR in can

    val isos: ClosedFloatingPointRange<Double>? = c.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE)
        ?.takeIf { sensor }?.let { it.lower.toDouble()..it.upper.toDouble() }

    /** Seconds. */
    val times: ClosedFloatingPointRange<Double>? = c.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
        ?.takeIf { sensor }?.let { it.lower / 1e9..it.upper / 1e9 }

    /** One over metres, at the nearest place. 0 when the lens stands still. */
    val near: Double = (c.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f).toDouble()
    val focus = near > 0 && CameraMetadata.CONTROL_AF_MODE_OFF in (c.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES) ?: IntArray(0))
    val apertures: List<Double> =
        c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_APERTURES)?.map { (it * 100.0).roundToInt() / 100.0 }?.takeIf { it.size > 1 && sensor }
            ?: emptyList()
    private val places = (c.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0) > 0
    val raw = CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_RAW in can

    /** Measured by the maker. Without it nobody knows what a number of kelvin means for this sensor. */
    val white: White? =
        if (CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_POST_PROCESSING in can) measured(c) else null

    /** From Android 16 on some phones take kelvin as it is. */
    val kelvins: ClosedFloatingPointRange<Double>? =
        if (white == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
            c.get(CameraCharacteristics.COLOR_CORRECTION_COLOR_TEMPERATURE_RANGE)?.let { it.lower.toDouble()..it.upper.toDouble() }
        } else {
            null
        }

    /** The phone itself finds the other one when only ISO or only the time is held. */
    val follows: Set<Int> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
        c.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_PRIORITY_MODES)?.toSet() ?: emptySet()
    } else {
        emptySet()
    }

    /** The words of `ProCan`. */
    fun words(closeUp: Boolean, rawHere: Boolean): Map<String, Any> {
        val out = hashMapOf<String, Any>(
            "focus" to focus,
            "apertures" to apertures,
            "closeUp" to closeUp,
            "meters" to if (places) listOf("whole", "centre", "spot", "highlights") else listOf("whole", "highlights"),
            "kinds" to listOfNotNull("auto", "natural".takeIf { rawHere }, "night", "max".takeIf { sizes.size > 1 }),
            // Android joins nothing for an app, so yfcm takes the row and joins it itself.
            "joinsNight" to true,
            "formats" to if (rawHere) listOf("usual", "both", "raw") else listOf("usual"),
            "sizes" to if (sizes.size > 1) sizes else emptyList(),
        )
        isos?.let { out["iso"] = listOf(it.start, it.endInclusive) }
        times?.let { out["shutter"] = listOf(it.start, it.endInclusive) }
        val kelvin = if (white != null) 2000.0..10000.0 else kelvins
        kelvin?.let {
            out["kelvin"] = listOf(max(it.start, 2000.0), it.endInclusive.coerceAtMost(10000.0))
            out["tint"] = true
            out["grey"] = white != null
        }
        return out
    }

    private fun measured(c: CameraCharacteristics): White? {
        fun table(t: ColorSpaceTransform?) = t?.let { DoubleArray(9) { i -> it.getElement(i % 3, i / 3).toDouble() } }
        fun one(kind: Int?, sensor: ColorSpaceTransform?, own: ColorSpaceTransform?, forward: ColorSpaceTransform?): Measured? {
            val plain = table(sensor) ?: return null
            // The maker measures one phone, and says how this one differs from it.
            val with = table(own)?.let { White.times9(it, plain) } ?: plain
            if (with.all { it == 0.0 }) return null
            return Measured(lamp(kind ?: return null), with, table(forward)?.takeIf { f -> f.any { it != 0.0 } })
        }
        val first = one(
            c.get(CameraCharacteristics.SENSOR_REFERENCE_ILLUMINANT1), c.get(CameraCharacteristics.SENSOR_COLOR_TRANSFORM1),
            c.get(CameraCharacteristics.SENSOR_CALIBRATION_TRANSFORM1), c.get(CameraCharacteristics.SENSOR_FORWARD_MATRIX1),
        ) ?: return null
        val second = one(
            c.get(CameraCharacteristics.SENSOR_REFERENCE_ILLUMINANT2)?.toInt(), c.get(CameraCharacteristics.SENSOR_COLOR_TRANSFORM2),
            c.get(CameraCharacteristics.SENSOR_CALIBRATION_TRANSFORM2), c.get(CameraCharacteristics.SENSOR_FORWARD_MATRIX2),
        )
        return White(first, second)
    }

    /** The colour of the lamps that makers measure with. */
    private fun lamp(kind: Int): Double = when (kind) {
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_STANDARD_A, CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_TUNGSTEN -> 2856.0
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_ISO_STUDIO_TUNGSTEN -> 3200.0
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_WHITE_FLUORESCENT -> 3450.0
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_COOL_WHITE_FLUORESCENT, CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_FLUORESCENT -> 4150.0
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_STANDARD_B -> 4874.0
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_D50, CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_DAY_WHITE_FLUORESCENT -> 5000.0
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_D65, CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_CLOUDY_WEATHER -> 6504.0
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_DAYLIGHT_FLUORESCENT -> 6430.0
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_STANDARD_C -> 6774.0
        CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_D75, CameraMetadata.SENSOR_REFERENCE_ILLUMINANT1_SHADE -> 7504.0
        else -> 5503.0
    }
}

/**
 * Light, focus and white that a person holds by hand. Everything runs on the main thread. When only one of ISO and time is
 * held and the phone cannot find the other one, it is followed here by how bright the picture is.
 */
internal class ProControls {
    var ask = Ask()
        private set

    /** Of the camera in use. */
    var hands: Hands? = null
        private set
    private var camera: Camera? = null
    private var told: Ask? = null

    // What the camera did with the newest frame. [iso] has nothing added afterwards, as a request needs it.
    private var iso = 0.0
    private var time = 0.0
    private var moving = false
    private var diopters = 0.0
    private var gains: Gains? = null
    private var table: DoubleArray? = null

    /** The one of ISO and time that is not held, as it was set last. */
    private var free: Double? = null
    private var ev = 0.0
    private var goal = 0.18
    private var off = 0.0

    fun take(args: Map<String, Any?>) {
        (args["pro"] as? Map<*, *>)?.let { ask = Ask.read(it) }
        (args["ev"] as? Number)?.let { ev = it.toDouble() }
    }

    /** A camera was opened. It knows nothing of what was asked before. */
    fun use(camera: Camera?, hands: Hands?) {
        this.camera = camera
        this.hands = hands
        told = null
        free = null
    }

    /** Tells the camera what has changed. */
    fun apply() {
        val was = told
        if (was == ask || camera == null) return
        val now = ask
        told = now
        if (was?.iso != now.iso || was?.shutter != now.shutter) free = null
        write { c ->
            light(c)
            focus(c, now.focus)
            white(c)
            val f = now.aperture
            if (f != null && hands?.apertures?.contains(f) == true) {
                c.setCaptureRequestOption(CaptureRequest.LENS_APERTURE, f.toFloat())
            } else {
                c.clearCaptureRequestOption(CaptureRequest.LENS_APERTURE)
            }
        }
    }

    /** Says all of it again, after a row changed it. */
    fun again() {
        told = null
        write { c ->
            light(c)
            focus(c, ask.focus)
            white(c)
        }
        told = ask
    }

    private fun write(what: (CameraControlCamera2Interop) -> Unit) {
        camera?.cameraControl?.applyInteropAsync(Camera2Interop.forCameraControl { c -> what(c) })
    }

    // ---- light

    /** True while a photo needs another light than the live picture, because the exposure is a long one. */
    val long get() = (ask.shutter ?: 0.0) > Exposure.SHOWN && hands?.isos != null

    /** ISO and time as they are to be used for a photo. Null when the phone finds them. */
    private fun wanted(): Pair<Double, Double>? {
        val isos = hands?.isos ?: return null
        val times = hands?.times ?: return null
        if (!ask.light) return null
        if (free == null) free = if (ask.iso == null) iso.takeIf { it > 0 } else time.takeIf { it > 0 }
        val i = ask.iso ?: free ?: isos.start
        val t = ask.shutter ?: free ?: 0.01
        return t.coerceIn(times) to i.coerceIn(isos)
    }

    /** The phone does it, from Android 16 on. */
    private fun priority(): Int? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA || (ask.iso == null) == (ask.shutter == null) || long) return null
        val mode = if (ask.iso != null) {
            CameraMetadata.CONTROL_AE_PRIORITY_MODE_SENSOR_SENSITIVITY_PRIORITY
        } else {
            CameraMetadata.CONTROL_AE_PRIORITY_MODE_SENSOR_EXPOSURE_TIME_PRIORITY
        }
        return mode.takeIf { it in (hands?.follows ?: emptySet()) }
    }

    private fun light(c: CameraControlCamera2Interop, photo: Boolean = false) {
        val want = wanted()
        val mode = priority()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA && hands?.follows?.isNotEmpty() == true) {
            if (want != null && mode != null) {
                c.setCaptureRequestOption(CaptureRequest.CONTROL_AE_PRIORITY_MODE, mode)
            } else {
                c.clearCaptureRequestOption(CaptureRequest.CONTROL_AE_PRIORITY_MODE)
            }
        }
        if (want == null) {
            c.clearCaptureRequestOption(CaptureRequest.CONTROL_AE_MODE)
            c.clearCaptureRequestOption(CaptureRequest.SENSOR_EXPOSURE_TIME)
            c.clearCaptureRequestOption(CaptureRequest.SENSOR_SENSITIVITY)
            c.clearCaptureRequestOption(CaptureRequest.SENSOR_FRAME_DURATION)
            return
        }
        val isos = hands?.isos ?: return
        set(c, if (photo) want else Exposure.shown(want.first, want.second, isos), mode != null)
    }

    private fun set(c: CameraControlCamera2Interop, light: Pair<Double, Double>, found: Boolean = false) {
        val nanos = (light.first * 1e9).roundToLong()
        c.setCaptureRequestOption(
            CaptureRequest.CONTROL_AE_MODE,
            if (found) CameraMetadata.CONTROL_AE_MODE_ON else CameraMetadata.CONTROL_AE_MODE_OFF,
        )
        c.setCaptureRequestOption(CaptureRequest.SENSOR_EXPOSURE_TIME, nanos)
        c.setCaptureRequestOption(CaptureRequest.SENSOR_SENSITIVITY, light.second.roundToInt())
        // The camera makes it longer by itself where it must.
        c.setCaptureRequestOption(CaptureRequest.SENSOR_FRAME_DURATION, max(nanos, 33_333_333L))
    }

    /** The next photo gets its long exposure, and afterwards the live picture its short one again. */
    fun photo(on: Boolean) {
        if (long) write { light(it, on) }
    }

    /**
     * How bright the picture is now, 0 to 1, some times a second. While the phone finds the light, this is what it takes for
     * right. Afterwards the free one of ISO and time goes after it.
     */
    fun bright(now: Double) {
        if (now < 0) return
        val want = wanted()
        if (want == null) {
            // Very dark and very bright scenes are meant to look like that, so only a part of it counts.
            goal += ((now / 2.0.pow(ev)).coerceIn(0.08, 0.35) - goal) * 0.1
            off = 0.0
            return
        }
        val away = ln(max(now, 1e-4) / (goal * 2.0.pow(ev))) / ln(2.0)
        off += (away - off) * 0.4
        if (priority() != null || (ask.iso == null) == (ask.shutter == null)) return
        // Small steps would never end, and a part of the way keeps it from swinging.
        if (abs(off) < 0.12) return
        val range = (if (ask.iso == null) hands?.isos else hands?.times) ?: return
        val before = free ?: return
        // The screen shows only a part of a long time, so more than this cannot be seen here.
        val to = (before * 2.0.pow(-off.coerceIn(-2.0, 2.0) * 0.35)).coerceIn(range)
        if (abs(ln(to / before)) < 0.02) return
        free = to
        write { light(it) }
    }

    // ---- focus and white

    private fun focus(c: CameraControlCamera2Interop, at: Double?) {
        val near = hands?.takeIf { it.focus }?.near
        if (at == null || near == null) {
            c.clearCaptureRequestOption(CaptureRequest.CONTROL_AF_MODE)
            c.clearCaptureRequestOption(CaptureRequest.LENS_FOCUS_DISTANCE)
        } else {
            c.setCaptureRequestOption(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_OFF)
            c.setCaptureRequestOption(CaptureRequest.LENS_FOCUS_DISTANCE, (at.coerceIn(0.0, 1.0) * near).toFloat())
        }
    }

    private fun white(c: CameraControlCamera2Interop) {
        val hands = hands ?: return
        val kelvin = ask.kelvin
        val own = hands.white
        if (kelvin == null || (own == null && hands.kelvins == null)) {
            for (key in listOf(CaptureRequest.CONTROL_AWB_MODE, CaptureRequest.COLOR_CORRECTION_MODE)) c.clearCaptureRequestOption(key)
            c.clearCaptureRequestOption(CaptureRequest.COLOR_CORRECTION_GAINS)
            c.clearCaptureRequestOption(CaptureRequest.COLOR_CORRECTION_TRANSFORM)
            return
        }
        c.setCaptureRequestOption(CaptureRequest.CONTROL_AWB_MODE, CameraMetadata.CONTROL_AWB_MODE_OFF)
        if (own == null) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA) return
            c.setCaptureRequestOption(CaptureRequest.COLOR_CORRECTION_MODE, CameraMetadata.COLOR_CORRECTION_MODE_CCT)
            c.setCaptureRequestOption(CaptureRequest.COLOR_CORRECTION_COLOR_TEMPERATURE, kelvin.roundToInt())
            c.setCaptureRequestOption(CaptureRequest.COLOR_CORRECTION_COLOR_TINT, ask.tint.roundToInt().coerceIn(-50, 50))
            return
        }
        val g = own.gains(kelvin, ask.tint)
        // The smallest gain is 1, or white would not become white where the sensor is full.
        val least = minOf(g.red, 1.0, g.blue)
        val green = (1 / least).toFloat()
        c.setCaptureRequestOption(CaptureRequest.COLOR_CORRECTION_MODE, CameraMetadata.COLOR_CORRECTION_MODE_TRANSFORM_MATRIX)
        c.setCaptureRequestOption(
            CaptureRequest.COLOR_CORRECTION_GAINS,
            RggbChannelVector((g.red / least).toFloat(), green, green, (g.blue / least).toFloat()),
        )
        val m = own.colours(kelvin) ?: table ?: return
        c.setCaptureRequestOption(
            CaptureRequest.COLOR_CORRECTION_TRANSFORM,
            ColorSpaceTransform(Array(9) { Rational((m[it] * 10_000).roundToInt(), 10_000) }),
        )
    }

    /** Measures white on what is in the middle: kelvin and tint, or null. */
    fun grey(middle: List<*>): List<Double>? {
        val seen = middle.mapNotNull { (it as? Number)?.toDouble() }.toDoubleArray()
        val (kelvin, tint) = hands?.white?.grey(seen, gains ?: return null, table ?: return null) ?: return null
        return listOf(kelvin.coerceIn(2000.0, 10000.0), tint.coerceIn(-100.0, 100.0))
    }

    // ---- what the camera says

    /** Every frame. */
    fun result(r: TotalCaptureResult) {
        r.get(CaptureResult.SENSOR_SENSITIVITY)?.let { iso = it.toDouble() }
        r.get(CaptureResult.SENSOR_EXPOSURE_TIME)?.let { time = it / 1e9 }
        r.get(CaptureResult.LENS_FOCUS_DISTANCE)?.let { diopters = it.toDouble() }
        moving = r.get(CaptureResult.LENS_STATE) == CameraMetadata.LENS_STATE_MOVING
        r.get(CaptureResult.COLOR_CORRECTION_GAINS)?.let {
            val green = (it.greenEven + it.greenOdd) / 2.0
            if (green > 0 && it.red > 0 && it.blue > 0) gains = Gains(it.red / green, it.blue / green)
        }
        r.get(CaptureResult.COLOR_CORRECTION_TRANSFORM)?.let { t ->
            table = DoubleArray(9) { t.getElement(it % 3, it / 3).toDouble() }
        }
    }

    /** The words of `ProNow`, four times a second. */
    fun words(lens: Double?): Map<String, Any?> {
        val hands = hands
        val white = ask.kelvin?.let { it to ask.tint } ?: gains?.let { g -> hands?.white?.find(g) }
        return mapOf(
            "focus" to if (hands != null && hands.near > 0) (diopters / hands.near).coerceIn(0.0, 1.0) else null,
            "kelvin" to white?.first,
            "tint" to white?.second,
            "off" to if (ask.light) off else 0.0,
            "lens" to lens,
        )
    }

    /** ISO and time that are shown to the person: with a long exposure those of the photo. */
    val said: Pair<Double, Double>? get() = if (long) wanted() else null

    /** How near the lens stands, 0 to 1, and whether it is still on its way. */
    val nearness: Double get() = hands?.near?.takeIf { it > 0 }?.let { diopters / it } ?: 0.0

    // ---- a row

    /** The light that a row begins with. */
    fun base(): Pair<Double, Double>? = wanted() ?: (time to iso).takeIf { time > 0 && iso > 0 && hands?.isos != null }

    /** Sets one step of a row, and gives back what tells when the camera has followed. */
    fun step(base: Pair<Double, Double>?, by: Double, at: Double?): () -> Boolean {
        val isos = hands?.isos
        val times = hands?.times
        val since = SystemClock.elapsedRealtime()
        val want = if (base == null || isos == null || times == null) null else {
            // A hand holds no more than this still, unless the person chose a longer time.
            val most = times.start..max(times.start, minOf(times.endInclusive, max(base.first, 1.0 / 8)))
            Exposure.lit(base.first, base.second, by, most, isos)
        }
        write { c ->
            if (want != null) set(c, want)
            if (at != null) focus(c, at)
        }
        val near = hands?.near ?: 0.0
        return {
            val lit = want == null || (abs(ln(time / want.first)) < 0.1 && abs(ln(iso / want.second)) < 0.1)
            val there = at == null || (!moving && abs(diopters - at * near) < max(0.05, near * 0.04))
            (lit && there && SystemClock.elapsedRealtime() - since > 60) || SystemClock.elapsedRealtime() - since > 1500
        }
    }
}

/** Sizes of photos of a camera, also those that take a little longer. */
internal fun jpegs(c: CameraCharacteristics): List<Pair<Int, Int>> {
    val map = c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: return emptyList()
    val all = (map.getOutputSizes(ImageFormat.JPEG)?.toList() ?: emptyList()) +
        (map.getHighResolutionOutputSizes(ImageFormat.JPEG)?.toList() ?: emptyList())
    return all.map { it.width to it.height }.distinct()
}
