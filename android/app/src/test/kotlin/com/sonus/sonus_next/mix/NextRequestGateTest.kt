package com.sonus.sonus_next.mix

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * Sonus 1.7 (Development Package 11): "next" requests around a transition.
 * The regression is back-to-back transitions: the plan for the next pair
 * arrives right after C, while the outgoing deck still fades out, and was
 * played gaplessly.
 */
class NextRequestGateTest {
    private val plan = TransitionPlanSpec(
        kind = TransitionPlanSpec.KIND_FADE,
        origin = "crossfade",
        outgoingFadeStartMs = 200_000,
        outgoingExitMs = 206_000,
        incomingEntryMs = 0,
        crossoverOffsetMs = 3_000,
        outCurve = GainCurve.EQUAL_POWER,
        inCurve = GainCurve.EQUAL_POWER,
    )

    /** The item after C is token 2; Dart's plan is 2 -> 3. */
    private fun deferredGate(): NextRequestGate<String> {
        val gate = NextRequestGate<String>()
        val decision = gate.decide("item3", plan, primaryToken = 2, state = NextRequestGate.TransitionState.CROSSED)
        assertEquals(NextRequestGate.Decision.DEFER, decision)
        return gate
    }

    @Test
    fun `a plan during the crossed fade-out is deferred, then re-armed when the outgoing deck is released`() {
        val gate = deferredGate()
        val request = gate.onOutgoingReleased(primaryToken = 2)
        assertEquals(NextRequestGate.Request("item3", plan, 2), request)
        // Re-applied through setNext with the transition gone: it arms.
        assertEquals(
            NextRequestGate.Decision.ARM,
            gate.decide(request!!.next, request.plan, 2, NextRequestGate.TransitionState.NONE),
        )
        assertNull(gate.deferred)
    }

    @Test
    fun `a deferred request is applied once only`() {
        val gate = deferredGate()
        gate.onOutgoingReleased(primaryToken = 2)
        assertNull(gate.onOutgoingReleased(primaryToken = 2))
    }

    @Test
    fun `a plan while the overlap plays before C is ignored, as before (R-14)`() {
        val gate = NextRequestGate<String>()
        assertEquals(
            NextRequestGate.Decision.IGNORE,
            gate.decide("item3", plan, 1, NextRequestGate.TransitionState.PLAYING),
        )
        assertNull(gate.deferred)
        assertNull(gate.onOutgoingReleased(primaryToken = 1))
    }

    @Test
    fun `a plan with no transition or a pending one is armed at once, as before`() {
        val gate = NextRequestGate<String>()
        assertEquals(NextRequestGate.Decision.ARM, gate.decide("item3", plan, 2, NextRequestGate.TransitionState.NONE))
        assertEquals(NextRequestGate.Decision.ARM, gate.decide("item3", plan, 2, NextRequestGate.TransitionState.PENDING))
        assertNull(gate.deferred)
    }

    @Test
    fun `without a plan the item follows gaplessly, as before, in every state but PLAYING`() {
        val gate = NextRequestGate<String>()
        for (state in listOf(
            NextRequestGate.TransitionState.NONE,
            NextRequestGate.TransitionState.PENDING,
            NextRequestGate.TransitionState.CROSSED,
        )) {
            assertEquals(NextRequestGate.Decision.GAPLESS, gate.decide("item3", null, 2, state))
            assertNull(gate.deferred)
        }
        assertEquals(NextRequestGate.Decision.GAPLESS, gate.decide(null, plan, 2, NextRequestGate.TransitionState.CROSSED))
        assertEquals(NextRequestGate.Decision.GAPLESS, gate.decide("item3", plan, null, NextRequestGate.TransitionState.CROSSED))
        assertNull(gate.deferred)
    }

    @Test
    fun `a load, stop or repeat-one change discards the deferred request`() {
        val gate = deferredGate()
        gate.discard()
        assertNull(gate.onOutgoingReleased(primaryToken = 2))
    }

    @Test
    fun `a new setNext replaces the deferred request`() {
        val gate = deferredGate()
        // Without a plan (Dart's queue changed, or a seek cancel's re-sync).
        assertEquals(NextRequestGate.Decision.GAPLESS, gate.decide("item4", null, 2, NextRequestGate.TransitionState.CROSSED))
        assertNull(gate.onOutgoingReleased(primaryToken = 2))

        // With another plan: the newer one is the one re-armed.
        val other = deferredGate()
        other.decide("item4", plan, 2, NextRequestGate.TransitionState.CROSSED)
        assertEquals("item4", other.onOutgoingReleased(primaryToken = 2)?.next)
    }

    @Test
    fun `another current item at release (Next, a load, a gapless advance) discards it`() {
        val gate = deferredGate()
        assertNull(gate.onOutgoingReleased(primaryToken = 3))
        assertNull(gate.onOutgoingReleased(primaryToken = 2))
        val noItem = deferredGate()
        assertNull(noItem.onOutgoingReleased(primaryToken = null))
    }
}
