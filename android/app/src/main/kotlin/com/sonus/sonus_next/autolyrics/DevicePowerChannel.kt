package com.sonus.sonus_next.autolyrics

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/**
 * Sonus 1.7 AutoLyrics AL5: `sonus/device_power`, the power conditions of
 * owner decision O6 for Dart (`PlatformDevicePowerSource`).
 *
 * Each event is `{charging, powerSave, thermalThrottled}`, sent when a
 * listener starts and whenever one of them changes. Charging is any power
 * source (AC, USB, wireless, dock); thermal throttling is Android's
 * "moderate" status or worse (Android 10+; never reported before that).
 *
 * Uses the application context only, so it needs no activity. Whether
 * reports arrive while Sonus is in the background is not verified on a
 * phone.
 */
class DevicePowerChannel(context: Context, messenger: BinaryMessenger) :
    EventChannel.StreamHandler {
    private val appContext = context.applicationContext
    private val channel = EventChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private val power = appContext.getSystemService(Context.POWER_SERVICE) as PowerManager?
    private var sink: EventChannel.EventSink? = null
    private var receiver: BroadcastReceiver? = null
    private var thermalListener: Any? = null
    private var last: Map<String, Boolean>? = null
    private var plugged = 0

    init {
        channel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_BATTERY_CHANGED)
            addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
        }
        val battery = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action == Intent.ACTION_BATTERY_CHANGED) {
                    plugged = intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)
                }
                report()
            }
        }
        receiver = battery
        // ACTION_BATTERY_CHANGED is sticky: registering returns the current
        // state at once.
        val sticky = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            appContext.registerReceiver(battery, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            appContext.registerReceiver(battery, filter)
        }
        plugged = sticky?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && power != null) {
            val listener = PowerManager.OnThermalStatusChangedListener { report() }
            power.addThermalStatusListener(appContext.mainExecutor, listener)
            thermalListener = listener
        }
        report()
    }

    override fun onCancel(arguments: Any?) {
        stop()
    }

    fun dispose() {
        stop()
        channel.setStreamHandler(null)
    }

    private fun stop() {
        receiver?.let { runCatching { appContext.unregisterReceiver(it) } }
        receiver = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            (thermalListener as? PowerManager.OnThermalStatusChangedListener)?.let {
                power?.removeThermalStatusListener(it)
            }
        }
        thermalListener = null
        sink = null
        last = null
    }

    private fun report() {
        val thermal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            power?.currentThermalStatus ?: 0
        } else {
            0
        }
        val state = DevicePowerReport.of(
            plugged = plugged,
            powerSave = power?.isPowerSaveMode ?: false,
            thermalStatus = thermal,
        )
        if (state == last) return
        last = state
        main.post { sink?.success(state) }
    }

    companion object {
        const val CHANNEL = "sonus/device_power"
    }
}

/** The event sent to Dart; pure, so it is tested on the JVM. */
object DevicePowerReport {
    /** `PowerManager.THERMAL_STATUS_MODERATE`. */
    const val THERMAL_STATUS_MODERATE = 2

    fun of(plugged: Int, powerSave: Boolean, thermalStatus: Int): Map<String, Boolean> =
        mapOf(
            "charging" to (plugged != 0),
            "powerSave" to powerSave,
            "thermalThrottled" to (thermalStatus >= THERMAL_STATUS_MODERATE),
        )
}
