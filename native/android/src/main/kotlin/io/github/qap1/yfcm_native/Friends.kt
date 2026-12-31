package io.github.qap1.yfcm_native

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** The other yf apps: a film for yfvp, a place for yfgo, a photo as a note for yfme. Only those that are here and take it. */
internal class Friends(private val context: Context, private val screen: Screen) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "there" -> {
                val probe = Uri.parse("content://${context.packageName}.yfcm.files/probe")
                val all = mapOf("yfvp" to film(probe), "yfgo" to place(0.0, 0.0), "yfme" to note(probe))
                result.success(all.filterValues { takes(it) }.keys.toList())
            }
            "give" -> {
                val path = call.argument<String>("path")
                val north = call.argument<Double>("north")
                val east = call.argument<Double>("east")
                val wish = when (call.argument<String>("to")) {
                    "yfvp" -> path?.let { film(uri(it)) }
                    "yfgo" -> if (north != null && east != null) place(north, east) else null
                    "yfme" -> path?.let { note(uri(it)) }
                    else -> null
                }
                result.success(wish != null && open(wish))
            }
            else -> result.notImplemented()
        }
    }

    private fun uri(path: String): Uri = FileProvider.getUriForFile(context, "${context.packageName}.yfcm.files", File(path))

    private fun film(uri: Uri) = Intent(Intent.ACTION_VIEW)
        .setDataAndType(uri, "video/mp4")
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        .setPackage("io.github.qap1.yfvp")

    private fun place(north: Double, east: Double) =
        Intent(Intent.ACTION_VIEW, Uri.parse("geo:$north,$east?q=$north,$east")).setPackage("io.github.qap1.yfgo")

    private fun note(uri: Uri): Intent {
        val wish = Intent(Intent.ACTION_SEND).setType("image/jpeg").putExtra(Intent.EXTRA_STREAM, uri)
        wish.clipData = ClipData.newRawUri("yfcm", uri)
        return wish.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).setPackage("io.github.qap1.yfme")
    }

    private fun takes(wish: Intent) = wish.resolveActivity(context.packageManager) != null

    private fun open(wish: Intent): Boolean = try {
        val from = screen.activity
        if (from == null) context.startActivity(wish.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) else from.startActivity(wish)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }
}
