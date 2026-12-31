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
    fun pollNextOrConceal(
        minBufferedPackets: Int,
        allowConcealment: Boolean = true,
        hasAudioCushion: Boolean = !allowConcealment
    ): PollResult? {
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
        // If C++ ring buffer already has >=20ms audio cushion, wait patiently for late Wi-Fi packets before concealing
        if (hasAudioCushion && gap in 1..6 && queue.size < maxQueuePackets - 4) {
            return null
        }
        // Otherwise wait up to 4 polls (~16ms) for slightly out-of-order packets
        if (gap in 1..4 && queue.size < minBufferedPackets && gapWaitCount < 4) {
            gapWaitCount++
            return null
        }
        gapWaitCount = 0

        // During startup prefill (AAudio still paused & !allowConcealment), advance cleanly to next real packet
        if (!allowConcealment) {
            lostPackets += gap.coerceAtLeast(1L)
            val pkt = queue.remove(earliest) ?: return null
            nextExpectedSeq = earliest + 1L
            lastTailPcm = pkt.pcmInterleaved
            return PollResult(packet = pkt, concealed = false)
        }

        // Packet missing or stalled too long: bridge forward cleanly between prev tail and next packet head
        val ref = queue[earliest] ?: return null
        lostPackets++
        nextExpectedSeq++
        val frames = ref.frameCount
        val concealedPcm = ShortArray(frames * 2)
        val prev = lastTailPcm
        val next = ref.pcmInterleaved
        if (prev != null && prev.size >= 4 && next.size >= 4) {
            val prevFrames = prev.size / 2
            val bridgeCount = minOf(48, frames)
            val prevLastL = prev[(prevFrames - 1) * 2].toFloat()
            val prevLastR = prev[(prevFrames - 1) * 2 + 1].toFloat()
            val nextFirstL = next[0].toFloat()
            val nextFirstR = next[1].toFloat()

            for (i in 0 until frames) {
                val srcIdx = i % prevFrames
                val env = 1.0f - (i.toFloat() / frames.toFloat()) * 0.35f
                var sampleL = prev[srcIdx * 2] * env
                var sampleR = prev[srcIdx * 2 + 1] * env
                if (i < bridgeCount) {
                    val alpha = i.toFloat() / bridgeCount.toFloat()
                    sampleL = prevLastL * (1.0f - alpha) + sampleL * alpha
                    sampleR = prevLastR * (1.0f - alpha) + sampleR * alpha
                }
                if (i >= frames - bridgeCount) {
                    val beta = (i - (frames - bridgeCount) + 1).toFloat() / bridgeCount.toFloat()
                    sampleL = sampleL * (1.0f - beta) + nextFirstL * beta
                    sampleR = sampleR * (1.0f - beta) + nextFirstR * beta
                }
                concealedPcm[i * 2] = sampleL.toInt().coerceIn(-32768, 32767).toShort()
                concealedPcm[i * 2 + 1] = sampleR.toInt().coerceIn(-32768, 32767).toShort()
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
