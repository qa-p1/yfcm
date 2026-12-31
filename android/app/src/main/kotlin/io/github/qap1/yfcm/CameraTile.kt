package io.github.qap1.yfcm

import android.app.PendingIntent
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/** Opens the camera from the quick settings, also while the phone is locked. */
class CameraTile : TileService() {
    override fun onStartListening() {
        val tile = qsTile ?: return
        // It is a button and nothing that is on or off.
        tile.state = Tile.STATE_INACTIVE
        tile.updateTile()
    }

    override fun onClick() {
        val to = if (isLocked) {
            Intent(this, LockedCameraActivity::class.java).setAction(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA_SECURE)
        } else {
            Intent(this, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.parse("yfcm://camera"))
        }
        to.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(
                PendingIntent.getActivity(this, 0, to, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
            )
        } else {
            @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated")
            startActivityAndCollapse(to)
        }
    }
}
