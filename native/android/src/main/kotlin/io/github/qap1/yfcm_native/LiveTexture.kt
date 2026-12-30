package io.github.qap1.yfcm_native

import android.os.Handler
import android.os.Looper
import androidx.camera.core.ImageProxy
import io.flutter.view.TextureRegistry
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The live picture as Flutter sees it. The engine draws into a surface of Flutter, nothing goes through Dart.
 *
 * [paint] is the one thread that draws. Everything else here runs on the main thread, as Flutter wants it.
 */
internal class LiveTexture(val live: Int, registry: TextureRegistry, private val paint: Executor) :
    TextureRegistry.SurfaceProducer.Callback {
    private val main = Handler(Looper.getMainLooper())
    private val producer = registry.createSurfaceProducer()
    private val asked = AtomicBoolean(false)
    private val gate = Any()

    /** Goes up with each new surface, so that a late step for an old one does nothing. */
    @Volatile private var turn = 0
    @Volatile private var has = 0L
    @Volatile private var away = false
    @Volatile private var ended = false
    private var lost = 0

    val id: Long get() = producer.id()

    init {
        producer.setCallback(this)
        fit()
    }

    /** Takes a surface of the size that the engine wants to draw in. */
    private fun fit() {
        asked.set(false)
        val want = Native.size(live)
        if (ended || away || want == 0L || want == has) return
        val wide = (want shr 32).toInt()
        val high = (want and 0xFFFFFFFFL).toInt()
        producer.setSize(wide, high)
        val surface = producer.surface
        val mine = ++turn
        paint.execute {
            synchronized(gate) {
                if (mine == turn && surface.isValid && Native.attach(live, surface, wide, high) > 0) has = want
            }
        }
    }

    private fun letGo() {
        synchronized(gate) {
            turn++
            // Waits for a frame that is being drawn, because Flutter takes the surface away after this.
            Native.attach(live, null, 0, 0)
            has = 0
        }
    }

    override fun onSurfaceAvailable() {
        away = false
        has = 0
        fit()
    }

    override fun onSurfaceCleanup() {
        away = true
        letGo()
    }

    fun end() {
        ended = true
        letGo()
        producer.release()
    }

    /** Draws a frame of the camera, on the thread of [paint]. False when nothing can be drawn any more. */
    fun draw(image: ImageProxy): Boolean {
        val want = Native.size(live)
        if (ended || away || want == 0L) return true
        if (want != has) {
            // The size has changed. The next frame finds a surface that fits.
            if (asked.compareAndSet(false, true)) main.post(::fit)
            return true
        }
        val (y, blue, red) = image.planes
        val mixed = Mixed.of(image.dataSpace)
        val drawn = Native.feed(
            live, image.width, image.height, y.buffer, y.rowStride, blue.buffer, red.buffer, blue.rowStride,
            blue.pixelStride, mixed.matrix, mixed.full,
        )
        lost = if (drawn < 0) lost + 1 else 0
        // After a while without a picture another surface is tried once in a while.
        if (lost > 0 && lost % 30 == 0) has = 0
        return lost < 120
    }
}
