package io.github.qap1.yfcm_native

import android.graphics.Bitmap
import android.view.Surface
import java.nio.ByteBuffer

/** The calls into Rust (`rust/bridge/src/native.rs`, part `android`). Names and types change on both sides together. */
internal object Native {
    init {
        System.loadLibrary("rust_lib_yfcm")
    }

    /** Says who opens the files that Rust does not know. */
    @JvmStatic
    external fun start(opener: Opener)

    /** The size that a live picture wants: width in the upper half, height in the lower. 0 when it is closed. */
    @JvmStatic
    external fun size(live: Int): Long

    /**
     * Gives a live picture a surface, or takes it away with null. When it returns, the old one is not touched any more.
     * Says 0 without a surface, 1 when the graphics card draws into it, 2 when pixels are copied.
     */
    @JvmStatic
    external fun attach(live: Int, surface: Surface?, wide: Int, high: Int): Int

    /**
     * Draws a frame of the camera. The buffers are direct and stay as they are until this returns.
     * Says 1 when it was drawn, 0 when it was left out, -1 when it failed.
     */
    @JvmStatic
    external fun feed(
        live: Int,
        wide: Int,
        high: Int,
        y: ByteBuffer,
        yLine: Int,
        blue: ByteBuffer,
        red: ByteBuffer,
        cLine: Int,
        cStep: Int,
        matrix: Int,
        full: Boolean,
    ): Int

    /** How the phone stands: a quaternion that brings its own axes (right, up, out of the screen) to those of the world. */
    @JvmStatic
    external fun motion(live: Int, x: Float, y: Float, z: Float, w: Float)
}

/** A photo that the system opened, for Rust, which reads both fields and recycles the bitmap. */
internal class Opened(@JvmField val bitmap: Bitmap, @JvmField val exif: String?)
