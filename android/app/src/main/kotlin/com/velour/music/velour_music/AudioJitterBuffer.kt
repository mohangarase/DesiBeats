package com.velour.music.velour_music

import java.util.TreeMap

/**
 * Reorder, jitter-depth, and packet-loss-concealment buffer for UDP receiver audio.
 */
class AudioJitterBuffer(
    private val maxQueuePackets: Int = 64
) {
    private val queue = TreeMap<Long, AudioSyncPacketCodec.DecodedAudioPacket>()
    private var currentGeneration: Int = -1
    private var nextExpectedSeq: Long = -1L
    private var lastTailPcm: ShortArray? = null
    private var gapWaitCount: Int = 0

    var receivedPackets: Long = 0L
        private set
    var lostPackets: Long = 0L
        private set
    var lateDroppedPackets: Long = 0L
        private set

    @Synchronized
    fun resetForGeneration(generation: Int) {
        queue.clear()
        currentGeneration = generation
        nextExpectedSeq = -1L
        lastTailPcm = null
        gapWaitCount = 0
    }

    @Synchronized
    fun resetAll() {
        queue.clear()
        currentGeneration = -1
        nextExpectedSeq = -1L
        lastTailPcm = null
        gapWaitCount = 0
        receivedPackets = 0L
        lostPackets = 0L
        lateDroppedPackets = 0L
    }

    @Synchronized
    fun offer(packet: AudioSyncPacketCodec.DecodedAudioPacket) {
        if (currentGeneration >= 0 && packet.generation < currentGeneration) {
            return
        }
        if (packet.generation > currentGeneration) {
            resetForGeneration(packet.generation)
        }
        if (nextExpectedSeq >= 0L && packet.sequence < nextExpectedSeq) {
            lateDroppedPackets++
            return
        }
        if (!queue.containsKey(packet.sequence)) {
            queue[packet.sequence] = packet
            receivedPackets++
        }
        while (queue.size > maxQueuePackets) {
            val droppedKey = queue.firstKey()
            queue.remove(droppedKey)
            if (droppedKey >= nextExpectedSeq) {
                nextExpectedSeq = droppedKey + 1L
                lostPackets++
            }
        }
    }

    @Synchronized
    fun queuedPacketCount(): Int = queue.size

    @Synchronized
    fun packetLossPercent(): Double {
        val total = receivedPackets + lostPackets
        if (total <= 0L) return 0.0
        return (lostPackets.toDouble() / total.toDouble()) * 100.0
    }

    /**
     * Pops the next in-order decoded packet, or synthesizes a smooth attenuated
     * concealment frame if a gap was skipped by bounded jitter tolerance.
     */
    @Synchronized
    fun pollNextOrConceal(minBufferedPackets: Int): PollResult? {
        if (queue.isEmpty()) return null
        if (nextExpectedSeq < 0L) {
            if (queue.size < minBufferedPackets) return null
            val firstKey = queue.firstKey()
            val pkt = queue.remove(firstKey) ?: return null
            nextExpectedSeq = firstKey + 1L
            lastTailPcm = pkt.pcmInterleaved
            return PollResult(packet = pkt, concealed = false)
        }

        val exact = queue.remove(nextExpectedSeq)
        if (exact != null) {
            gapWaitCount = 0
            nextExpectedSeq++
            lastTailPcm = exact.pcmInterleaved
            return PollResult(packet = exact, concealed = false)
        }

        val earliest = queue.firstKey()
        val gap = earliest - nextExpectedSeq
        // Wait up to 3 polls (~12ms) for slightly out-of-order packets before concealing
        if (gap in 1..2 && queue.size < minBufferedPackets && gapWaitCount < 3) {
            gapWaitCount++
            return null
        }
        gapWaitCount = 0

        // Packet missing or stalled too long: emit smooth fade concealment for 1 slot
        val ref = queue[earliest] ?: return null
        lostPackets++
        nextExpectedSeq++
        val concealedPcm = ShortArray(ref.frameCount * 2)
        val prev = lastTailPcm
        if (prev != null && prev.size == concealedPcm.size) {
            for (i in 0 until ref.frameCount) {
                val decay = 1.0f - (i.toFloat() / ref.frameCount.toFloat()) * 0.7f
                concealedPcm[i * 2] = (prev[i * 2] * decay).toInt().coerceIn(-32768, 32767).toShort()
                concealedPcm[i * 2 + 1] =
                    (prev[i * 2 + 1] * decay).toInt().coerceIn(-32768, 32767).toShort()
            }
            lastTailPcm = concealedPcm
        }
        return PollResult(
            packet = AudioSyncPacketCodec.DecodedAudioPacket(
                sessionHash = ref.sessionHash,
                sequence = nextExpectedSeq - 1L,
                generation = ref.generation,
                positionMs = ref.positionMs,
                hostTimestampUs = ref.hostTimestampUs,
                sampleRate = ref.sampleRate,
                frameCount = ref.frameCount,
                pcmInterleaved = concealedPcm
            ),
            concealed = true
        )
    }

    data class PollResult(
        val packet: AudioSyncPacketCodec.DecodedAudioPacket,
        val concealed: Boolean
    )
}
