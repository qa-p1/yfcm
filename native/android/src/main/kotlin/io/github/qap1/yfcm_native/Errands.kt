package io.github.qap1.yfcm_native

/**
 * yfcm opened for one thing only: over the lock of the phone, or for an app that wants a photo. It runs beside the app
 * itself, with an activity and a Dart of its own, so that nothing of the app is ever seen there. `lib/core/errand.dart` is
 * the other side.
 */
interface Errand {
    /** Asks for the face, the finger or the code and opens the app itself. Says whether that worked. */
    fun unlock(done: (Boolean) -> Unit)

    /** Hands a finished photo to the app that asked and closes. False when it did not take it. Not for the main thread. */
    fun answer(path: String): Boolean

    companion object {
        /** An errand took photos that the app itself does not know yet. */
        @Volatile
        var tookPhotos = false
    }
}
