package com.sonus.sonus_next.mix

import android.content.Context
import com.sonus.sonus_next.BuildConfig
import com.sonus.sonus_next.mix.capture.PcmCaptureController

/**
 * Sonus 1.7 audio QA: the qa flavor's PCM capture gate. The capture is
 * installed only when this qa build was made with the capture flag
 * (`--dart-define=SONUS_PCM_CAPTURE=true`); otherwise it is the same no-op
 * as production. Installing registers the adb-only trigger; nothing is
 * recorded until an explicit start request arrives.
 */
object PcmCaptureGate {
    val COMPILED_IN: Boolean = BuildConfig.SONUS_PCM_CAPTURE

    fun install(context: Context, bus: MixerBus, output: MixOutput): PcmCaptureHandle? =
        if (COMPILED_IN) PcmCaptureController(context, bus, output) else null
}
