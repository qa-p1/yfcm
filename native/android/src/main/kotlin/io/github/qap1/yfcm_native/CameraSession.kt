package io.github.qap1.yfcm_native

import android.app.admin.DevicePolicyManager
import android.content.Context
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.util.Range
import android.util.Size
import android.view.Display
import androidx.annotation.OptIn
import androidx.annotation.RequiresApi
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.core.Camera
import androidx.camera.core.CameraState
import androidx.camera.core.ExperimentalZeroShutterLag
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageProxy
import androidx.camera.core.SessionConfig
import androidx.camera.core.SurfaceOrientedMeteringPointFactory
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * The camera of an Android phone: lenses, feed, photo. Everything runs on the main thread, as CameraX wants it, except the
 * drawing of frames and the writing of files.
 *
 * [say] tells Dart what happens, [screen] finds the live picture of a number, [allowed] asks for the camera at the first
 * real use and answers whether it may be used.
 */
internal class CameraSession(
    private val context: Context,
    private val cameras: Cameras,
    private val say: (Map<String, Any>) -> Unit,
    private val screen: (Int) -> LiveTexture?,
    private val allowed: ((Boolean) -> Unit) -> Unit,
) {
    /** The one thread that draws. While it is busy the camera keeps only the newest frame for it, never a queue. */
    val paint: ExecutorService = Executors.newSingleThreadExecutor { Thread(it, "yfcm.paint").apply { priority = 8 } }
    private val disk = Executors.newSingleThreadExecutor { Thread(it, "yfcm.disk") }
    private val main = Handler(Looper.getMainLooper())
    private val onMain = ContextCompat.getMainExecutor(context)
    private val display = (context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager)
    private val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
    private val motion = Motion(context, ::turned, ::wandered)
    private val long = LongHold(context)
    private var seen: Lit? = null

    /** CameraX works while this is on. Its own, so that only Dart decides when the camera runs. */
    private class Life : LifecycleOwner {
        private val registry = LifecycleRegistry(this)
        override val lifecycle: Lifecycle get() = registry
        fun turn(on: Boolean) {
            registry.currentState = if (on) Lifecycle.State.RESUMED else Lifecycle.State.CREATED
        }
    }

    private val life = Life()
    private var provider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var analysis: ImageAnalysis? = null
    private var photos: ImageCapture? = null

    /** What the camera in use was opened for. */
    private var bound: Need? = null

    /** RAW beside the photo, the size in megapixels, and whether the last pictures may be kept for a press. */
    private data class Need(val id: String, val raw: Boolean, val size: Int, val quick: Boolean, val best: Boolean)

    /** Light, focus and white by hand. */
    private val hand = ProControls()
    private var row: PhotoRow? = null

    /** The lens for close things, and since when it seems to be needed or not needed any more. */
    private val close: Seen? by lazy { cameras.near() }
    private var closeNow = false
    private var closeSince = 0L
    private var wanted = false
    private var status = "closed"

    // What Dart asked for.
    private var side = "back"
    private var fixed = false
    private var zoom = 1.0
    private var flash = "off"
    private var ev = 0.0
    private var focusAt: Pair<Double, Double>? = null
    @Volatile private var lightAt: Pair<Double, Double>? = null
    private var locked = false

    private var live = 0
    @Volatile private var texture: LiveTexture? = null

    /** Quarters that bring the feed upright, and its size, as told last. */
    private var shape = Triple(0, 0, -1)
    private var cut = 1.0
    private var lastZoom = -1.0
    private var lit = false
    private var lastTurned = -1
    private var heat: PowerManager.OnThermalStatusChangedListener? = null

    /** Photos that are on their way, and what waits until they are there. */
    private var flying = 0
    private val later = ArrayDeque<() -> Unit>()

    /** Makes CameraX ready, which takes a moment the first time and needs no permission. */
    fun warmUp() = provide {}

    private fun provide(then: (ProcessCameraProvider?) -> Unit) {
        provider?.let { return then(it) }
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            provider = try {
                future.get()
            } catch (e: Exception) {
                Log.w(TAG, "no camera library", e)
                null
            }
            then(provider)
        }, onMain)
    }

    // ---- opening

    fun open(args: Map<String, Any?>, done: (String?) -> Unit) {
        live = (args["live"] as? Number)?.toInt() ?: 0
        texture = screen(live)
        take(args)
        wanted = true
        tell("opening")
        val policy = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
        if (policy?.getCameraDisabled(null) == true) {
            tell("limited")
            return done(null)
        }
        allowed { ok ->
            if (!wanted) return@allowed done(null)
            if (!ok) {
                tell("refused")
                return@allowed done(null)
            }
            provide { p ->
                if (p == null) {
                    tell("failed")
                    done("library")
                } else {
                    calm { start(done) }
                }
            }
        }
    }

    private fun take(args: Map<String, Any?>) {
        fun place(key: String): Pair<Double, Double>? {
            val p = args[key] as? List<*> ?: return null
            val x = (p.getOrNull(0) as? Number)?.toDouble() ?: return null
            val y = (p.getOrNull(1) as? Number)?.toDouble() ?: return null
            return x to y
        }
        side = args["side"] as? String ?: side
        fixed = args["fixed"] as? Boolean ?: fixed
        zoom = (args["zoom"] as? Number)?.toDouble() ?: zoom
        flash = args["flash"] as? String ?: flash
        ev = (args["ev"] as? Number)?.toDouble() ?: ev
        locked = args["locked"] as? Boolean ?: locked
        hand.take(args)
        if (hand.ask.closeUp != "auto") closeNow = hand.ask.closeUp == "on"
        if (args.containsKey("focusAt")) focusAt = place("focusAt")
        if (args.containsKey("lightAt")) lightAt = place("lightAt")
    }

    private fun choice(): Choice? {
        val near = close
        if (closeNow && near != null && side == Lenses.BACK && !fixed && zoom in 0.95..3.0) {
            return Choice(near.cam, near.ratio, zoom / near.factor)
        }
        return cameras.lenses.pick(side, zoom, fixed)
    }

    private fun need(choice: Choice): Need {
        val sizes = cameras.hands(choice.cam.id)?.sizes ?: emptyList()
        val size = if (hand.ask.kind == "max") sizes.lastOrNull() ?: 0 else hand.ask.size.takeIf { it in sizes } ?: 0
        // A photo that was kept before the press has another light than the one that is asked for.
        return Need(choice.cam.id, (fixed || hand.ask.raw) && choice.raw, size, !hand.ask.light, hand.ask.kind == "max")
    }

    private fun start(done: (String?) -> Unit) {
        if (!wanted) return done(null)
        val choice = choice()
        if (choice == null) {
            cameras.forget()
            tell("missing")
            return done(null)
        }
        val need = need(choice)
        if (bound != need) {
            if (!bind(choice, need)) {
                tell("failed")
                return done("input")
            }
            // Another lens or RAW: the camera runs on, only what it can do has changed.
            if (status == "running") tell("running")
        }
        texture?.let { t -> analysis?.setAnalyzer(paint) { frame(it, t) } }
        life.turn(true)
        motion.start()
        watchHeat(true)
        lastTurned = -1
        shape = Triple(0, 0, -1)
        turned()
        anew(choice)
        camera?.cameraInfo?.cameraState?.value?.let(::state)
        done(null)
    }

    /** Asks again for all that is wanted. A camera forgets its zoom, its lamp and its places when it closes. */
    private fun anew(choice: Choice) {
        lastZoom = -1.0
        lit = false
        seen = null
        apply(choice)
        hand.apply()
        metering = hand.ask.meter
        light(true)
        point(focusAt != null || lightAt != null)
    }

    /** Joins a camera with the feed and the photos. When the phone cannot do all that is wanted, less is tried. */
    private fun bind(choice: Choice, need: Need): Boolean {
        val provider = provider ?: return false
        camera?.cameraInfo?.cameraState?.removeObservers(life)
        provider.unbindAll()
        bound = null
        camera = null
        val selector = Camera2Interop.getCameraSelectorFromCameraId(choice.cam.id)
        val tries = if (need.raw) listOf(ImageCapture.OUTPUT_FORMAT_RAW_JPEG, ImageCapture.OUTPUT_FORMAT_JPEG) else
            listOf(ImageCapture.OUTPUT_FORMAT_JPEG)
        for (format in tries) {
            for (quick in listOf(true, false)) {
                try {
                    val info = provider.getCameraInfo(selector)
                    if (format !in ImageCapture.getImageCaptureCapabilities(info).supportedOutputFormats) break
                    val feed = feed()
                    val photos = photos(format, need, quick && need.quick && format == ImageCapture.OUTPUT_FORMAT_JPEG && instant(info))
                    val session = SessionConfig.Builder(feed, photos)
                        .setAutoRotationEnabled(false)
                        .setInterop(Camera2Interop.forSessionConfig { s ->
                            cameras.rate(choice.cam.id, FEED)?.let {
                                s.setCaptureRequestOption(
                                    CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE,
                                    Range(it.first, it.second),
                                )
                            }
                            s.setRepeatingCaptureCallback(onMain, results)
                        })
                        .build()
                    camera = provider.bindToLifecycle(life, selector, session)
                    analysis = feed
                    this.photos = photos
                    bound = need
                    hand.use(camera, cameras.hands(choice.cam.id))
                    camera?.cameraInfo?.cameraState?.observe(life, ::state)
                    return true
                } catch (e: IllegalArgumentException) {
                    // This phone cannot have these together, or the camera is gone.
                    Log.w(TAG, "camera ${choice.cam.id} not with format $format", e)
                } catch (e: IllegalStateException) {
                    Log.w(TAG, "camera ${choice.cam.id} not now", e)
                } catch (e: UnsupportedOperationException) {
                    Log.w(TAG, "camera ${choice.cam.id} cannot", e)
                }
                provider.unbindAll()
            }
        }
        analysis = null
        photos = null
        hand.use(null, null)
        return false
    }

    private fun feed(): ImageAnalysis = ImageAnalysis.Builder()
        .setResolutionSelector(
            ResolutionSelector.Builder()
                .setAspectRatioStrategy(AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY)
                .setResolutionStrategy(ResolutionStrategy(FEED, ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER))
                .build(),
        )
        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
        .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)
        .setTargetRotation(screenTurn())
        .build()

    /** True when the phone keeps the last pictures, so that a photo shows the moment of the press and not a later one. */
    @OptIn(ExperimentalZeroShutterLag::class)
    private fun instant(info: androidx.camera.core.CameraInfo): Boolean = info.isZslSupported && Build.DEVICE !in WRONG_COLOURS

    @OptIn(ExperimentalZeroShutterLag::class)
    private fun photos(format: Int, need: Need, instant: Boolean): ImageCapture = ImageCapture.Builder()
        .setCaptureMode(
            when {
                need.best -> ImageCapture.CAPTURE_MODE_MAXIMIZE_QUALITY
                instant -> ImageCapture.CAPTURE_MODE_ZERO_SHUTTER_LAG
                else -> ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY
            },
        )
        .setOutputFormat(format)
        .setJpegQuality(97)
        .setResolutionSelector(
            ResolutionSelector.Builder()
                .setAspectRatioStrategy(AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY)
                .setResolutionStrategy(ResolutionStrategy.HIGHEST_AVAILABLE_STRATEGY)
                .setAllowedResolutionMode(
                    if (need.size > 0) {
                        ResolutionSelector.PREFER_HIGHER_RESOLUTION_OVER_CAPTURE_RATE
                    } else {
                        ResolutionSelector.PREFER_CAPTURE_RATE_OVER_HIGHER_RESOLUTION
                    },
                )
                .setResolutionFilter { sizes, _ ->
                    val best = Sizes.photo(sizes.map { it.width to it.height }, need.size)
                    sizes.sortedBy { best.indexOf(it.width to it.height) }
                }
                .build(),
        )
        .setTargetRotation(Turns.target(motion.held))
        .build()

    // ---- setting

    fun set(args: Map<String, Any?>) {
        take(args)
        if (!wanted || camera == null) return
        val choice = choice() ?: return
        if (bound != need(choice)) return calm { start {} }
        apply(choice)
        val hold = (args["hold"] as? Number)?.toDouble()
        val control = camera?.cameraControl
        if (hold != null && control != null) {
            return long.start(control, cameras.about(choice.cam.id), seen, hold, (args["live"] as? Number)?.toInt() ?: live)
        }
        long.stop(control)
        hand.apply()
        val measures = metering
        metering = hand.ask.meter
        val placed = args.containsKey("focusAt") || args.containsKey("lightAt") || measures != metering
        if (placed || args.containsKey("ev")) light(placed)
        if (placed) point(focusAt != null || lightAt != null)
    }

    private fun apply(choice: Choice) {
        val camera = camera ?: return
        if (abs(lastZoom - choice.ratio) > 0.0005) {
            lastZoom = choice.ratio
            camera.cameraControl.setZoomRatio(choice.ratio.toFloat())
        }
        val lamp = flash == "always" && camera.cameraInfo.hasFlashUnit()
        if (lamp != lit) {
            lit = lamp
            camera.cameraControl.enableTorch(lamp)
        }
        photos?.flashMode = when (flash) {
            "on" -> ImageCapture.FLASH_MODE_ON
            "auto" -> ImageCapture.FLASH_MODE_AUTO
            else -> ImageCapture.FLASH_MODE_OFF
        }
        if (abs(cut - choice.cut) > 0.0005) {
            cut = choice.cut
            say(mapOf("cut" to cut))
        }
    }

    /** Which part of the picture says how light it becomes, as it was asked for last. */
    @Volatile private var metering = "whole"

    /** Light and focus as they are wanted. [again] looks for them anew, at the places or by itself. */
    private fun light(again: Boolean) {
        val camera = camera ?: return
        val control = camera.cameraControl
        val can = camera.cameraInfo.exposureState
        if (can.isExposureCompensationSupported) {
            val step = can.exposureCompensationStep.toDouble()
            val index = if (step > 0) (ev / step).roundToInt() else 0
            control.setExposureCompensationIndex(index.coerceIn(can.exposureCompensationRange.lower, can.exposureCompensationRange.upper))
        }
        if (!again) return
        hold(false)
        // With a wheel for the focus a tap changes only the light.
        val focus = focusAt.takeIf { hand.ask.focus == null }
        val area = metering == "spot" || metering == "centre"
        val light = lightAt ?: if (area) 0.5 to 0.5 else null
        if (focus == null && light == null) {
            control.cancelFocusAndMetering()
            if (locked) hold(true)
            return
        }
        val spots = SurfaceOrientedMeteringPointFactory(1f, 1f)
        fun spot(p: Pair<Double, Double>, size: Float = 0.15f) = Turns.onSensor(
            p.first.coerceIn(0.0, 1.0), p.second.coerceIn(0.0, 1.0), quarters(), side == Lenses.FRONT,
        ).let { spots.createPoint(it.first.toFloat(), it.second.toFloat(), size) }
        // The part of the picture that is measured.
        val part = if (metering == "spot") 0.06f else if (metering == "centre" && lightAt == null) 0.5f else 0.15f
        fun lit(p: Pair<Double, Double>) = spot(p, part)
        val action = when {
            focus == null -> FocusMeteringAction.Builder(lit(light!!), FocusMeteringAction.FLAG_AE)
            light == null -> FocusMeteringAction.Builder(spot(focus), FocusMeteringAction.FLAG_AF)
            else -> FocusMeteringAction.Builder(spot(focus), FocusMeteringAction.FLAG_AF)
                .addPoint(lit(light), FocusMeteringAction.FLAG_AE)
        }.disableAutoCancel().build()
        val asked = SystemClock.elapsedRealtime()
        lastAsked = asked
        control.startFocusAndMetering(action).addListener({
            // Locked only once the light at the place was found, which takes a few frames more than the focus, and only when
            // nothing else was asked for meanwhile.
            main.postDelayed({ if (locked && lastAsked == asked) hold(true) }, 350)
        }, onMain)
    }

    private var lastAsked = 0L

    /** Holds the light as it is. */
    private fun hold(on: Boolean) {
        camera?.cameraControl?.applyInteropAsync(Camera2Interop.forCameraControl { c ->
            if (on) {
                c.setCaptureRequestOption(CaptureRequest.CONTROL_AE_LOCK, true)
            } else {
                c.clearCaptureRequestOption(CaptureRequest.CONTROL_AE_LOCK)
            }
        })
    }

    /** A place counts until something else is in front of the camera. */
    private fun point(on: Boolean) {
        pointed = on
        pointedAt = SystemClock.elapsedRealtime()
        motion.watch(on && !locked)
    }

    private var pointed = false
    private var pointedAt = 0L

    private fun wandered() {
        if (!pointed || locked) return
        point(false)
        say(mapOf("moved" to true))
    }

    // ---- states

    private fun tell(now: String) {
        if (status == now && now != "running") return
        status = now
        val more = hashMapOf<String, Any>("status" to now)
        if (now == "running") {
            val size = analysis?.resolutionInfo?.resolution ?: FEED
            more["wide"] = size.width
            more["high"] = size.height
            more["quarters"] = quarters()
            more["cut"] = cut
            more["lens"] = bound?.id ?: ""
            more["raw"] = photos?.outputFormat == ImageCapture.OUTPUT_FORMAT_RAW_JPEG
            shape = Triple(size.width, size.height, quarters())
        }
        say(more)
    }

    private fun state(now: CameraState) {
        if (!wanted) return
        val error = now.error?.code
        when {
            error == CameraState.ERROR_CAMERA_IN_USE || error == CameraState.ERROR_MAX_CAMERAS_IN_USE -> tell("taken")
            error == CameraState.ERROR_CAMERA_DISABLED -> tell("limited")
            error == CameraState.ERROR_CAMERA_REMOVED -> {
                cameras.forget()
                tell("missing")
            }
            error == CameraState.ERROR_STREAM_CONFIG ||
                error == CameraState.ERROR_CAMERA_FATAL_ERROR ||
                error == CameraState.ERROR_DO_NOT_DISTURB_MODE_ENABLED -> tell("failed")
            now.type == CameraState.Type.OPEN -> if (status != "running") {
                tell("running")
                choice()?.let(::anew)
            }
            // Often it waits only for our own last camera to close. When that takes long, another app has it, and it opens
            // by itself as soon as that one lets go.
            now.type == CameraState.Type.PENDING_OPEN -> main.postDelayed({
                val still = camera?.cameraInfo?.cameraState?.value?.type == CameraState.Type.PENDING_OPEN
                if (wanted && still) tell("taken")
            }, 1500)
            now.type == CameraState.Type.OPENING -> if (status != "taken") tell("opening")
            else -> Unit
        }
    }

    /** What the camera did with the newest frame, on the main thread. */
    private val results = object : CameraCaptureSession.CaptureCallback() {
        private var last = 0L
        private var focusing = false

        override fun onCaptureCompleted(session: CameraCaptureSession, request: CaptureRequest, result: TotalCaptureResult) {
            if (!wanted) return
            val af = result.get(CaptureResult.CONTROL_AF_STATE)
            val searching = af == CameraMetadata.CONTROL_AF_STATE_ACTIVE_SCAN || af == CameraMetadata.CONTROL_AF_STATE_PASSIVE_SCAN
            if (searching != focusing) {
                focusing = searching
                say(mapOf("focusing" to searching))
            }
            val now = SystemClock.elapsedRealtime()
            hand.result(result)
            nearby(now, af)
            row?.look()
            if (pointed && !locked && now - pointedAt > 1500 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                result.get(CaptureResult.CONTROL_AF_SCENE_CHANGE) == CameraMetadata.CONTROL_AF_SCENE_CHANGE_DETECTED
            ) {
                wandered()
            }
            // Four times a second is enough for the eye.
            if (now - last < 250) return
            last = now
            if (!long.on) seen = Lit(result)
            val boost = (result.get(CaptureResult.CONTROL_POST_RAW_SENSITIVITY_BOOST) ?: 100) / 100.0
            say(mapOf("pro" to hand.words(lens(result)) + ("closeUp" to closeNow)))
            val shown = hand.said
            val iso = shown?.second ?: ((result.get(CaptureResult.SENSOR_SENSITIVITY) ?: return) * boost)
            val shutter = shown?.first ?: ((result.get(CaptureResult.SENSOR_EXPOSURE_TIME) ?: return) / 1e9)
            val more = hashMapOf<String, Any>("iso" to iso, "shutter" to shutter, "dark" to (iso > 1000 && shutter > 1 / 60.0))
            result.get(CaptureResult.LENS_APERTURE)?.let { more["aperture"] = it.toDouble() }
            say(more)
        }
    }

    /** The factor of the lens that made this frame. */
    private fun lens(result: TotalCaptureResult): Double? {
        val id = bound?.id ?: return null
        val part = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            result.get(CaptureResult.LOGICAL_MULTI_CAMERA_ACTIVE_PHYSICAL_ID)
        } else {
            null
        }
        val all = cameras.lenses.all
        return (all.firstOrNull { it.id == part } ?: all.firstOrNull { it.cam.id == id })?.factor
    }

    /**
     * Changes to the lens for close things when the usual one stands as near as it can and still finds nothing sharp, and
     * back when that lens looks at something farther away. It must seem so for a moment, or the picture would jump.
     */
    private fun nearby(now: Long, af: Int?) {
        if (hand.ask.closeUp != "auto" || close == null || side != Lenses.BACK || fixed || hand.ask.focus != null) {
            closeSince = 0
            return
        }
        val lost = af == CameraMetadata.CONTROL_AF_STATE_PASSIVE_UNFOCUSED || af == CameraMetadata.CONTROL_AF_STATE_NOT_FOCUSED_LOCKED
        val change = if (closeNow) hand.nearness < 0.35 else hand.nearness > 0.92 && lost && zoom in 0.95..3.0
        if (!change) {
            closeSince = 0
            return
        }
        if (closeSince == 0L) closeSince = now
        if (now - closeSince < (if (closeNow) 1200 else 700) || flying > 0) return
        closeSince = 0
        closeNow = !closeNow
        val choice = choice() ?: return
        if (bound != need(choice)) return calm { start {} }
        apply(choice)
    }

    private fun screenTurn(): Int = display.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: 0

    private fun quarters(): Int = (camera?.cameraInfo?.getSensorRotationDegrees(screenTurn()) ?: 90) / 90 % 4

    /** The phone is held another way, or its screen has turned. */
    private fun turned() {
        val display = screenTurn()
        photos?.targetRotation = Turns.target(motion.held)
        analysis?.let { if (it.targetRotation != display) it.targetRotation = display }
        val things = Turns.things(Turns.picture(motion.held, display))
        if (things == lastTurned) return
        lastTurned = things
        say(mapOf("turned" to things))
    }

    private fun watchHeat(on: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        heat?.let { power.removeThermalStatusListener(it) }
        heat = if (on) feel() else null
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun feel(): PowerManager.OnThermalStatusChangedListener {
        val l = PowerManager.OnThermalStatusChangedListener { say(mapOf("hot" to (it >= PowerManager.THERMAL_STATUS_SEVERE))) }
        power.addThermalStatusListener(onMain, l)
        return l
    }

    // ---- the feed

    /** Runs on [paint]. While it draws, the camera goes on and keeps only the newest frame. */
    private fun frame(image: ImageProxy, on: LiveTexture) {
        image.use {
            val quarters = it.imageInfo.rotationDegrees / 90
            val now = SystemClock.elapsedRealtime()
            if (now - measured > 80) {
                measured = now
                val y = it.planes[0]
                val light = Bright.of(y.buffer, y.rowStride, it.width, it.height, measures(quarters))
                main.post { if (row == null && wanted) hand.bright(light) }
            }
            val good = on.draw(it)
            val size = Triple(it.width, it.height, quarters)
            main.post { seen(size, good) }
        }
    }

    /** Only [paint] uses it. */
    private var measured = 0L

    /** The part of the frame that says how light it becomes: left, top, right, bottom. */
    private fun measures(quarters: Int): DoubleArray {
        val at = lightAt
        val far = when {
            metering == "spot" -> 0.04
            at != null -> 0.08
            metering == "centre" -> 0.25
            else -> 0.5
        }
        val (x, y) = at?.let { Turns.onSensor(it.first, it.second, quarters, side == Lenses.FRONT) } ?: (0.5 to 0.5)
        return doubleArrayOf(max(0.0, x - far), max(0.0, y - far), min(1.0, x + far), min(1.0, y + far))
    }

    private fun seen(size: Triple<Int, Int, Int>, good: Boolean) {
        if (!wanted || status != "running") return
        if (!good) return tell("failed")
        if (size == shape) return
        shape = size
        say(mapOf("wide" to size.first, "high" to size.second, "quarters" to size.third))
    }

    // ---- photo

    /** Takes a photo into a folder. [done] gets the names of the files, or an error. */
    fun photo(folder: String, raw: Boolean, done: (Map<String, Any>?, String?) -> Unit) {
        val photos = photos
        if (!wanted || photos == null || camera == null) return done(null, "closed")
        val into = File(folder)
        into.mkdirs()
        val held = motion.held
        photos.targetRotation = Turns.target(held)
        flying++
        val both = photos.outputFormat == ImageCapture.OUTPUT_FORMAT_RAW_JPEG
        // A long exposure is only for the photo. The live picture goes on in between.
        val long = row == null && hand.long
        if (long) hand.photo(true)
        val shot = Shot(into, Turns.picture(held, screenTurn()), both, raw) { files, why ->
            flying--
            if (long && flying == 0) hand.photo(false)
            done(files, why)
            settle()
        }
        shot.take(photos, disk)
    }

    /** Several photos with one press, each with its own light or distance. "cannot" when this camera has no numbers for it. */
    fun row(folder: String, steps: List<Map<String, Any?>>, done: (List<Map<String, Any>>?, String?) -> Unit) {
        if (!wanted || photos == null || camera == null) return done(null, "closed")
        val focus = steps.any { it["focus"] != null }
        val can = hand.hands ?: return done(null, "cannot")
        if (row != null || steps.isEmpty() || (if (focus) !can.focus else can.isos == null)) return done(null, "cannot")
        if (bound?.quick == true) {
            // Photos from before the press would have the light of the step before.
            val need = bound!!.copy(quick = false)
            val choice = choice() ?: return done(null, "closed")
            if (!bind(choice, need)) return done(null, "cannot")
            lastZoom = -1.0
            lit = false
            apply(choice)
            texture?.let { t -> analysis?.setAnalyzer(paint) { frame(it, t) } }
        }
        val base = hand.base()
        flying++
        row = PhotoRow(File(folder), steps, step = { ev, at -> hand.step(base, ev, at) }, take = { into, then ->
            photo(into.path, false, then)
        }) { all, why ->
            row = null
            flying--
            hand.again()
            done(all, why)
            settle()
            if (wanted) choice()?.let { if (bound != need(it)) calm { start {} } }
        }.also { it.start() }
    }

    /** Measures white on what is in the middle of the picture. */
    fun grey(middle: List<*>): List<Double>? = if (wanted) hand.grey(middle) else null

    /** Does something that stops the camera, but only when no photo is on its way. */
    private fun calm(what: () -> Unit) {
        if (flying == 0 && later.isEmpty()) return what()
        later += what
        // A camera that never answers must not hold everything for ever.
        main.postDelayed({ if (later.remove(what)) what() }, 10_000)
    }

    private fun settle() {
        while (flying == 0) (later.removeFirstOrNull() ?: return)()
    }

    fun close(done: () -> Unit) {
        wanted = false
        long.stop(camera?.cameraControl)
        motion.stop()
        watchHeat(false)
        pointed = false
        calm {
            if (!wanted) {
                life.turn(false)
                texture = null
                tell("closed")
            }
            done()
        }
    }

    /** What is in use now, for the page of numbers. */
    fun facts(): List<String> {
        val photos = photos ?: return listOf("The camera is closed.")
        val how = when (photos.captureMode) {
            ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY -> "quick"
            ImageCapture.CAPTURE_MODE_MAXIMIZE_QUALITY -> "best"
            else -> "from the moment of the press"
        }
        val raw = photos.outputFormat == ImageCapture.OUTPUT_FORMAT_RAW_JPEG
        return listOf(
            "In use: camera ${bound?.id}, zoom ${camera?.cameraInfo?.zoomState?.value?.zoomRatio}, cut $cut",
            "  feed ${analysis?.resolutionInfo?.resolution}, photo ${photos.resolutionInfo?.resolution}, $how, RAW $raw",
        )
    }

    /** The app goes. */
    fun end() {
        wanted = false
        long.stop(camera?.cameraControl)
        motion.stop()
        watchHeat(false)
        camera?.cameraInfo?.cameraState?.removeObservers(life)
        life.turn(false)
        provider?.unbindAll()
        camera = null
        bound = null
    }

    private companion object {
        const val TAG = "yfcm"

        /** Enough for the screen, and guaranteed together with the largest photo. Larger ones only make the phone warm. */
        val FEED = Size(1440, 1080)

        /** Phones that mix up blue and red in the feed when they keep the last pictures. CameraX 1.8 knows them itself. */
        val WRONG_COLOURS = setOf("tapas", "topaz")
    }
}
