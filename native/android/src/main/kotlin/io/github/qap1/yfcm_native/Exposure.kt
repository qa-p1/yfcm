package io.github.qap1.yfcm_native

import kotlin.math.min
import kotlin.math.pow

/** How light is divided between time and ISO. It only computes, so that it can be tested. Times are in seconds. */
internal object Exposure {
    /** The screen never waits longer than this for a picture. */
    const val SHOWN = 0.2

    /** [ev] steps more light than before: first a longer time, and what does not go into it into the ISO. */
    fun lit(
        time: Double,
        iso: Double,
        ev: Double,
        times: ClosedFloatingPointRange<Double>,
        isos: ClosedFloatingPointRange<Double>,
    ): Pair<Double, Double> {
        val want = time * 2.0.pow(ev)
        val t = want.coerceIn(times)
        return t to (iso * (want / t)).coerceIn(isos)
    }

    /** What the live picture uses instead of a long exposure, so that it goes on moving. */
    fun shown(time: Double, iso: Double, isos: ClosedFloatingPointRange<Double>): Pair<Double, Double> {
        val t = min(time, SHOWN)
        return t to (iso * (time / t)).coerceIn(isos)
    }
}
