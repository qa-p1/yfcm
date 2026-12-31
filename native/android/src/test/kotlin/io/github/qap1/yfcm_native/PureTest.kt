package io.github.qap1.yfcm_native

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TurnsTest {
    @Test
    fun `a phone at an angle keeps its way until it is clearly turned`() {
        assertEquals(0, Turns.held(50, 0))
        assertEquals(1, Turns.held(60, 0))
        assertEquals(1, Turns.held(40, 1))
        assertEquals(0, Turns.held(320, 0))
        assertEquals(3, Turns.held(290, 0))
        assertEquals(0, Turns.held(359, 3))
        assertEquals("flat on a table", 2, Turns.held(-1, 2))
    }

    @Test
    fun `photo and things on the screen stand upright`() {
        // Turned clockwise: the photo needs ROTATION_270 (3), the icons turn back by one quarter.
        assertEquals(3, Turns.target(1))
        assertEquals(1, Turns.target(3))
        assertEquals(3, Turns.things(Turns.picture(1, 0)))
        // The screen turned along (ROTATION_90 is turned the other way), so nothing is left to do.
        assertEquals(0, Turns.picture(3, 1))
        assertEquals(0, Turns.things(Turns.picture(3, 1)))
    }

    @Test
    fun `a tapped place is found on the sensor`() {
        fun near(want: Pair<Double, Double>, got: Pair<Double, Double>) {
            assertEquals(want.first, got.first, 1e-9)
            assertEquals(want.second, got.second, 1e-9)
        }
        // The usual back camera: the top of the picture is the left side of the sensor.
        near(0.1 to 0.8, Turns.onSensor(0.2, 0.1, 1, false))
        // The usual front camera, seen as in a mirror.
        near(0.9 to 0.8, Turns.onSensor(0.2, 0.1, 3, true))
        near(0.2 to 0.1, Turns.onSensor(0.2, 0.1, 0, false))
        near(0.8 to 0.9, Turns.onSensor(0.2, 0.1, 2, false))
        for (q in 0..3) near(0.5 to 0.5, Turns.onSensor(0.5, 0.5, q, true))
    }

    @Test
    fun `the horizon`() {
        assertEquals(0.0, Turns.tilt(0f, 9.8f, 0f)!!, 0.01)
        // Ten degrees clockwise: gravity pulls to the right side, which the sensor says as minus.
        val ten = Math.toRadians(10.0)
        val x = (-9.8 * Math.sin(ten)).toFloat()
        val y = (9.8 * Math.cos(ten)).toFloat()
        assertEquals(10.0, Turns.tilt(x, y, 0f)!!, 0.01)
        assertEquals("lying on its side is level too", 0.0, Turns.tilt(-9.8f, 0f, 0f)!!, 0.01)
        assertNull("flat", Turns.tilt(0f, 0.5f, 9.8f))
    }
}

class LensesTest {
    private val joined = Cam(
        "0", "back", 24.0, minZoom = 0.5, maxZoom = 20.0, raw = true, flash = true,
        parts = listOf(Part("2", 24.0), Part("3", 12.8), Part("4", 72.0)),
    )
    private val front = Cam("1", "front", 26.0, maxZoom = 8.0)

    @Test
    fun `a camera that joins its lenses serves every zoom`() {
        val l = Lenses(listOf(joined, front, Cam("5", "front", 30.0)))
        assertEquals(listOf(1.0, 0.5, 3.0, 1.0), l.all.map { it.factor })
        assertEquals(listOf("0", "3", "4", "1"), l.all.map { it.id })
        assertEquals(15.0, l.most("back"), 0.0)
        assertEquals(3.0, l.most("front"), 0.0)
        for (z in listOf(0.5, 1.0, 3.0, 12.0)) assertEquals(Choice(joined, z, 1.0), l.pick("back", z, false))
        assertTrue(l.pick("back", 1.0, false)!!.raw)
        assertFalse(l.pick("back", 2.0, false)!!.raw)
    }

    @Test
    fun `natural keeps a lens whole and leaves the rest to the engine`() {
        val l = Lenses(listOf(joined))
        assertEquals(Choice(joined, 1.0, 2.0), l.pick("back", 2.0, true))
        assertEquals(Choice(joined, 3.0, 2.0), l.pick("back", 6.0, true))
        assertEquals(Choice(joined, 0.5, 1.2), l.pick("back", 0.6, true)!!.let { it.copy(cut = Math.round(it.cut * 10) / 10.0) })
    }

    @Test
    fun `lenses that stand alone are changed by us`() {
        val main = Cam("0", "back", 26.0, maxZoom = 8.0, raw = true)
        val wide = Cam("2", "back", 15.6, maxZoom = 4.0)
        val macro = Cam("3", "back", 27.0, maxZoom = 2.0)
        val l = Lenses(listOf(main, wide, macro))
        assertEquals(listOf("0", "2"), l.all.map { it.id })
        assertEquals(Choice(wide, 1.0, 1.0), l.pick("back", 0.6, false))
        assertEquals(main, l.pick("back", 1.0, false)!!.cam)
        assertEquals("the widest there is", wide, l.pick("back", 0.3, false)!!.cam)
        assertEquals("further than it can", Choice(main, 8.0, 1.25), l.pick("back", 10.0, false))
    }

    @Test
    fun `a lens that cannot be reached is not shown`() {
        // Before Android 11 a zoom below 1 does not exist.
        val old = joined.copy(minZoom = 1.0)
        assertEquals(listOf(1.0, 3.0), Lenses(listOf(old)).all.map { it.factor })
        assertNull(Lenses(emptyList()).pick("back", 1.0, false))
        assertEquals(1.0, Lenses(emptyList()).most("back"), 0.0)
    }

    @Test
    fun `true focal lengths and known numbers`() {
        assertEquals(24.0, Lenses.focal35(6.9, 9.8, 7.35), 0.5)
        assertEquals(3.0, Lenses.snap(2.95), 0.0)
        assertEquals(0.5, Lenses.snap(0.52), 0.0)
        assertEquals(9.1, Lenses.snap(9.12), 0.001)
    }
}

class SizesTest {
    @Test
    fun `photos are large but not larger than the sensor is good for`() {
        val all = listOf(8160 to 6120, 4080 to 2296, 4000 to 3000, 4080 to 3060, 1920 to 1440)
        assertEquals(listOf(4080 to 3060, 4000 to 3000, 1920 to 1440, 8160 to 6120, 4080 to 2296), Sizes.photo(all))
        assertEquals(8160 to 6120, Sizes.photo(listOf(9000 to 6750, 8160 to 6120)).first())
    }

    @Test
    fun `as quick as the phone can and slow in the dark`() {
        val ranges = listOf(15 to 15, 7 to 30, 15 to 30, 30 to 30, 30 to 60, 60 to 60)
        assertEquals(15 to 30, Sizes.rate(ranges, false))
        assertEquals(30 to 60, Sizes.rate(ranges, true))
        assertEquals("60 alone would be black at night", 30 to 30, Sizes.rate(listOf(30 to 30, 60 to 60), true))
        assertNull(Sizes.rate(listOf(24 to 24), true))
    }

    @Test
    fun `how the feed was mixed`() {
        assertEquals("nothing is said", Mixed(0, true), Mixed.of(0))
        assertEquals("JFIF", Mixed(0, true), Mixed.of(146931712))
        assertEquals("BT.709, television", Mixed(1, false), Mixed.of(281083904))
        assertEquals("BT.2020, all steps", Mixed(2, true), Mixed.of((6 shl 16) or (1 shl 27)))
    }

    @Test
    fun `looking somewhere else is noticed and a shaking hand is not`() {
        val w = Wander()
        w.start()
        var at = 1_000_000L
        repeat(500) { i ->
            at += 10_000_000
            assertFalse(w.turned(if (i % 2 == 0) 0.5f else -0.5f, 0f, 3f, at))
        }
        var far = false
        repeat(60) {
            at += 10_000_000
            far = far || w.turned(0f, 1f, 0f, at)
        }
        assertTrue(far)
    }

    @Test
    fun aShakeTurnsAroundTwiceAndABumpDoesNot() {
        val s = Shakes()
        // One bump that swings back.
        assertNull(s.push(0f, 25f, 0f, 1_000_000_000L))
        assertNull(s.push(0f, -14f, 0f, 1_060_000_000L))
        // Long afterwards, a hand that goes on.
        assertNull(s.push(20f, 0f, 0f, 9_000_000_000L))
        assertNull(s.push(-20f, 0f, 0f, 9_120_000_000L))
        val much = s.push(21f, 0f, 0f, 9_240_000_000L)
        assertNotNull(much)
        assertTrue(much!! in 0.3..1.0)
        // Walking is not strong enough.
        assertNull(s.push(3f, -4f, 0f, 9_300_000_000L))
    }

    @Test
    fun longLightTakesMoreTimeAndLessGain() {
        val isos = 50..3200
        val times = 10_000L..1_000_000_000L
        // In the dark all of the time is used, and the gain goes down as much.
        assertEquals(200 to 500_000_000L, Share.light(2500, 40_000_000L, 500_000_000L, isos, times))
        // In the sun the gain is as low as it goes, and the time is what the light allows.
        assertEquals(50 to 2_000_000L, Share.light(100, 1_000_000L, 500_000_000L, isos, times))
        // Longer than the sensor can.
        assertEquals(100 to 1_000_000_000L, Share.light(1000, 100_000_000L, 4_000_000_000L, isos, times))
    }
}
