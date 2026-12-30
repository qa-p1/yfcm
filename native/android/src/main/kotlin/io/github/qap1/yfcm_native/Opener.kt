package io.github.qap1.yfcm_native

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.os.Build
import androidx.exifinterface.media.ExifInterface
import java.io.File
import java.io.IOException
import kotlin.math.max
import org.json.JSONObject

/** Opens the photos that Rust does not know: HEIF, and DNG and other RAW files as far as the system knows them. */
internal class Opener {
    /**
     * Called by Rust from its own threads. [longest] is the longest side that is needed, 0 is all. Null when the system
     * does not know the file either.
     */
    fun open(path: String, longest: Int): Opened? {
        val file = File(path)
        return try {
            val exif = try {
                ExifInterface(file)
            } catch (_: IOException) {
                null
            }
            val (bitmap, upright) = decode(file, longest) ?: return null
            Opened(bitmap, json(exif, turn(exif, bitmap, upright)))
        } catch (_: IOException) {
            null
        } catch (_: RuntimeException) {
            null
        } catch (_: OutOfMemoryError) {
            null
        }
    }

    /** The picture, and whether the system has turned it upright. */
    private fun decode(file: File, longest: Int): Pair<Bitmap, Boolean>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return old(file, longest)?.let { it to false }
        val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { d, info, _ ->
            // Pixels in memory, because the graphics card of the engine is not the one of the system.
            d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            d.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
            val (w, h) = info.size.width to info.size.height
            val side = max(w, h)
            if (longest in 1 until side) {
                d.setTargetSize(max(1, (w.toLong() * longest / side).toInt()), max(1, (h.toLong() * longest / side).toInt()))
            }
        }
        return plain(bitmap) to true
    }

    private fun old(file: File, longest: Int): Bitmap? {
        val o = BitmapFactory.Options()
        o.inJustDecodeBounds = true
        BitmapFactory.decodeFile(file.path, o)
        val side = max(o.outWidth, o.outHeight)
        if (side <= 0) return null
        o.inJustDecodeBounds = false
        o.inPreferredConfig = Bitmap.Config.ARGB_8888
        o.inPreferredColorSpace = ColorSpace.get(ColorSpace.Named.SRGB)
        o.inSampleSize = 1
        while (longest > 0 && side / (o.inSampleSize * 2) >= longest) o.inSampleSize *= 2
        return BitmapFactory.decodeFile(file.path, o)?.let { plain(it) }
    }

    /** Rust reads four bytes for each pixel. Files with more than 8 bits come with eight. */
    private fun plain(b: Bitmap): Bitmap {
        if (b.config == Bitmap.Config.ARGB_8888) return b
        val out = b.copy(Bitmap.Config.ARGB_8888, false) ?: throw IOException("no copy")
        b.recycle()
        return out
    }

    /** What is left to turn, as in EXIF. The system turns finished photos upright, but not those out of a RAW file. */
    private fun turn(exif: ExifInterface?, b: Bitmap, upright: Boolean): Int {
        val said = exif?.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)?.takeIf { it in 1..8 } ?: 1
        if (!upright) return said
        val wide = exif?.getAttributeInt(ExifInterface.TAG_IMAGE_WIDTH, 0) ?: 0
        val high = exif?.getAttributeInt(ExifInterface.TAG_IMAGE_LENGTH, 0) ?: 0
        // Only a quarter can be seen from the shape, and only in a picture that is not square.
        val lies = said >= 5 && wide != high && wide > 0 && high > 0 && (wide > high) == (b.width > b.height)
        return if (lies) said else 1
    }

    /** The names are those of `rust/core/src/exif.rs`. */
    private fun json(e: ExifInterface?, turn: Int): String {
        val out = JSONObject().put("orientation", turn)
        if (e == null) return out.toString()
        fun text(name: String, vararg tags: String) {
            tags.firstNotNullOfOrNull { e.getAttribute(it)?.trim()?.ifEmpty { null } }?.let { out.put(name, it) }
        }
        fun number(name: String, tag: String) {
            e.getAttributeDouble(tag, 0.0).takeIf { it > 0 && it.isFinite() }?.let { out.put(name, it) }
        }
        fun whole(name: String, tag: String) {
            e.getAttributeInt(tag, 0).takeIf { it in 1..65535 }?.let { out.put(name, it) }
        }
        text("taken", ExifInterface.TAG_DATETIME_ORIGINAL, ExifInterface.TAG_DATETIME)
        text("offset", ExifInterface.TAG_OFFSET_TIME_ORIGINAL)
        text("make", ExifInterface.TAG_MAKE)
        text("model", ExifInterface.TAG_MODEL)
        text("lens", ExifInterface.TAG_LENS_MODEL)
        text("artist", ExifInterface.TAG_ARTIST)
        text("copyright", ExifInterface.TAG_COPYRIGHT)
        number("shutter", ExifInterface.TAG_EXPOSURE_TIME)
        number("aperture", ExifInterface.TAG_F_NUMBER)
        whole("iso", ExifInterface.TAG_PHOTOGRAPHIC_SENSITIVITY)
        number("focal", ExifInterface.TAG_FOCAL_LENGTH)
        whole("focal35", ExifInterface.TAG_FOCAL_LENGTH_IN_35MM_FILM)
        e.latLong?.let {
            out.put("place", org.json.JSONArray().put(it[0]).put(it[1]))
            val height = e.getAltitude(Double.NaN)
            if (!height.isNaN()) out.put("height", height)
        }
        return out.toString()
    }
}
