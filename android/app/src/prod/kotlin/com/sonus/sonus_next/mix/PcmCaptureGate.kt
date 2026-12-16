package com.sonus.sonus_next.mix

import android.content.Context

/**
 * Sonus 1.7 audio QA: the prod flavor's PCM capture gate. Production has
 * no capture code at all (it lives in src/qa only), so nothing here can
 * record, whatever the build is asked for.
 */
object PcmCaptureGate {
    const val COMPILED_IN = false

    @Suppress("UNUSED_PARAMETER")
    fun install(context: Context, bus: MixerBus, output: MixOutput): PcmCaptureHandle? = null
}
