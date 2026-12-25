package com.sonus.sonus_next.autolyrics

import androidx.work.NetworkType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The work request itself: constraints, no network, never expedited. */
class AutoLyricsBackgroundSchedulerTest {
    @Test
    fun requiresChargingNeverTheNetworkAndIsNotExpedited() {
        val spec = AutoLyricsBackgroundScheduler.request(120_000L).workSpec
        assertTrue(spec.constraints.requiresCharging())
        assertTrue(spec.constraints.requiresBatteryNotLow())
        assertTrue(spec.constraints.requiresStorageNotLow())
        assertEquals(NetworkType.NOT_REQUIRED, spec.constraints.requiredNetworkType)
        assertFalse(spec.expedited)
        assertEquals(120_000L, spec.initialDelay)
        assertEquals(AutoLyricsBackgroundWorker::class.java.name, spec.workerClassName)
    }

    @Test
    fun aNegativeDelayStartsAtOnce() {
        assertEquals(0L, AutoLyricsBackgroundScheduler.request(-5L).workSpec.initialDelay)
    }
}
