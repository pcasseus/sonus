package com.sonus.sonus_next.mix

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * App Update 1.7 Audio Lab, F2-1: the debug harness's channel to the
 * mixing proof of concept (`sonus/mix_poc`).
 *
 * - `start` {sourceA, sourceB, startAMs, transitionAtMs, durationMs,
 *   startBMs, curve, bassSwap, soakMinutes} plays a scripted transition;
 * - `stop` stops it; `stats` returns the measurements; `release` frees
 *   the engine.
 *
 * The engine is created on the first `start` only, so registering the
 * channel costs nothing. Nothing in the app calls it outside the debug
 * harness; it never touches the queue, the media session, analytics or
 * the library database.
 */
class MixPocChannel(context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val appContext = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    private var engine: SonusMixEngine? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "start" -> {
                    val plan = SonusMixEngine.Plan(
                        sourceA = call.argument<String>("sourceA") ?: return result.error("args", "sourceA", null),
                        sourceB = call.argument<String>("sourceB") ?: return result.error("args", "sourceB", null),
                        startAMs = call.long("startAMs"),
                        transitionAtMs = call.long("transitionAtMs"),
                        durationMs = call.long("durationMs"),
                        startBMs = call.long("startBMs"),
                        curve = GainCurve.fromKey(call.argument<String>("curve")) ?: GainCurve.EQUAL_POWER,
                        bassSwap = call.argument<Boolean>("bassSwap") ?: false,
                        soakMinutes = (call.argument<Number>("soakMinutes") ?: 0).toInt(),
                    )
                    require(plan.durationMs in 0..60_000) { "durationMs out of range" }
                    require(plan.transitionAtMs >= plan.startAMs) { "transition before start" }
                    val e = engine ?: SonusMixEngine(appContext).also { engine = it }
                    e.start(plan)
                    result.success(null)
                }
                "stop" -> {
                    engine?.stop()
                    result.success(null)
                }
                "stats" -> result.success(engine?.stats())
                "release" -> {
                    engine?.release()
                    engine = null
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: IllegalArgumentException) {
            result.error("args", e.message, null)
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        engine?.release()
        engine = null
    }

    private fun MethodCall.long(name: String): Long = (argument<Number>(name) ?: 0).toLong()

    companion object {
        const val CHANNEL = "sonus/mix_poc"
    }
}
