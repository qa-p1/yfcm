package io.github.qap1.yfcm_native

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.FaceDetector
import android.os.BatteryManager
import android.os.Handler
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

/**
 * What the phone itself can say about a photo. Android finds faces that look at the camera. It names no things: that would
 * need a model that belongs to somebody, so yfcm does not claim it.
 */
internal class Sight(
    private val context: Context,
    private val work: Executor,
    private val main: Handler,
) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "can" -> result.success(mapOf("faces" to true, "words" to false))
            "charging" -> result.success(context.getSystemService(BatteryManager::class.java)?.isCharging ?: false)
            "look" -> {
                val path = call.argument<String>("path") ?: ""
                work.execute {
                    val n = try {
                        faces(path)
                    } catch (_: RuntimeException) {
                        null
                    }
                    main.post { result.success(mapOf("faces" to n, "words" to emptyList<String>())) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun faces(path: String): Int? {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, size)
        val longest = maxOf(size.outWidth, size.outHeight)
        if (longest <= 0) return null
        val how = BitmapFactory.Options().apply {
            inSampleSize = Integer.highestOneBit(maxOf(1, longest / 640))
            // The detector takes no other kind.
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        val read = BitmapFactory.decodeFile(path, how) ?: return null
        // It wants an even width.
        val even = if (read.width % 2 == 0 && read.config == Bitmap.Config.RGB_565) {
            read
        } else {
            val cut = Bitmap.createBitmap(read, 0, 0, read.width and 1.inv(), read.height)
            if (cut.config == Bitmap.Config.RGB_565) cut else cut.copy(Bitmap.Config.RGB_565, false) ?: return null
        }
        val found = arrayOfNulls<FaceDetector.Face>(8)
        FaceDetector(even.width, even.height, found.size).findFaces(even, found)
        // It sees faces in curtains too, so only those that it is sure of count.
        return found.count { it != null && it.confidence() > 0.51f }
    }
}
