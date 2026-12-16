package com.sonus.sonus_next.mix

import com.sonus.sonus_next.BuildConfig
import org.junit.Assert.assertFalse
import org.junit.Assert.fail
import org.junit.Test

/**
 * Sonus 1.7 audio QA: production can never capture PCM. The prod flavor's
 * gate is a constant no-op, its BuildConfig flag is false even when the
 * build is asked for the capture, and no capture class is compiled in.
 */
class PcmCaptureGateProdTest {
    @Test
    fun `the prod gate is off whatever the build flag`() {
        assertFalse(PcmCaptureGate.COMPILED_IN)
        assertFalse(BuildConfig.SONUS_PCM_CAPTURE)
    }

    @Test
    fun `no capture code exists in the prod flavor`() {
        for (name in listOf(
            "com.sonus.sonus_next.mix.capture.PcmCaptureController",
            "com.sonus.sonus_next.mix.capture.PcmCaptureSession",
            "com.sonus.sonus_next.mix.capture.PcmCaptureWriter",
        )) {
            try {
                Class.forName(name)
                fail("$name is in the prod flavor")
            } catch (expected: ClassNotFoundException) {
                // The class is absent, as it must be.
            }
        }
    }
}
