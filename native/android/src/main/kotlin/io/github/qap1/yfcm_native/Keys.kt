package io.github.qap1.yfcm_native

import android.view.KeyEvent

/**
 * The volume keys, the button of a headset and the one of a remote press the shutter while the camera is open. Only the
 * activity gets them, so it asks here first.
 */
object Keys {
    /** Gets "down", "up" or "cancel". Null while the camera is closed: then the keys do what they always do. */
    internal var press: ((String) -> Unit)? = null

    /** The page of the camera is in front. On all other pages the keys are for the sound again. */
    internal var on = true

    /** True when the key was for the shutter and nothing else must happen. */
    @JvmStatic
    fun take(event: KeyEvent): Boolean {
        val press = press?.takeIf { on } ?: return false
        when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP,
            KeyEvent.KEYCODE_VOLUME_DOWN,
            KeyEvent.KEYCODE_CAMERA,
            KeyEvent.KEYCODE_HEADSETHOOK,
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
            -> Unit
            else -> return false
        }
        when (event.action) {
            // A key that is held says so again and again.
            KeyEvent.ACTION_DOWN -> if (event.repeatCount == 0) press("down")
            KeyEvent.ACTION_UP -> press(if (event.isCanceled) "cancel" else "up")
        }
        return true
    }
}
