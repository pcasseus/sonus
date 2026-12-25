package com.sonus.sonus_next.autolyrics

/**
 * Sonus 1.7 AutoLyrics: at most one recognition in the process at a time,
 * whoever asks for it: the app's own queue (through [AutoLyricsAsrChannel])
 * or the background worker ([AutoLyricsBackgroundWorker]). The model is
 * large, so two runs side by side would double the memory and the heat.
 *
 * The loser of a race is refused at once (`busy`), never queued: the Dart
 * queue's per-song time limit must not tick while it waits.
 *
 * Plain JVM, unit-tested.
 */
class AsrRunGate {
    enum class Owner { FOREGROUND, BACKGROUND }

    /** A held run. [release] is idempotent. */
    inner class Lease internal constructor(
        val owner: Owner,
        val songId: String?,
        internal val cancel: () -> Unit,
    ) {
        fun release() {
            synchronized(this@AsrRunGate) {
                if (holder === this) holder = null
            }
        }
    }

    private var holder: Lease? = null

    /** Null when another run holds the gate. */
    @Synchronized
    fun tryAcquire(owner: Owner, songId: String?, cancel: () -> Unit): Lease? {
        if (holder != null) return null
        return Lease(owner, songId, cancel).also { holder = it }
    }

    @get:Synchronized
    val heldBy: Owner?
        get() = holder?.owner

    /**
     * Asks the background run to stop when [shouldCancel] is true for its
     * song. True when one was asked. The cancel runs outside the lock.
     */
    fun cancelBackground(shouldCancel: (String?) -> Boolean): Boolean {
        val lease = synchronized(this) {
            holder?.takeIf { it.owner == Owner.BACKGROUND && shouldCancel(it.songId) }
        } ?: return false
        lease.cancel()
        return true
    }

    companion object {
        /** The one gate of the process. */
        val process = AsrRunGate()
    }
}
