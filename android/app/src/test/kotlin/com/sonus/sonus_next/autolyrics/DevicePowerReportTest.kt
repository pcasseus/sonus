package com.sonus.sonus_next.autolyrics

import org.junit.Assert.assertEquals
import org.junit.Test

class DevicePowerReportTest {
    @Test
    fun anyPowerSourceIsCharging() {
        // BatteryManager: 0 unplugged, 1 AC, 2 USB, 4 wireless, 8 dock.
        assertEquals(false, DevicePowerReport.of(0, false, 0)["charging"])
        for (plugged in listOf(1, 2, 4, 8)) {
            assertEquals(true, DevicePowerReport.of(plugged, false, 0)["charging"])
        }
    }

    @Test
    fun moderateThermalStatusOrWorseIsThrottled() {
        // PowerManager: 0 none, 1 light, 2 moderate, 3 severe ... 6 shutdown.
        assertEquals(false, DevicePowerReport.of(1, false, 0)["thermalThrottled"])
        assertEquals(false, DevicePowerReport.of(1, false, 1)["thermalThrottled"])
        for (status in 2..6) {
            assertEquals(true, DevicePowerReport.of(1, false, status)["thermalThrottled"])
        }
    }

    @Test
    fun powerSaveIsPassedThroughWithEveryKey() {
        val report = DevicePowerReport.of(1, true, 0)
        assertEquals(setOf("charging", "powerSave", "thermalThrottled"), report.keys)
        assertEquals(true, report["powerSave"])
    }
}
