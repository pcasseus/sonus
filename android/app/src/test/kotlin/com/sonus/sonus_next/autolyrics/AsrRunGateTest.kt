package com.sonus.sonus_next.autolyrics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AsrRunGateTest {
    @Test
    fun oneRunAtATime() {
        val gate = AsrRunGate()
        val first = gate.tryAcquire(AsrRunGate.Owner.BACKGROUND, "a") {}
        assertNotNull(first)
        assertEquals(AsrRunGate.Owner.BACKGROUND, gate.heldBy)
        assertNull(gate.tryAcquire(AsrRunGate.Owner.FOREGROUND, null) {})
        first!!.release()
        assertNull(gate.heldBy)
        assertNotNull(gate.tryAcquire(AsrRunGate.Owner.FOREGROUND, null) {})
    }

    @Test
    fun anOldLeaseNeverReleasesANewerRun() {
        val gate = AsrRunGate()
        val old = gate.tryAcquire(AsrRunGate.Owner.FOREGROUND, null) {}!!
        old.release()
        gate.tryAcquire(AsrRunGate.Owner.BACKGROUND, "b") {}!!
        old.release()
        assertEquals(AsrRunGate.Owner.BACKGROUND, gate.heldBy)
    }

    @Test
    fun cancelsOnlyTheMatchingBackgroundRun() {
        val gate = AsrRunGate()
        var cancelled = 0
        gate.tryAcquire(AsrRunGate.Owner.BACKGROUND, "a") { cancelled++ }!!
        assertFalse(gate.cancelBackground { it == "b" })
        assertTrue(gate.cancelBackground { it == "a" })
        assertEquals(1, cancelled)

        val foreground = AsrRunGate()
        var stopped = false
        foreground.tryAcquire(AsrRunGate.Owner.FOREGROUND, null) { stopped = true }!!
        // The app's own run is never stopped by background bookkeeping.
        assertFalse(foreground.cancelBackground { true })
        assertFalse(stopped)
    }
}
