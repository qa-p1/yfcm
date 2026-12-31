package io.github.qap1.yfcm_native

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min

/** A lens behind a camera that changes its lens by itself. */
internal data class Part(val id: String, val focal35: Double)

/** A camera that the system lets us open, and what it can do. */
internal data class Cam(
    val id: String,
    val side: String,
    val focal35: Double,
    val minZoom: Double = 1.0,
    val maxZoom: Double = 1.0,
    val parts: List<Part> = emptyList(),
    val flash: Boolean = false,
    val focus: Boolean = false,
    val raw: Boolean = false,
)

/** A lens as Dart hears of it, and how it is reached: a camera and its zoom. */
internal data class Seen(val id: String, val cam: Cam, val ratio: Double, val factor: Double, val focal35: Double)

/** What to open for a wanted zoom. [cut] is left to the engine. */
internal data class Choice(val cam: Cam, val ratio: Double, val cut: Double) {
    /** RAW is what one lens saw. With another zoom nobody knows which lens it was. */
    val raw get() = cam.raw && abs(ratio - 1) < 0.001
}

/** Which lenses there are and which camera serves a zoom. It only computes, so that it can be tested. */
internal class Lenses(private val cams: List<Cam>) {
    /** All lenses of all sides, the usual one of each side first. */
    val all: List<Seen> = SIDES.flatMap { seen(it) }

    private fun of(side: String) = cams.filter { it.side == side }

    /** The first camera of a side is the one that the system itself uses. */
    fun usual(side: String): Cam? = of(side).firstOrNull()

    private fun seen(side: String): List<Seen> {
        val first = usual(side) ?: return emptyList()
        val out = mutableListOf(Seen(first.id, first, 1.0, 1.0, first.focal35))
        // The other cameras of the front are only other cuts of the same one.
        if (side == FRONT) return out
        fun add(id: String, cam: Cam, focal: Double, own: Boolean) {
            val f = snap(focal / first.focal35)
            if (out.any { abs(ln(it.factor / f)) < 0.12 }) return
            if (own) {
                out += Seen(id, cam, 1.0, f, focal)
            } else if (f >= cam.minZoom * 0.95 && f <= cam.maxZoom) {
                out += Seen(id, cam, max(f, cam.minZoom), f, focal)
            }
        }
        for (c in of(side).drop(1)) add(c.id, c, c.focal35, true)
        for (p in first.parts) add(p.id, first, p.focal35, false)
        return out
    }

    /** The most that a side zooms. More than that shows only its pixels. */
    fun most(side: String): Double {
        val first = usual(side) ?: return 1.0
        val far = all.filter { it.cam.side == side }.maxOf { if (it.cam == first) first.maxZoom else it.factor * it.cam.maxZoom }
        return far.coerceIn(1.0, if (side == FRONT) 3.0 else 15.0)
    }

    /**
     * The camera for [zoom], which is seen from the usual lens. With [fixed] one lens keeps its whole picture and the
     * engine cuts the rest out of it.
     */
    fun pick(side: String, zoom: Double, fixed: Boolean): Choice? {
        val here = all.filter { it.cam.side == side }.sortedBy { it.factor }
        val first = usual(side) ?: return null
        val near = here.lastOrNull { it.factor <= zoom * 1.001 } ?: here.first()
        if (fixed) return Choice(near.cam, near.ratio, max(1.0, zoom / near.factor))
        // A camera that joins its lenses changes them without a stop. Else the nearest lens that sees enough is best.
        val joined = first.parts.isNotEmpty() && zoom >= first.minZoom * 0.999
        val cam = if (joined) first else near.cam
        val own = zoom / if (cam == first) 1.0 else near.factor
        val ratio = min(max(own, cam.minZoom), cam.maxZoom)
        return Choice(cam, ratio, max(1.0, own / ratio))
    }

    companion object {
        const val BACK = "back"
        const val FRONT = "front"
        const val OUTSIDE = "outside"
        private val SIDES = listOf(BACK, FRONT, OUTSIDE)

        /** The numbers that people know from the camera of their phone. */
        private val KNOWN = listOf(0.5, 0.6, 0.7, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 5.0, 6.0, 7.0, 8.0, 10.0)

        fun snap(f: Double): Double {
            val near = KNOWN.minBy { abs(ln(f / it)) }
            return if (abs(ln(f / near)) < 0.08) near else Math.round(f * 10) / 10.0
        }

        /** The focal length on 35 mm film, whose picture is 43.27 mm from corner to corner. Sizes in millimetres. */
        fun focal35(focal: Double, wide: Double, high: Double): Double = focal * 43.27 / max(hypot(wide, high), 0.1)
    }
}

/** Sizes and speeds of a feed. */
internal object Sizes {
    /**
     * Sizes for photos, the best first: four to three, and the largest up to 17 megapixels. Larger ones have no more
     * detail in most phones, but take long and do not merge well in the dark. With [want] megapixels that size is first.
     */
    fun photo(sizes: List<Pair<Int, Int>>, want: Int = 0): List<Pair<Int, Int>> =
        sizes.sortedWith(
            compareBy(
                { if (want > 0 && fourThirds(it) && large(it) == want) 0 else 1 },
                { (w, h) -> if (abs(max(w, h).toDouble() / min(w, h) - 4.0 / 3) < 0.02) 0 else 1 },
                { (w, h) -> if (w.toLong() * h <= 17_000_000L) 0 else 1 },
                { (w, h) -> (w.toLong() * h).let { if (it <= 17_000_000L) -it else it } },
            ),
        )

    private fun large(s: Pair<Int, Int>): Int = (s.first.toLong() * s.second / 1_000_000).toInt()
    private fun fourThirds(s: Pair<Int, Int>) =
        abs(max(s.first, s.second).toDouble() / max(1, min(s.first, s.second)) - 4.0 / 3) < 0.02

    /** The sizes that a person can choose between, the smallest first. */
    fun megapixels(sizes: List<Pair<Int, Int>>): List<Int> =
        sizes.filter(::fourThirds).map(::large).filter { it >= 5 }.distinct().sorted()

    /**
     * How many pictures a second to ask for: 60 when the phone is [quick] enough and 30 else, and as slow as 15 when it is
     * dark. Null leaves it to the phone.
     */
    fun rate(ranges: List<Pair<Int, Int>>, quick: Boolean): Pair<Int, Int>? {
        fun best(most: Int) = ranges.filter { it.second == most }.minByOrNull { abs(it.first - 15) }
        return (if (quick) best(60)?.takeIf { it.first <= 30 } else null) ?: best(30)
    }
}

/** How the feed was mixed from red, green and blue. The numbers of [matrix] are those of `yfcm.h`. */
internal data class Mixed(val matrix: Int, val full: Boolean) {
    companion object {
        private const val STANDARD = 63 shl 16
        private const val RANGE = 7 shl 27

        /** From the numbers of `android.hardware.DataSpace`. What is not said is as in a JPEG: BT.601, all steps. */
        fun of(space: Int): Mixed {
            val matrix = when ((space and STANDARD) shr 16) {
                1 -> 1 // BT.709
                6, 7 -> 2 // BT.2020
                else -> 0
            }
            return Mixed(matrix, (space and RANGE) shr 27 != 2)
        }
    }
}

/** Notices that the phone was turned to something else since a place was tapped. */
internal class Wander(private val far: Double = 0.45) {
    private var last = 0L
    private var x = 0.0
    private var y = 0.0
    private var z = 0.0

    fun start() {
        last = 0
        x = 0.0
        y = 0.0
        z = 0.0
    }

    /** Takes how fast the phone turns (radians in a second) at a time in nanoseconds. True when it went too far. */
    fun turned(dx: Float, dy: Float, dz: Float, at: Long): Boolean {
        val step = if (last == 0L) 0.0 else min((at - last) / 1e9, 0.1)
        last = at
        x += dx * step
        y += dy * step
        z += dz * step
        // Around the line of sight the place stays in the picture.
        return hypot(x, y) > far
    }
}
