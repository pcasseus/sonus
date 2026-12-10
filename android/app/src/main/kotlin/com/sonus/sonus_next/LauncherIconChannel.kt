package com.sonus.sonus_next

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Switches the launcher icon between the theme variants (App Update 1.5).
 *
 * Each variant is an activity alias of MainActivity in the manifest,
 * `LauncherIcon_<variant>`, with its own adaptive icon; exactly one is the
 * app's launcher entry. `default` is the Sonus icon and the manifest's
 * enabled alias, so a fresh install and a reset show it. MainActivity
 * itself stays exported and unchanged, so direct launches, the playback
 * notification and Android Auto open it as before.
 *
 * Switching only changes which alias is enabled, with DONT_KILL_APP; the
 * package, signing and data are untouched. The state is the package
 * manager's own, so it survives restarts and reboots.
 */
class LauncherIconChannel(context: Context, messenger: BinaryMessenger) {
    private val app = context.applicationContext

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "enabled" -> result.success(enabled())
                    "apply" -> {
                        val variant = call.argument<String>("variant")
                        if (variant == null || variant !in VARIANTS) {
                            result.error("UNKNOWN_VARIANT", "Unknown icon variant.", null)
                        } else {
                            result.success(apply(variant))
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("LAUNCHER_ICON_FAILED", "The launcher icon could not be changed.", null)
            }
        }
    }

    private fun component(variant: String) =
        ComponentName(app.packageName, "$CLASS_PREFIX$variant")

    private fun isEnabled(variant: String): Boolean =
        when (app.packageManager.getComponentEnabledSetting(component(variant))) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> variant == DEFAULT
            else -> false
        }

    private fun enabled(): List<String> = VARIANTS.filter(::isEnabled)

    /**
     * Makes [variant] the only launcher entry. Nothing is written when it
     * already is. The new entry is turned on before the old one is turned
     * off, so the app always has a launcher entry; on Android 13 and later
     * both happen in one change, so the launcher refreshes once.
     */
    private fun apply(variant: String): Boolean {
        val current = enabled()
        if (current == listOf(variant)) return false

        // The default alias is on by the manifest: its "on" is the default
        // state and its "off" is explicit; the themed aliases the reverse.
        fun on(v: String) = if (v == DEFAULT) {
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        } else {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        }
        fun off(v: String) = if (v == DEFAULT) {
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        } else {
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        }

        val changes = buildList {
            add(variant to on(variant))
            for (other in current) {
                if (other != variant) add(other to off(other))
            }
        }
        val manager = app.packageManager

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            manager.setComponentEnabledSettings(
                changes.map { (v, state) ->
                    PackageManager.ComponentEnabledSetting(
                        component(v),
                        state,
                        PackageManager.DONT_KILL_APP
                    )
                }
            )
        } else {
            for ((v, state) in changes) {
                manager.setComponentEnabledSetting(
                    component(v),
                    state,
                    PackageManager.DONT_KILL_APP
                )
            }
        }
        return true
    }

    companion object {
        const val CHANNEL = "com.sonus.sonus_next/launcher_icon"

        /** The aliases' class names: the namespace, not the QA app ID. */
        const val CLASS_PREFIX = "com.sonus.sonus_next.LauncherIcon_"

        const val DEFAULT = "default"

        /** Every variant; the manifest declares an alias for each. */
        val VARIANTS = listOf(
            DEFAULT,
            "kickflip",
            "after_hours",
            "y2k_replay",
            "neon_mixtape",
            "haze_2017",
            "monochrome",
            "daylight",
            "evergreen",
            "sonus_signal",
            "newsprint_night",
            "voltage",
            "dusk",
            "tape_deck"
        )
    }
}
