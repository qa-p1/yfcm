package io.github.qap1.yfcm_native

import android.content.Context
import android.graphics.ImageFormat
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.os.Build
import android.util.Size

/** Asks the phone which cameras it has. It opens none and needs no permission. */
internal class Cameras(context: Context) {
    private val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager

    /** Read once. A camera can come and go only on computers, where [forget] is called when one is missing. */
    @Volatile private var known: Lenses? = null

    val lenses: Lenses
        @Synchronized get() = known ?: Lenses(read()).also { if (it.all.isNotEmpty()) known = it }

    fun forget() {
        known = null
        held.clear()
    }

    private val held = java.util.concurrent.ConcurrentHashMap<String, Hands>()

    /** What of a camera can be held by hand. */
    fun hands(id: String): Hands? = held[id] ?: about(id)?.let { c -> Hands(c, Sizes.megapixels(jpegs(c))).also { held[id] = it } }

    /** The lens for things that are very close: one that sees more and stands nearer than the usual one, if there is one. */
    fun near(): Seen? {
        val back = lenses.all.filter { it.cam.side == Lenses.BACK }
        fun closest(s: Seen) = about(s.id)?.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f
        val usual = back.firstOrNull() ?: return null
        return back.filter { it.factor < 0.95 }.maxByOrNull(::closest)?.takeIf { closest(it) > closest(usual) * 1.2f }
    }

    fun about(id: String): CameraCharacteristics? = try {
        manager.getCameraCharacteristics(id)
    } catch (_: CameraAccessException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }

    private fun read(): List<Cam> = try {
        manager.cameraIdList.mapNotNull { id -> about(id)?.let { cam(id, it) } }
    } catch (_: CameraAccessException) {
        emptyList()
    }

    private fun cam(id: String, c: CameraCharacteristics): Cam? {
        val can = c.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: return null
        // Cameras for depth and the like make no pictures.
        if (CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_BACKWARD_COMPATIBLE !in can) return null
        val focal = focal(c) ?: 26.0
        val zoom = zoom(c)
        val afRegions = c.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0
        val aeRegions = c.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0
        return Cam(
            id = id,
            side = when (c.get(CameraCharacteristics.LENS_FACING)) {
                CameraMetadata.LENS_FACING_BACK -> Lenses.BACK
                CameraMetadata.LENS_FACING_FRONT -> Lenses.FRONT
                else -> Lenses.OUTSIDE
            },
            focal35 = focal,
            minZoom = zoom.first,
            maxZoom = zoom.second,
            parts = parts(c, can),
            flash = c.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true,
            // Light at a place is worth a tap too, when the lens itself stands still.
            focus = afRegions + aeRegions > 0,
            raw = CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_RAW in can,
        )
    }

    private fun parts(c: CameraCharacteristics, can: IntArray): List<Part> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return emptyList()
        if (CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA !in can) return emptyList()
        return c.physicalCameraIds.mapNotNull { id ->
            about(id)?.let(::focal)?.let { Part(id, it) }
        }
    }

    private fun zoom(c: CameraCharacteristics): Pair<Double, Double> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            c.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)?.let { return it.lower.toDouble() to it.upper.toDouble() }
        }
        return 1.0 to (c.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 1f).toDouble()
    }

    /** On 35 mm film, for the part of the sensor that makes the picture. */
    private fun focal(c: CameraCharacteristics): Double? {
        val focal = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.firstOrNull() ?: return null
        val size = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE) ?: return null
        val all = c.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
        val used = c.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
        val across = if (all == null || used == null || all.width <= 0) 1.0 else used.width().toDouble() / all.width
        val down = if (all == null || used == null || all.height <= 0) 1.0 else used.height().toDouble() / all.height
        return Lenses.focal35(focal.toDouble(), size.width * across, size.height * down).takeIf { it in 1.0..2000.0 }
    }

    /** How many pictures a second to ask for with a feed of [size]. */
    fun rate(id: String, size: Size): Pair<Int, Int>? {
        val c = about(id) ?: return null
        val ranges = c.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)?.map { it.lower to it.upper }
        val shortest = try {
            c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
                ?.getOutputMinFrameDuration(ImageFormat.YUV_420_888, size) ?: 0
        } catch (_: IllegalArgumentException) {
            0
        }
        val strong = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            Build.VERSION.MEDIA_PERFORMANCE_CLASS >= Build.VERSION_CODES.TIRAMISU
        return Sizes.rate(ranges ?: return null, strong && shortest in 1..17_000_000L)
    }

    /** What this phone can do, line by line, for the page of numbers. */
    fun facts(): List<String> {
        val out = mutableListOf("Android ${Build.VERSION.RELEASE} (${Build.VERSION.SDK_INT})")
        val lenses = lenses
        for (l in lenses.all) {
            out += "${l.cam.side} lens ${l.id}: factor ${l.factor}, ${l.focal35.toInt()} mm, camera ${l.cam.id} at zoom ${l.ratio}"
        }
        for (cam in lenses.all.map { it.cam }.distinct()) {
            val c = about(cam.id) ?: continue
            val level = when (c.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)) {
                CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY -> "legacy"
                CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_LIMITED -> "limited"
                CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_FULL -> "full"
                CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_3 -> "level 3"
                else -> "outside"
            }
            out += "camera ${cam.id}: $level, zoom ${cam.minZoom} to ${cam.maxZoom}, RAW ${cam.raw}, lenses ${cam.parts.map { it.id }}"
            val map = c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: continue
            for ((name, format) in listOf("YUV" to ImageFormat.YUV_420_888, "JPEG" to ImageFormat.JPEG, "RAW" to ImageFormat.RAW_SENSOR)) {
                val sizes = map.getOutputSizes(format)?.sortedByDescending { it.width.toLong() * it.height } ?: continue
                out += "  $name ${sizes.take(6).joinToString(" ") { "${it.width}x${it.height}" }}"
            }
            val ranges = c.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            out += "  speeds ${ranges?.joinToString(" ") { "${it.lower}-${it.upper}" }}"
        }
        return out
    }
}
