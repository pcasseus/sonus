package com.sonus.sonus_next.mix

import android.media.AudioManager
import com.sonus.sonus_next.mix.InterruptionPolicy.Action
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** F3-2: focus and noisy rules (car, calls, navigation prompts, headphones). */
class InterruptionPolicyTest {
    private val gain = AudioManager.AUDIOFOCUS_GAIN
    private val loss = AudioManager.AUDIOFOCUS_LOSS
    private val transient = AudioManager.AUDIOFOCUS_LOSS_TRANSIENT
    private val duck = AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK

    private fun playing() = InterruptionPolicy().also { it.onPlay() }

    @Test
    fun `a call pauses and playback resumes when it ends`() {
        val p = playing()
        assertEquals(listOf(Action.Pause("focusLossTransient")), p.onFocusChange(transient))
        assertFalse(p.playing)
        assertEquals(listOf(Action.Resume), p.onFocusChange(gain))
        assertTrue(p.playing)
    }

    @Test
    fun `pausing during a call cancels the resume`() {
        val p = playing()
        p.onFocusChange(transient)
        p.onPause()
        assertEquals(emptyList<Action>(), p.onFocusChange(gain))
        assertFalse(p.playing)
    }

    @Test
    fun `another music app takes focus for good and nothing resumes`() {
        val p = playing()
        assertEquals(listOf(Action.Pause("focusLoss")), p.onFocusChange(loss))
        assertEquals(emptyList<Action>(), p.onFocusChange(gain))
    }

    @Test
    fun `a permanent loss during a call cancels the resume`() {
        val p = playing()
        p.onFocusChange(transient)
        p.onFocusChange(loss)
        assertEquals(emptyList<Action>(), p.onFocusChange(gain))
    }

    @Test
    fun `a navigation prompt ducks without pausing and restores`() {
        val p = playing()
        assertEquals(listOf(Action.Duck), p.onFocusChange(duck))
        assertTrue(p.playing)
        assertEquals(emptyList<Action>(), p.onFocusChange(duck))
        assertEquals(listOf(Action.Unduck), p.onFocusChange(gain))
    }

    @Test
    fun `unplugging headphones or the car disconnecting pauses for good`() {
        val p = playing()
        assertEquals(listOf(Action.Pause("becomingNoisy")), p.onBecomingNoisy())
        assertEquals(emptyList<Action>(), p.onFocusChange(gain))
        assertFalse(p.playing)
    }

    @Test
    fun `interruptions while paused do nothing`() {
        val p = InterruptionPolicy()
        assertEquals(emptyList<Action>(), p.onFocusChange(transient))
        assertEquals(emptyList<Action>(), p.onBecomingNoisy())
        assertEquals(emptyList<Action>(), p.onFocusChange(gain))
        assertFalse(p.playing)
    }

    @Test
    fun `a duck during a call is undone with the resume`() {
        val p = playing()
        p.onFocusChange(transient)
        p.onFocusChange(duck)
        assertEquals(listOf(Action.Unduck, Action.Resume), p.onFocusChange(gain))
    }
}
