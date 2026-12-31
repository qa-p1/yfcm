package io.github.qap1.yfcm

import android.app.Activity
import android.app.KeyguardManager
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.github.qap1.yfcm_native.Errand
import io.github.qap1.yfcm_native.Keys
import java.io.File
import java.io.IOException

/** yfcm beside itself, for one errand. It has a Dart of its own that hears the word of the errand before its first page. */
abstract class OutsideActivity(private val word: String) :
    FlutterActivity(),
    Errand {
    override fun getDartEntrypointArgs(): List<String> = listOf(word)

    override fun shouldHandleDeeplinking(): Boolean = false

    override fun dispatchKeyEvent(event: KeyEvent): Boolean = Keys.take(event) || super.dispatchKeyEvent(event)

    override fun onStop() {
        // The app itself looks for new photos when it is opened next.
        Errand.tookPhotos = true
        super.onStop()
    }

    override fun unlock(done: (Boolean) -> Unit) = done(false)

    override fun answer(path: String): Boolean = false
}

/**
 * The camera over the lock, opened by two presses of the power key, a button on the lock screen or the tile. It shows no photo
 * from before, and it is over as soon as it is not seen any more.
 */
class LockedCameraActivity : OutsideActivity("--locked") {
    private val keyguard get() = getSystemService(KeyguardManager::class.java)
    private var asks = false

    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        super.onCreate(savedInstanceState)
        // Nothing is locked, so there is nothing to hide.
        if (keyguard?.isKeyguardLocked != true) openApp()
    }

    private fun openApp() {
        startActivity(Intent(this, MainActivity::class.java).setAction(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA))
        finish()
    }

    override fun unlock(done: (Boolean) -> Unit) {
        val lock = keyguard ?: return done(false)
        if (!lock.isKeyguardLocked) {
            done(true)
            return openApp()
        }
        asks = true
        lock.requestDismissKeyguard(
            this,
            object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() {
                    asks = false
                    done(true)
                    openApp()
                }

                override fun onDismissCancelled() {
                    asks = false
                    done(false)
                }

                override fun onDismissError() {
                    asks = false
                    done(false)
                }
            },
        )
    }

    override fun onStop() {
        super.onStop()
        // The next one who picks the phone up begins anew.
        if (!asks && !isChangingConfigurations) finishAndRemoveTask()
    }
}

/** Another app wants a photo. It gets the finished one, with the look of the camera, as a JPEG. */
class PhotoForOthersActivity : OutsideActivity("--one-photo") {
    override fun answer(path: String): Boolean {
        val file = File(path)
        val back = Intent()
        try {
            val to = place()
            if (to == null) {
                // The caller named no place and gets a small picture, as every camera does it.
                back.putExtra("data", small(file) ?: return false)
            } else {
                // An app may only name a place that it can give away itself, never a path on the disk.
                if (to.scheme != "content" || to.authority?.startsWith(packageName) == true) return false
                val out = open(to) ?: return false
                out.use { o -> file.inputStream().use { it.copyTo(o, 1 shl 16) } }
            }
        } catch (_: IOException) {
            return false
        } catch (_: RuntimeException) {
            // The caller took the right to write away, or its place is not there any more.
            return false
        }
        runOnUiThread {
            setResult(Activity.RESULT_OK, back)
            finish()
        }
        return true
    }

    private fun place(): Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        intent.getParcelableExtra(MediaStore.EXTRA_OUTPUT, Uri::class.java)
    } else {
        @Suppress("DEPRECATION")
        intent.getParcelableExtra(MediaStore.EXTRA_OUTPUT)
    }

    /** Not every app can empty its file first. */
    private fun open(to: Uri) = try {
        contentResolver.openOutputStream(to, "rwt")
    } catch (_: IllegalArgumentException) {
        contentResolver.openOutputStream(to)
    }

    private fun small(file: File) = BitmapFactory.Options().let { o ->
        o.inJustDecodeBounds = true
        BitmapFactory.decodeFile(file.path, o)
        o.inJustDecodeBounds = false
        o.inSampleSize = 1
        while (maxOf(o.outWidth, o.outHeight) / o.inSampleSize > 512) o.inSampleSize *= 2
        BitmapFactory.decodeFile(file.path, o)
    }
}
