package io.github.qap1.yfcm

import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.github.qap1.yfcm_native.Keys

class MainActivity : FlutterActivity() {
    /** The volume keys press the shutter while the camera is open. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean = Keys.take(event) || super.dispatchKeyEvent(event)
}
