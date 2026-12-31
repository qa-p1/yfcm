package io.github.qap1.yfcm

import android.app.Activity
import android.app.AlertDialog
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle

/** Asks which camera a widget opens. The phone shows it when the widget is put down, and later from its own menu. */
class ChooseCameraActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val widget = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val back = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widget)
        // Going back without a choice puts no widget down.
        setResult(RESULT_CANCELED, back)
        if (widget == AppWidgetManager.INVALID_APPWIDGET_ID) return finish()
        val all = Names.read(this)
        AlertDialog.Builder(this)
            .setTitle(R.string.widget_choose)
            .setItems(all.map { it.name }.toTypedArray()) { _, i ->
                Names.choose(this, widget, all[i].id)
                val draw = Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                    .setComponent(ComponentName(this, OneCameraWidget::class.java))
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, intArrayOf(widget))
                sendBroadcast(draw)
                setResult(RESULT_OK, back)
            }
            .setOnDismissListener { finish() }
            .show()
    }
}
