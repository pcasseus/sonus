package com.sonus.sonus_next.mix

import android.media.AudioManager

/**
 * App Update 1.7 Audio Lab, F3-2: what the native player does when audio
 * focus changes or the output becomes noisy. Pure logic, so it is tested
 * on the host; [SonusMixPlayer] applies the actions.
 *
 * The rules follow what the app does today through just_audio and
 * audio_session, so moving engines does not change behaviour in the car
 * or with headphones:
 * - permanent loss (another music app, a navigation app taking focus for
 *   good): pause, report it, and do not resume by itself;
 * - transient loss (a call, a voice assistant): pause and resume when
 *   focus returns, unless the listener paused or played in between;
 * - "may duck" loss (a navigation prompt): lower the volume and restore it
 *   on gain; never pause;
 * - becoming noisy (headphones unplugged, Bluetooth or the car
 *   disconnected): pause, never resume by itself.
 */
class InterruptionPolicy {
    sealed class Action {
        data class Pause(val reason: String) : Action()
        object Resume : Action()
        object Duck : Action()
        object Unduck : Action()
    }

    /** Whether the engine wants to be playing (the listener's intent). */
    var playing = false
        private set

    private var resumeOnGain = false
    private var ducked = false

    /** The listener asked to play (focus was granted). */
    fun onPlay() {
        playing = true
        resumeOnGain = false
    }

    /** The listener (or Dart) paused or stopped. */
    fun onPause() {
        playing = false
        resumeOnGain = false
    }

    fun onFocusChange(change: Int): List<Action> = when (change) {
        AudioManager.AUDIOFOCUS_LOSS -> pause("focusLoss", resume = false)
        AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> pause("focusLossTransient", resume = true)
        AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK ->
            if (ducked) emptyList() else listOf(Action.Duck).also { ducked = true }
        AudioManager.AUDIOFOCUS_GAIN -> {
            val actions = ArrayList<Action>()
            if (ducked) {
                ducked = false
                actions += Action.Unduck
            }
            if (resumeOnGain && !playing) {
                resumeOnGain = false
                playing = true
                actions += Action.Resume
            }
            actions
        }
        else -> emptyList()
    }

    fun onBecomingNoisy(): List<Action> = pause("becomingNoisy", resume = false)

    private fun pause(reason: String, resume: Boolean): List<Action> {
        if (!playing) {
            // Already paused: a later gain must not start playback, except
            // when a transient loss follows another transient loss.
            if (!resume) resumeOnGain = false
            return emptyList()
        }
        playing = false
        resumeOnGain = resume
        return listOf(Action.Pause(reason))
    }
}
