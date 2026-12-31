package io.github.qap1.yfcm_native

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.view.WindowManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Photos on real paper, and a phone that stands somewhere alone as a booth. Dart asks over `yfcm/paper`. */
internal class PaperDoor(private val activity: () -> Activity?) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val page = activity()
        if (page == null) {
            result.error("print", "no page", null)
            return
        }
        val on = call.argument<Boolean>("on") ?: false
        when (call.method) {
            "print" -> print(page, call, result)
            "awake" -> {
                val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (on) page.window.addFlags(flag) else page.window.clearFlags(flag)
                result.success(null)
            }
            "pin" -> {
                pin(page, on)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** The system asks the person first. Without it the booth has its own lock only. */
    private fun pin(page: Activity, on: Boolean) {
        val manager = page.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val pinned = (manager?.lockTaskModeState ?: ActivityManager.LOCK_TASK_MODE_NONE) != ActivityManager.LOCK_TASK_MODE_NONE
        if (on == pinned) return
        try {
            if (on) page.startLockTask() else page.stopLockTask()
        } catch (e: IllegalStateException) {
            // Another page is in front, or a rule of the phone forbids it.
        } catch (e: SecurityException) {
            // The phone was locked by somebody else.
        }
    }

    private fun print(page: Activity, call: MethodCall, result: MethodChannel.Result) {
        val file = call.argument<String>("path")?.let(::File)
        val wide = call.argument<Double>("wide")
        val high = call.argument<Double>("high")
        val manager = page.getSystemService(Context.PRINT_SERVICE) as? PrintManager
        if (file == null || wide == null || high == null || manager == null) {
            result.error("print", "this phone cannot print", null)
            return
        }
        val name = call.argument<String>("title") ?: "yfcm"
        val attributes = PrintAttributes.Builder()
            .setMediaSize(paper(wide, high))
            .setColorMode(PrintAttributes.COLOR_MODE_COLOR)
            .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
            .build()
        try {
            manager.print(name, Pages(file, name), attributes)
            result.success(null)
        } catch (e: RuntimeException) {
            result.error("print", e.message, null)
        }
    }

    /** The paper with a name that printers know, or one of exactly this size. Both sides are millimetres. */
    private fun paper(wide: Double, high: Double): PrintAttributes.MediaSize {
        val (short, long) = mils(min(wide, high)) to mils(max(wide, high))
        val known = listOf(
            PrintAttributes.MediaSize.NA_INDEX_4X6,
            PrintAttributes.MediaSize.ISO_A6,
            PrintAttributes.MediaSize.ISO_A5,
            PrintAttributes.MediaSize.ISO_A4,
            PrintAttributes.MediaSize.ISO_A3,
            PrintAttributes.MediaSize.NA_LETTER,
        ).firstOrNull { abs(it.widthMils - short) < 60 && abs(it.heightMils - long) < 60 }
        val upright = known ?: PrintAttributes.MediaSize("yfcm_${short}_$long", "${min(wide, high).roundToInt()} × ${max(wide, high).roundToInt()} mm", short, long)
        return if (wide > high) upright.asLandscape() else upright
    }

    /** Thousandths of an inch. */
    private fun mils(mm: Double): Int = (mm / 25.4 * 1000).roundToInt()
}

/** Hands a PDF that is finished to the printer page of the system. */
private class Pages(private val file: File, private val name: String) : PrintDocumentAdapter() {
    override fun onLayout(
        oldAttributes: PrintAttributes?,
        newAttributes: PrintAttributes,
        cancellationSignal: CancellationSignal?,
        callback: PrintDocumentAdapter.LayoutResultCallback,
        extras: Bundle?,
    ) {
        if (cancellationSignal?.isCanceled == true) {
            callback.onLayoutCancelled()
            return
        }
        val info = PrintDocumentInfo.Builder("$name.pdf").setContentType(PrintDocumentInfo.CONTENT_TYPE_PHOTO).build()
        // The sheets are what they are, whatever paper is chosen afterwards.
        callback.onLayoutFinished(info, oldAttributes == null)
    }

    override fun onWrite(
        pages: Array<out PageRange>,
        destination: ParcelFileDescriptor,
        cancellationSignal: CancellationSignal?,
        callback: PrintDocumentAdapter.WriteResultCallback,
    ) {
        // Large photos take a moment, and this is the main thread.
        Thread({
            try {
                FileInputStream(file).use { from ->
                    FileOutputStream(destination.fileDescriptor).use { to -> from.copyTo(to) }
                }
                if (cancellationSignal?.isCanceled == true) {
                    callback.onWriteCancelled()
                } else {
                    callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                }
            } catch (e: IOException) {
                callback.onWriteFailed(e.message)
            }
        }, "yfcm.print").start()
    }
}
