package io.github.qap1.yfcm_native

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.util.Log
import org.json.JSONObject
import java.nio.ByteBuffer
import kotlin.math.ceil

/** Makes encoders for Rust, which calls from threads of its own. */
internal class FilmMaker {
    fun start() {
        val kinds =
            listOf("avc" to MediaFormat.MIMETYPE_VIDEO_AVC, "hevc" to MediaFormat.MIMETYPE_VIDEO_HEVC)
                .filter { (_, mime) -> codec(MediaFormat.createVideoFormat(mime, 1280, 720)) != null }
                .joinToString(",") { it.first }
        NativeFilm.start(this, kinds)
    }

    /** Called by Rust. Null when this phone has no codec for it. */
    fun begin(film: Long, spec: String): FilmEncoder? =
        try {
            FilmEncoder(film, JSONObject(spec))
        } catch (e: Exception) {
            Log.w("yfcm", "no film: $e")
            null
        }

    companion object {
        /** The name of the codec that packs this format, or null. */
        fun codec(format: MediaFormat): String? = MediaCodecList(MediaCodecList.REGULAR_CODECS).findEncoderForFormat(format)
    }
}

/**
 * Packs the pictures and the sound of one film. Rust calls it from one thread, and what comes out goes back to Rust, which
 * writes the file.
 */
internal class FilmEncoder(private val film: Long, spec: JSONObject) {
    private val wide = spec.getInt("wide")
    private val high = spec.getInt("high")
    private val info = MediaCodec.BufferInfo()
    private val pictures: MediaCodec
    private val sound: MediaCodec?
    private var bytesEach = 2
    private var rate = 48_000
    private var heard = 0L
    private var over = false

    init {
        val mime = if (spec.getString("kind") == "avc") MediaFormat.MIMETYPE_VIDEO_AVC else MediaFormat.MIMETYPE_VIDEO_HEVC
        val fps = spec.getDouble("fps")
        val format = MediaFormat.createVideoFormat(mime, wide, high)
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
        format.setInteger(MediaFormat.KEY_BIT_RATE, (spec.getDouble("mbit") * 1_000_000).toInt())
        format.setInteger(MediaFormat.KEY_FRAME_RATE, ceil(fps).toInt().coerceAtLeast(1))
        // One picture a second stands alone, so a film can be cut there and gone through quickly.
        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        val name = FilmMaker.codec(format) ?: throw IllegalArgumentException("$wide by $high at $fps")
        // These help, and must not be a reason to say no.
        format.setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
        format.setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
        format.setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
        pictures = MediaCodec.createByCodecName(name)
        var ears: MediaCodec? = null
        try {
            pictures.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            pictures.start()
            if (!spec.isNull("sound")) {
                val s = spec.getJSONObject("sound")
                rate = s.getInt("rate")
                val channels = s.getInt("channels")
                bytesEach = channels * 2
                val f = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, channels)
                f.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                f.setInteger(MediaFormat.KEY_BIT_RATE, 96_000 * channels)
                ears = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
                ears.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                ears.start()
            }
        } catch (e: Exception) {
            pictures.release()
            ears?.release()
            throw e
        }
        sound = ears
    }

    /** The next picture. The buffers belong to Rust and are only there during the call. */
    fun frame(micros: Long, y: ByteBuffer, yLine: Int, c: ByteBuffer, cLine: Int): Boolean {
        val i = room(pictures) ?: return false
        // The image comes last, because it takes the place of the buffer.
        val size = pictures.getInputBuffer(i)?.capacity() ?: return false
        val to = pictures.getInputImage(i) ?: return false
        val (a, b, r) = to.planes
        val laid =
            NativeFilm.lay(wide, high, y, yLine, c, cLine, a.buffer, a.rowStride, b.buffer, r.buffer, b.rowStride, b.pixelStride)
        pictures.queueInputBuffer(i, 0, if (laid) size else 0, micros, 0)
        drain(pictures, false)
        return laid
    }

    /** The next sound, 16 bits, channels beside each other. */
    fun sound(data: ByteBuffer): Boolean {
        val codec = sound ?: return true
        while (data.hasRemaining()) {
            val i = room(codec) ?: return false
            val to = codec.getInputBuffer(i) ?: return false
            to.clear()
            val n = minOf(to.remaining(), data.remaining()) / bytesEach * bytesEach
            if (n == 0) return false
            val part = data.duplicate()
            part.limit(data.position() + n)
            to.put(part)
            data.position(data.position() + n)
            codec.queueInputBuffer(i, 0, n, heard * 1_000_000 / rate, 0)
            heard += n / bytesEach
            drain(codec, false)
        }
        return true
    }

    /** Waits for what the codecs still hold, and lets go of them. */
    fun end(): Boolean {
        if (over) return true
        over = true
        var good = true
        for (codec in listOfNotNull(pictures, sound)) {
            try {
                val i = room(codec)
                if (i == null) {
                    good = false
                } else {
                    codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    drain(codec, true)
                }
                codec.stop()
            } catch (e: IllegalStateException) {
                Log.w("yfcm", "a codec did not end well: $e")
                good = false
            }
            codec.release()
        }
        return good
    }

    /** A free place of a codec. It takes out what is ready while it waits, or both would wait for each other. */
    private fun room(codec: MediaCodec): Int? {
        repeat(300) {
            val i = codec.dequeueInputBuffer(10_000)
            if (i >= 0) return i
            drain(codec, false)
        }
        return null
    }

    private fun drain(codec: MediaCodec, toEnd: Boolean) {
        val ears = codec === sound
        var patience = 300
        while (patience > 0) {
            val i = codec.dequeueOutputBuffer(info, if (toEnd) 10_000 else 0)
            if (i == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!toEnd) return
                patience--
            } else if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                setup(codec.outputFormat, ears)
            } else if (i >= 0) {
                val said = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                val data = codec.getOutputBuffer(i)
                // How it packs was in its format already.
                if (data != null && !said && info.size > 0) {
                    val alone = if (info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0) 1 else 0
                    NativeFilm.packed(film, ears, data, info.offset, info.size, info.presentationTimeUs, alone)
                }
                codec.releaseOutputBuffer(i, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
            }
        }
    }

    private fun setup(format: MediaFormat, ears: Boolean) {
        val parts = listOf("csd-0", "csd-1").mapNotNull { format.getByteBuffer(it) }
        // Their memory is not always direct, so they are copied into some that is.
        val all = ByteBuffer.allocateDirect(parts.sumOf { it.remaining() })
        parts.forEach { all.put(it.duplicate()) }
        NativeFilm.packed(film, ears, all, 0, all.position(), 0, 2)
    }
}
