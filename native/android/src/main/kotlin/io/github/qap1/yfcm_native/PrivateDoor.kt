package io.github.qap1.yfcm_native

import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.provider.MediaStore
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.view.WindowManager
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.security.GeneralSecurityException
import java.security.KeyStore
import java.util.concurrent.Executor
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The lock of the private album: a secret that the phone gives back only for the face or the finger of the person, and a
 * curtain before screenshots and the list of open apps. The code of the album is made in Rust and never comes here.
 */
internal class PrivateDoor(
    private val context: Context,
    private val screen: Screen,
    private val work: Executor,
    private val main: Handler,
) : MethodChannel.MethodCallHandler {
    /** Not part of a backup, because its key never leaves this phone. */
    private val kept = File(context.noBackupFilesDir, "private.key")
    private var hidden = false

    init {
        screen.onAttach = { draw() }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "can" -> result.success(can())
            "keep" -> keep(call.argument<ByteArray>("secret") ?: ByteArray(0), result)
            "give" -> give(result)
            "drop" -> {
                drop()
                result.success(null)
            }
            "curtain" -> {
                hidden = call.argument<Boolean>("on") ?: false
                draw()
                result.success(null)
            }
            "forget" -> forget(
                call.argument<List<String>>("names") ?: emptyList(),
                result,
            )
            else -> result.notImplemented()
        }
    }

    private fun draw() {
        val window = screen.activity?.window ?: return
        if (hidden) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE) else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    // ---- face and finger

    /** Android 10 is the first that says whether somebody has set a finger up. */
    private fun can(): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val who = context.getSystemService(BiometricManager::class.java) ?: return null
        @Suppress("DEPRECATION")
        val now = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            who.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
        } else {
            who.canAuthenticate()
        }
        if (now != BiometricManager.BIOMETRIC_SUCCESS) return null
        val face = context.packageManager.hasSystemFeature(PackageManager.FEATURE_FACE)
        val finger = context.packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
        return if (face && finger) "either" else if (face) "face" else "finger"
    }

    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    /** A key that works only right after the person was seen. It ends when somebody adds a finger to the phone. */
    private fun fresh(): SecretKey {
        drop()
        val wish = KeyGenParameterSpec.Builder(KEY, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(wish)
            generateKey()
        }
    }

    private fun drop() {
        kept.delete()
        try {
            store().deleteEntry(KEY)
        } catch (_: GeneralSecurityException) {
            // It was not there.
        } catch (_: IOException) {
            // The same.
        }
    }

    private fun keep(secret: ByteArray, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || secret.isEmpty() || can() == null) return result.success(false)
        val cipher = try {
            Cipher.getInstance(HOW).apply { init(Cipher.ENCRYPT_MODE, fresh()) }
        } catch (_: GeneralSecurityException) {
            return result.success(false)
        }
        seen(cipher, "Open the private album this way") { open ->
            val ok = open != null && try {
                val closed = open.doFinal(secret)
                kept.writeBytes(byteArrayOf(open.iv.size.toByte()) + open.iv + closed)
                true
            } catch (_: GeneralSecurityException) {
                false
            } catch (_: IOException) {
                false
            }
            secret.fill(0)
            if (!ok) drop()
            result.success(ok)
        }
    }

    private fun give(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !kept.exists()) return result.success(null)
        val all: ByteArray
        val cipher: Cipher
        try {
            all = kept.readBytes()
            val key = store().getKey(KEY, null) as? SecretKey ?: return result.success(null)
            cipher = Cipher.getInstance(HOW)
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, all, 1, all[0].toInt()))
        } catch (_: GeneralSecurityException) {
            // A finger was added since. The code still opens the album, and then it can be set up anew.
            return result.success(null)
        } catch (_: IOException) {
            return result.success(null)
        } catch (_: RuntimeException) {
            return result.success(null)
        }
        seen(cipher, "Open your private album") { open ->
            val from = 1 + all[0]
            result.success(
                try {
                    open?.doFinal(all, from, all.size - from)
                } catch (_: GeneralSecurityException) {
                    null
                },
            )
        }
    }

    /** Asks for the face or the finger. Null when it was not the person, or they said no. */
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun seen(cipher: Cipher, why: String, then: (Cipher?) -> Unit) {
        val activity = screen.activity ?: return then(null)
        val now: Executor = context.mainExecutor
        var answered = false
        fun once(c: Cipher?) {
            if (answered) return
            answered = true
            then(c)
        }
        val ask = BiometricPrompt.Builder(activity)
            .setTitle(why)
            .setNegativeButton("Use the code", now) { _, _ -> once(null) }
            .setConfirmationRequired(false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            ask.setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
        }
        ask.build().authenticate(
            BiometricPrompt.CryptoObject(cipher),
            CancellationSignal(),
            now,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) =
                    once(result.cryptoObject?.cipher)

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) = once(null)
            },
        )
    }

    // ---- finished copies among the photos of the phone

    /** Deletes copies that yfcm itself has put there, by their names. After a new installation the phone asks the person. */
    private fun forget(names: List<String>, result: MethodChannel.Result) = work.execute {
        val foreign = ArrayList<Uri>()
        var done = 0
        for (from in listOf(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, MediaStore.Video.Media.EXTERNAL_CONTENT_URI)) {
            for (some in names.chunked(200)) {
                val found = ArrayList<Uri>()
                try {
                    context.contentResolver.query(
                        from,
                        arrayOf(MediaStore.MediaColumns._ID),
                        "${MediaStore.MediaColumns.DISPLAY_NAME} IN (${some.joinToString(",") { "?" }})",
                        some.toTypedArray(),
                        null,
                    )?.use { c -> while (c.moveToNext()) found += ContentUris.withAppendedId(from, c.getLong(0)) }
                } catch (_: RuntimeException) {
                    continue
                }
                for (u in found) {
                    try {
                        done += context.contentResolver.delete(u, null, null)
                    } catch (_: SecurityException) {
                        foreign += u
                    }
                }
            }
        }
        main.post {
            if (foreign.isEmpty() || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return@post result.success(done)
            screen.ask({ activity, number ->
                val wish = MediaStore.createDeleteRequest(context.contentResolver, foreign)
                activity.startIntentSenderForResult(wish.intentSender, number, null, 0, 0, 0)
            }) { yes -> result.success(done + if (yes) foreign.size else 0) }
        }
    }

    private companion object {
        const val KEY = "yfcm.private"
        const val HOW = "AES/GCM/NoPadding"
    }
}
