package com.sonus.sonus_next.mix.capture

import java.util.concurrent.atomic.AtomicLong

/**
 * Sonus 1.7 audio QA: preallocated single-producer, single-consumer rings
 * between the render thread (producer) and the capture's writer thread
 * (consumer). Neither side blocks or allocates: the producer checks
 * [free] first and the capture drops (and counts) what does not fit.
 */
internal class FloatSpscRing(val capacity: Int) {
    init {
        require(capacity > 0) { "capacity must be positive" }
    }

    private val data = FloatArray(capacity)
    private val written = AtomicLong(0)
    private val read = AtomicLong(0)

    fun available(): Int = (written.get() - read.get()).toInt()

    fun free(): Int = capacity - available()

    /** Writes [count] values; the caller has checked [free]. */
    fun write(src: FloatArray, count: Int) {
        check(count <= free()) { "ring overflow" }
        val start = written.get()
        var done = 0
        while (done < count) {
            val slot = ((start + done) % capacity).toInt()
            val run = minOf(count - done, capacity - slot)
            System.arraycopy(src, done, data, slot, run)
            done += run
        }
        written.lazySet(start + count) // publish after the data is in place
    }

    /** Reads up to [max] values into [dst]; returns how many. */
    fun read(dst: FloatArray, max: Int): Int {
        val start = read.get()
        val n = minOf(max.toLong(), written.get() - start).toInt()
        var done = 0
        while (done < n) {
            val slot = ((start + done) % capacity).toInt()
            val run = minOf(n - done, capacity - slot)
            System.arraycopy(data, slot, dst, done, run)
            done += run
        }
        read.lazySet(start + n)
        return n
    }
}

/** The same ring for fixed-length records of longs (block records). */
internal class LongSpscRing(val capacity: Int) {
    init {
        require(capacity > 0) { "capacity must be positive" }
    }

    private val data = LongArray(capacity)
    private val written = AtomicLong(0)
    private val read = AtomicLong(0)

    fun available(): Int = (written.get() - read.get()).toInt()

    fun free(): Int = capacity - available()

    fun write(src: LongArray, count: Int) {
        check(count <= free()) { "ring overflow" }
        val start = written.get()
        for (i in 0 until count) data[((start + i) % capacity).toInt()] = src[i]
        written.lazySet(start + count)
    }

    fun read(dst: LongArray, max: Int): Int {
        val start = read.get()
        val n = minOf(max.toLong(), written.get() - start).toInt()
        for (i in 0 until n) dst[i] = data[((start + i) % capacity).toInt()]
        read.lazySet(start + n)
        return n
    }
}
