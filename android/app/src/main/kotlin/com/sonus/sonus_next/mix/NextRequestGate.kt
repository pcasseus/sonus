package com.sonus.sonus_next.mix

/**
 * Sonus 1.7 (Development Package 11): what [SonusMixPlayer.setNext] does
 * with a "next" request, as pure logic (no Android types, so the JVM tests
 * cover it).
 *
 * Dart sends the plan for the next pair right after C (R-14). At that point
 * the crossed transition's outgoing deck is still fading out, and it is the
 * only free deck, so the overlap cannot be armed yet. The item then follows
 * gaplessly (the safe fallback), and the request is held back. When the
 * outgoing deck is released, the held request is applied again through
 * `setNext`, but only if nothing replaced it in the meantime and the same item
 * is still current. Before this, every second transition in continuous
 * playback was played gaplessly.
 */
class NextRequestGate<I : Any> {
    /** The player's transition, as far as "next" is concerned. */
    enum class TransitionState {
        /** No transition. */
        NONE,

        /** A plan is held or armed but its overlap is not scheduled: it may be replaced. */
        PENDING,

        /** The overlap is scheduled and before C: frozen (R-14). */
        PLAYING,

        /** After C, while the outgoing deck still fades out. */
        CROSSED,
    }

    enum class Decision {
        /** Frozen (R-14): nothing changes; Dart re-sends after C. */
        IGNORE,

        /** The other deck plays the item as an overlap. */
        ARM,

        /** Gapless for now; the request is held until the outgoing deck is released. */
        DEFER,

        /** The item follows gaplessly on the primary deck (or nothing follows). */
        GAPLESS,
    }

    /** A held request: [next] with [plan], made while [primaryToken] was current. */
    data class Request<I : Any>(val next: I, val plan: TransitionPlanSpec, val primaryToken: Int)

    /** The held request, if any. */
    var deferred: Request<I>? = null
        private set

    /** Decides a `setNext`; any new request replaces the held one. */
    fun decide(next: I?, plan: TransitionPlanSpec?, primaryToken: Int?, state: TransitionState): Decision {
        deferred = null
        if (state == TransitionState.PLAYING) return Decision.IGNORE
        if (next == null || plan == null || primaryToken == null) return Decision.GAPLESS
        if (state == TransitionState.CROSSED) {
            deferred = Request(next, plan, primaryToken)
            return Decision.DEFER
        }
        return Decision.ARM
    }

    /**
     * The outgoing deck was released: the held request to apply again, or
     * null when there is none or another item is current now.
     */
    fun onOutgoingReleased(primaryToken: Int?): Request<I>? {
        val request = deferred ?: return null
        deferred = null
        return request.takeIf { it.primaryToken == primaryToken }
    }

    /** A load, stop, repeat-one change or release: the held request is stale. */
    fun discard() {
        deferred = null
    }
}
