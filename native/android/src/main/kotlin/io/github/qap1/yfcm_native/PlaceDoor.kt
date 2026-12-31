package io.github.qap1.yfcm_native

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Where the phone is, only while the person has places on and yfcm is open. It comes from the phone and goes nowhere. */
internal class PlaceDoor(context: Context, private val screen: Screen) :
    MethodChannel.MethodCallHandler,
    LocationListener {
    private val places = context.getSystemService(LocationManager::class.java)
    private var follows = false
    private var last: Location? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "can" -> result.success(places != null && places.allProviders.isNotEmpty())
            "allow" -> {
                if (may()) return result.success(state())
                screen.permit(listOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)) {
                    if (follows) follow()
                    result.success(state())
                }
            }
            "follow" -> {
                follows = call.argument<Boolean>("on") ?: false
                if (follows) follow() else end()
                result.success(null)
            }
            "here" -> result.success(here())
            else -> result.notImplemented()
        }
    }

    private fun may() = screen.has(Manifest.permission.ACCESS_FINE_LOCATION) || screen.has(Manifest.permission.ACCESS_COARSE_LOCATION)

    private fun state() = if (!may()) "refused" else if (sources().isEmpty()) "off" else "ok"

    /** What is on now. The satellites need the exact permission. */
    private fun sources(): List<String> = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER).filter {
        try {
            places?.isProviderEnabled(it) == true &&
                (it != LocationManager.GPS_PROVIDER || screen.has(Manifest.permission.ACCESS_FINE_LOCATION))
        } catch (_: RuntimeException) {
            false
        }
    }

    @SuppressLint("MissingPermission")
    private fun follow() {
        val from = places ?: return
        if (!may()) return
        from.removeUpdates(this)
        // Every ten seconds and thirty metres is enough for a photo, and kind to the battery.
        for (name in sources()) from.requestLocationUpdates(name, 10_000L, 30f, this, Looper.getMainLooper())
    }

    fun end() {
        places?.removeUpdates(this)
        last = null
    }

    @SuppressLint("MissingPermission")
    private fun here(): List<Double>? {
        if (!follows || !may()) return null
        val known = sources().mapNotNull {
            try {
                places?.getLastKnownLocation(it)
            } catch (_: RuntimeException) {
                null
            }
        } + listOfNotNull(last)
        val fresh = known.filter { SystemClock.elapsedRealtimeNanos() - it.elapsedRealtimeNanos < 120_000_000_000L }
        return fresh.minByOrNull { if (it.hasAccuracy()) it.accuracy else 5000f }?.let { listOf(it.latitude, it.longitude) }
    }

    override fun onLocationChanged(location: Location) {
        last = location
    }

    // Android 10 and older call these, and an app that lacks them ends.
    override fun onProviderEnabled(provider: String) = Unit

    override fun onProviderDisabled(provider: String) = Unit

    @Deprecated("Called by Android 9 and older only")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
}
