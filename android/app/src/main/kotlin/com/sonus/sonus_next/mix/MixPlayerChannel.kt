package com.sonus.sonus_next.mix

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * App Update 1.7 Audio Lab, F3-1: the channels between Dart's
 * `MethodChannelMixDeckPlatform` and [SonusMixPlayer]:
 * `sonus/mix_player` (commands) and `sonus/mix_player/events`.
 *
 * The player is created on the first command, so registering the channels
 * costs nothing while the app uses its default engine (just_audio). Like
 * the decode channel it is left registered when the activity goes away: a
 * playback session outlives the activity.
 */
class MixPlayerChannel(context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val appContext = context.applicationContext
    private val methods = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    private val events = EventChannel(messenger, EVENTS).also { it.setStreamHandler(this) }
    private var sink: EventChannel.EventSink? = null
    private var player: SonusMixPlayer? = null

    private fun player(): SonusMixPlayer =
        player ?: SonusMixPlayer(appContext) { event -> sink?.success(event) }.also { player = it }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "load" -> {
                    val current = item(call.argument<Map<String, Any?>>("current"))
                        ?: return result.error("args", "current", null)
                    player().load(
                        current = current,
                        next = item(call.argument<Map<String, Any?>>("next")),
                        positionMs = (call.argument<Number>("positionMs") ?: 0).toLong(),
                        playWhenReady = call.argument<Boolean>("playWhenReady") ?: false,
                    ) { result.success(null) }
                }
                "setNext" -> {
                    val next = item(call.argument<Map<String, Any?>>("next"))
                    // Sonus 1.7: a plan only ever comes with an item.
                    val plan = next?.let { TransitionPlanSpec.fromMap(call.argument<Map<String, Any?>>("plan")) }
                    player().setNext(next, plan)
                    result.success(null)
                }
                "promoteIncoming" -> result.success(player?.promoteIncoming())
                "setItemGain" -> ok(result) {
                    val token = call.argument<Number>("token")?.toInt() ?: throw IllegalArgumentException("token")
                    val gain = call.argument<Number>("gainDb")?.toDouble() ?: throw IllegalArgumentException("gainDb")
                    player().setItemGain(token, gain)
                }
                "setEq" -> ok(result) {
                    player().setEq(
                        call.argument<Number>("lowDb")?.toDouble() ?: 0.0,
                        call.argument<Number>("midDb")?.toDouble() ?: 0.0,
                        call.argument<Number>("highDb")?.toDouble() ?: 0.0,
                    )
                }
                "play" -> ok(result) { player().play() }
                "pause" -> ok(result) { player?.pause() }
                "seek" -> ok(result) { player().seek((call.argument<Number>("positionMs") ?: 0).toLong()) }
                "setRepeatOne" -> ok(result) { player().setRepeatOne(call.argument<Boolean>("enabled") ?: false) }
                "stop" -> ok(result) { player?.stop() }
                "dispose" -> ok(result) {
                    player?.release()
                    player = null
                }
                else -> result.notImplemented()
            }
        } catch (e: IllegalArgumentException) {
            result.error("args", e.message, null)
        } catch (e: IllegalStateException) {
            result.error("state", e.message, null)
        }
    }

    private inline fun ok(result: MethodChannel.Result, action: () -> Unit) {
        action()
        result.success(null)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    fun dispose() {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        player?.release()
        player = null
    }

    companion object {
        const val CHANNEL = "sonus/mix_player"
        const val EVENTS = "sonus/mix_player/events"

        internal fun item(raw: Map<String, Any?>?): SonusMixPlayer.Item? {
            if (raw == null) return null
            val token = (raw["token"] as? Number)?.toInt() ?: throw IllegalArgumentException("token")
            val source = raw["source"] as? String ?: throw IllegalArgumentException("source")
            require(source.isNotEmpty()) { "source" }
            val gain = (raw["gainDb"] as? Number)?.toDouble()
            require(gain == null || (gain.isFinite() && gain in -24.0..12.0)) { "gainDb" }
            val window = PlaybackWindowSpec.fromMap(raw["window"] as? Map<*, *>)
            return SonusMixPlayer.Item(token, source, gain, window)
        }
    }
}
