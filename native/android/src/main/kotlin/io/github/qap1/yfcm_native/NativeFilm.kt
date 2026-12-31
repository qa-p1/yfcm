package io.github.qap1.yfcm_native

import java.nio.ByteBuffer

/** The calls into Rust about films (`rust/bridge/src/film/droid.rs`). Names and types change on both sides together. */
internal object NativeFilm {
    init {
        System.loadLibrary("rust_lib_yfcm")
    }

    /** Says who makes encoders, and what they can pack: "avc,hevc". */
    @JvmStatic
    external fun start(maker: FilmMaker, kinds: String)

    /** A packed piece in a direct buffer. `flags`: 1 it stands alone, 2 it says how the codec packs. */
    @JvmStatic
    external fun packed(film: Long, sound: Boolean, data: ByteBuffer, from: Int, size: Int, micros: Long, flags: Int)

    /** Lays a picture (NV12) into the memory of a codec. False when it does not fit. All buffers are direct. */
    @JvmStatic
    external fun lay(
        wide: Int,
        high: Int,
        y: ByteBuffer,
        yLine: Int,
        c: ByteBuffer,
        cLine: Int,
        toY: ByteBuffer,
        toYLine: Int,
        toBlue: ByteBuffer,
        toRed: ByteBuffer,
        toCLine: Int,
        toCStep: Int,
    ): Boolean
}
