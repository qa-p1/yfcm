package io.github.qap1.yfcm_native

import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sqrt

/** What a sensor sees of one kind of light, as the maker measured it. Tables have three rows, one after the other. */
internal class Measured(
    val kelvin: Double,
    /** From the colours of the eye (XYZ) to those of the sensor. */
    val sensor: DoubleArray,
    /** From white-balanced sensor colours to XYZ under daylight of 5000 K. */
    val forward: DoubleArray?,
)

/** How much more red and blue get than green. */
internal data class Gains(val red: Double, val blue: Double)

/**
 * White balance in kelvin. Android wants gains for red, green and blue, and each sensor needs its own for the same light.
 * It only computes, so that it can be tested.
 */
internal class White(one: Measured, two: Measured? = null) {
    private val low = if (two != null && two.kelvin < one.kelvin) two else one
    private val high = if (two != null && two.kelvin < one.kelvin) one else two ?: one

    /** How much of [high] counts at a colour of light. Light is mixed by one over kelvin, as the eye sees it. */
    private fun part(kelvin: Double): Double {
        if (low.kelvin == high.kelvin) return 0.0
        return ((1 / low.kelvin - 1 / kelvin) / (1 / low.kelvin - 1 / high.kelvin)).coerceIn(0.0, 1.0)
    }

    private fun mixed(a: DoubleArray, b: DoubleArray, t: Double) = DoubleArray(9) { a[it] * (1 - t) + b[it] * t }

    /** The gains that make white of a light. [tint] goes from -100 for a light with magenta to 100 for one with green. */
    fun gains(kelvin: Double, tint: Double): Gains {
        val seen = times(mixed(low.sensor, high.sensor, part(kelvin)), light(kelvin, tint))
        val green = max(seen[1], 1e-4)
        return Gains(green / max(seen[0], 1e-4), green / max(seen[2], 1e-4))
    }

    /** From balanced sensor colours to linear sRGB, or null when the maker says nothing about it. */
    fun colours(kelvin: Double): DoubleArray? {
        val a = low.forward ?: return null
        val b = high.forward ?: return null
        val m = mixed(a, b, part(kelvin))
        return DoubleArray(9) { i -> (0..2).sumOf { SRGB[i / 3 * 3 + it] * m[it * 3 + i % 3] } }
    }

    /** The other way around: which light needs these gains. */
    fun find(g: Gains): Pair<Double, Double> {
        fun off(mired: Double, tint: Double): Double {
            val t = gains(1e6 / mired, tint)
            return ln(t.red / g.red).pow(2) + ln(t.blue / g.blue).pow(2)
        }
        var mired = 250.0
        var tint = 0.0
        var step = 40.0
        var side = 25.0
        repeat(9) {
            var best = Double.MAX_VALUE
            var to = mired to tint
            for (i in -5..5) for (k in -4..4) {
                val m = (mired + i * step).coerceIn(100.0, 500.0)
                val t = (tint + k * side).coerceIn(-100.0, 100.0)
                val o = off(m, t)
                if (o < best) {
                    best = o
                    to = m to t
                }
            }
            mired = to.first
            tint = to.second
            step /= 2.5
            side /= 2.5
        }
        return 1e6 / mired to tint
    }

    /**
     * White as a grey card needs it. [middle] is what the card looks like now in linear sRGB, [now] the gains that made it
     * look so, [colours] the table that was used with them. Null when the card is too dark or burnt out.
     */
    fun grey(middle: DoubleArray, now: Gains, colours: DoubleArray): Pair<Double, Double>? {
        if (middle.size < 3 || middle.max() !in 0.005..0.98) return null
        val seen = times(turned(colours) ?: return null, middle)
        if (seen.min() <= 0) return null
        return find(Gains(now.red * seen[1] / seen[0], now.blue * seen[1] / seen[2]))
    }

    companion object {
        /** From XYZ under 5000 K to linear sRGB, whose white is 6500 K. */
        private val SRGB = doubleArrayOf(
            3.1338561, -1.6168667, -0.4906146, -0.9787684, 1.9161415, 0.0334540, 0.0719453, -0.2289914, 1.4052427,
        )

        fun times(m: DoubleArray, v: DoubleArray) = DoubleArray(3) { m[it * 3] * v[0] + m[it * 3 + 1] * v[1] + m[it * 3 + 2] * v[2] }

        fun times9(a: DoubleArray, b: DoubleArray) = DoubleArray(9) { i -> (0..2).sumOf { a[i / 3 * 3 + it] * b[it * 3 + i % 3] } }

        /** The table that undoes [m]. */
        fun turned(m: DoubleArray): DoubleArray? {
            val (a, b, c) = Triple(m[4] * m[8] - m[5] * m[7], m[5] * m[6] - m[3] * m[8], m[3] * m[7] - m[4] * m[6])
            val whole = m[0] * a + m[1] * b + m[2] * c
            if (abs(whole) < 1e-9) return null
            return doubleArrayOf(
                a, m[2] * m[7] - m[1] * m[8], m[1] * m[5] - m[2] * m[4],
                b, m[0] * m[8] - m[2] * m[6], m[2] * m[3] - m[0] * m[5],
                c, m[1] * m[6] - m[0] * m[7], m[0] * m[4] - m[1] * m[3],
            ).also { for (i in it.indices) it[i] /= whole }
        }

        /** A light as XYZ with Y at 1: on the line of glowing things, and [tint] beside it towards green. */
        fun light(kelvin: Double, tint: Double): DoubleArray {
            fun place(k: Double): Pair<Double, Double> {
                // The usual formula for the glow of a black body (Kim and others).
                val x = if (k < 4000) {
                    -0.2661239e9 / k.pow(3) - 0.2343589e6 / k.pow(2) + 0.8776956e3 / k + 0.179910
                } else {
                    -3.0258469e9 / k.pow(3) + 2.1070379e6 / k.pow(2) + 0.2226347e3 / k + 0.240390
                }
                val y = when {
                    k < 2222 -> -1.1063814 * x.pow(3) - 1.34811020 * x.pow(2) + 2.18555832 * x - 0.20219683
                    k < 4000 -> -0.9549476 * x.pow(3) - 1.37418593 * x.pow(2) + 2.09137015 * x - 0.16748867
                    else -> 3.0817580 * x.pow(3) - 5.87338670 * x.pow(2) + 3.75112997 * x - 0.37001483
                }
                val under = -2 * x + 12 * y + 3
                return 4 * x / under to 6 * y / under
            }
            val k = kelvin.coerceIn(1700.0, 20000.0)
            val (u, v) = place(k)
            // Straight away from the line, on the side of green.
            val (u1, v1) = place(k * 1.01)
            val long = max(sqrt((u1 - u).pow(2) + (v1 - v).pow(2)), 1e-12)
            val far = tint / 100 * 0.02 / long
            val uu = u + (v1 - v) * far
            val vv = v - (u1 - u) * far
            val under = 2 * uu - 8 * vv + 4
            val x = 3 * uu / under
            val y = 2 * vv / under
            return doubleArrayOf(x / y, 1.0, (1 - x - y) / y)
        }
    }
}

/** How bright the middle of a frame is. */
internal object Bright {
    /** The mean light of a part of the picture, 0 to 1, from the plane of brightness. [box] is left, top, right, bottom. */
    fun of(y: ByteBuffer, line: Int, wide: Int, high: Int, box: DoubleArray): Double {
        var sum = 0.0
        val end = y.limit()
        for (i in 0 until SIDE) for (k in 0 until SIDE) {
            val px = ((box[0] + (box[2] - box[0]) * (k + 0.5) / SIDE) * wide).toInt().coerceIn(0, wide - 1)
            val py = ((box[1] + (box[3] - box[1]) * (i + 0.5) / SIDE) * high).toInt().coerceIn(0, high - 1)
            val at = py * line + px
            if (at < end) sum += LIGHT[y.get(at).toInt() and 255]
        }
        return sum / (SIDE * SIDE)
    }

    private const val SIDE = 32
    private val LIGHT = DoubleArray(256) { (it / 255.0).pow(2.2) }
}
