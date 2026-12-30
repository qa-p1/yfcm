package io.github.qap1.yfcm_native

import android.graphics.ImageFormat
import android.os.Handler
import android.os.Looper
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import java.io.File
import java.io.IOException

/**
 * One press of the shutter until its files are whole on the disk. The camera calls it on a thread for files, [done] is
 * called once, on the main thread, with the names of the files or with the reason why there are none.
 */
internal class Shot(
    private val folder: File,
    private val quarters: Int,
    /** The camera gives a RAW file as well. */
    private val both: Boolean,
    /** And it is wanted. */
    private val keepRaw: Boolean,
    private val done: (Map<String, Any>?, String?) -> Unit,
) : ImageCapture.OnImageSavedCallback {
    private val main = Handler(Looper.getMainLooper())
    private val jpeg = File(folder, "original.jpg")
    private val raw = File(folder, "original.dng")
    private val files = HashMap<String, Any>()
    private var why: String? = null
    private var left = if (both) 2 else 1
    private var over = false

    private fun part(of: File) = File(folder, "${of.name}.part")

    /** Asks the camera for the photo. */
    fun take(photos: ImageCapture, disk: java.util.concurrent.Executor) {
        fun into(f: File) = ImageCapture.OutputFileOptions.Builder(part(f)).build()
        if (both) photos.takePicture(into(raw), into(jpeg), disk, this) else photos.takePicture(into(jpeg), disk, this)
    }

    @Synchronized
    override fun onImageSaved(results: ImageCapture.OutputFileResults) {
        val isRaw = both && results.imageFormat == ImageFormat.RAW_SENSOR
        val to = if (isRaw) raw else jpeg
        try {
            if (isRaw && !keepRaw) {
                part(to).delete()
            } else {
                Files.keep(part(to), to)
                files[if (isRaw) "raw" else "path"] = to.path
            }
        } catch (e: IOException) {
            why = if (Files.isFull(e, folder)) "full" else "save"
        }
        if (--left <= 0) finish()
    }

    @Synchronized
    override fun onError(e: ImageCaptureException) {
        why = when {
            Files.isFull(e, folder) -> "full"
            e.imageCaptureError == ImageCapture.ERROR_FILE_IO -> "save"
            e.imageCaptureError == ImageCapture.ERROR_CAMERA_CLOSED -> "closed"
            else -> "capture"
        }
        if (--left <= 0) return finish()
        // One of the two files failed. The other may still come, or not, and nobody says which.
        main.postDelayed(::finish, 3000)
    }

    @Synchronized
    private fun finish() {
        if (over) return
        over = true
        // A RAW alone is still a photo.
        files["raw"]?.let { files.putIfAbsent("path", it) }
        files["quarters"] = quarters
        val whole = files.containsKey("path")
        if (!whole) {
            part(jpeg).delete()
            part(raw).delete()
        }
        val said = HashMap(files)
        main.post { if (whole) done(said, null) else done(null, why ?: "nothing came") }
    }
}
