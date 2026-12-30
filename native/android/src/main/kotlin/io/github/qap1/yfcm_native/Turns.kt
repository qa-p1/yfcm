package io.github.qap1.yfcm_native

import kotlin.math.abs

/**
 * How the phone, its sensor and its screen are turned against each other. Everything is in quarters clockwise, 0 to 3.
 */
internal object Turns {
    /**
     * How the device is held, from the degrees of its sensor (0 is upright, 90 is turned clockwise). Near the middle
     * between two ways it stays with [before], so that a photo taken at an angle does not jump.
     */
    fun held(degrees: Int, before: Int): Int {
        if (degrees < 0) return before
        val at = degrees % 360
        val away = abs(at - before * 90).let { minOf(it, 360 - it) }
        return if (away <= 55) before else ((at + 45) / 90) % 4
    }

    /** How the picture on the screen is turned, when the screen itself has turned along (`Display.getRotation`). */
    fun picture(held: Int, display: Int): Int = (held + display) % 4

    /** How far things on the screen turn to stand upright. */
    fun things(picture: Int): Int = (4 - picture) % 4

    /** The rotation (`Surface.ROTATION_0` to `ROTATION_270`) that makes a photo stand upright. */
    fun target(held: Int): Int = (4 - held) % 4

    /**
     * From a place in the upright picture to the same place on the sensor, whose picture is turned by [quarters] to stand
     * upright. The picture of a front camera is a mirror on the screen, but not on the sensor.
     */
    fun onSensor(x: Double, y: Double, quarters: Int, mirror: Boolean): Pair<Double, Double> {
        val across = if (mirror) 1 - x else x
        return when (quarters and 3) {
            0 -> across to y
            1 -> y to 1 - across
            2 -> 1 - across to 1 - y
            else -> 1 - y to across
        }
    }

    /**
     * Degrees between the horizon and the picture, from what the gravity sensor says (upright is y = 9.8). The nearest
     * quarter counts, so that it works in every way to hold the phone. Null when it lies flat, where there is no horizon.
     */
    fun tilt(x: Float, y: Float, z: Float): Double? {
        val all = Math.sqrt((x * x + y * y + z * z).toDouble())
        if (all < 1 || abs(z) / all > 0.94) return null
        val angle = Math.toDegrees(Math.atan2(-x.toDouble(), y.toDouble()))
        return angle - Math.rint(angle / 90) * 90
    }
}
