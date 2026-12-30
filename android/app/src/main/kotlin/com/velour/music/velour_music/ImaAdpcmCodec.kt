package com.velour.music.velour_music

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Self-contained stereo 4-bit IMA-ADPCM codec and UDP packet framer.
 * Each packet embeds its own initial predictor/stepIndex per channel so a lost
 * UDP datagram never corrupts subsequent packets.
 */
object AudioSyncPacketCodec {
    const val MAGIC: Int = 0x44425359 // "DBSY"
    const val HEADER_BYTES: Int = 44
    const val FLAG_ADPCM: Byte = 0x01

    private val INDEX_TABLE = intArrayOf(
        -1, -1, -1, -1, 2, 4, 6, 8,
        -1, -1, -1, -1, 2, 4, 6, 8
    )

    private val STEP_TABLE = intArrayOf(
        7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
        34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143,
        157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544,
        598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707,
        1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871,
        5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635,
        13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
    )

    class AdpcmEncoderState {
        var predL: Int = 0
        var idxL: Int = 0
        var predR: Int = 0
        var idxR: Int = 0

        fun reset() {
            predL = 0
            idxL = 0
            predR = 0
            idxR = 0
        }
    }

    data class DecodedAudioPacket(
        val sessionHash: Int,
        val sequence: Long,
        val generation: Int,
        val positionMs: Long,
        val hostTimestampUs: Long,
        val sampleRate: Int,
        val frameCount: Int,
        val pcmInterleaved: ShortArray
    )

    fun encodePacket(
        sessionHash: Int,
        sequence: Int,
        generation: Int,
        positionMs: Long,
        hostTimestampUs: Long,
        sampleRate: Int,
        pcmStereo: ShortArray,
        frameCount: Int,
        state: AdpcmEncoderState,
        outBuffer: ByteArray
    ): Int {
        val safeFrames = frameCount.coerceIn(1, (pcmStereo.size / 2).coerceAtMost(1024))
        val totalLen = HEADER_BYTES + safeFrames
        require(outBuffer.size >= totalLen) { "Packet buffer too small" }

        val bb = ByteBuffer.wrap(outBuffer, 0, HEADER_BYTES).order(ByteOrder.BIG_ENDIAN)
        bb.putInt(MAGIC)
        bb.putInt(sessionHash)
        bb.putInt(sequence)
        bb.putInt(generation)
        bb.putLong(positionMs)
        bb.putLong(hostTimestampUs)
        bb.putInt(sampleRate)
        bb.put(2.toByte())
        bb.put(FLAG_ADPCM)
        bb.putShort(safeFrames.toShort())
        // Embed current predictor state right before encoding this frame so packet loss stays isolated
        bb.putShort(state.predL.coerceIn(-32768, 32767).toShort())
        bb.put(state.idxL.coerceIn(0, 88).toByte())
        bb.put(0.toByte())
        bb.putShort(state.predR.coerceIn(-32768, 32767).toShort())
        bb.put(state.idxR.coerceIn(0, 88).toByte())
        bb.put(0.toByte())

        var predL = state.predL
        var idxL = state.idxL.coerceIn(0, 88)
        var predR = state.predR
        var idxR = state.idxR.coerceIn(0, 88)

        for (i in 0 until safeFrames) {
            val sampleL = pcmStereo[i * 2].toInt()
            val sampleR = pcmStereo[i * 2 + 1].toInt()

            val stepL = STEP_TABLE[idxL]
            var diffL = sampleL - predL
            var nibL = 0
            if (diffL < 0) {
                nibL = 8
                diffL = -diffL
            }
            var vpDiffL = stepL shr 3
            if (diffL >= stepL) {
                nibL = nibL or 4
                diffL -= stepL
                vpDiffL += stepL
            }
            if (diffL >= (stepL shr 1)) {
                nibL = nibL or 2
                diffL -= (stepL shr 1)
                vpDiffL += (stepL shr 1)
            }
            if (diffL >= (stepL shr 2)) {
                nibL = nibL or 1
                vpDiffL += (stepL shr 2)
            }
            predL = if ((nibL and 8) != 0) predL - vpDiffL else predL + vpDiffL
            predL = predL.coerceIn(-32768, 32767)
            idxL = (idxL + INDEX_TABLE[nibL]).coerceIn(0, 88)

            val stepR = STEP_TABLE[idxR]
            var diffR = sampleR - predR
            var nibR = 0
            if (diffR < 0) {
                nibR = 8
                diffR = -diffR
            }
            var vpDiffR = stepR shr 3
            if (diffR >= stepR) {
                nibR = nibR or 4
                diffR -= stepR
                vpDiffR += stepR
            }
            if (diffR >= (stepR shr 1)) {
                nibR = nibR or 2
                diffR -= (stepR shr 1)
                vpDiffR += (stepR shr 1)
            }
            if (diffR >= (stepR shr 2)) {
                nibR = nibR or 1
                vpDiffR += (stepR shr 2)
            }
            predR = if ((nibR and 8) != 0) predR - vpDiffR else predR + vpDiffR
            predR = predR.coerceIn(-32768, 32767)
            idxR = (idxR + INDEX_TABLE[nibR]).coerceIn(0, 88)

            outBuffer[HEADER_BYTES + i] = (((nibL and 0x0F) shl 4) or (nibR and 0x0F)).toByte()
        }

        state.predL = predL
        state.idxL = idxL
        state.predR = predR
        state.idxR = idxR
        return totalLen
    }

    fun decodePacket(
        raw: ByteArray,
        length: Int,
        expectedSessionHash: Int
    ): DecodedAudioPacket? {
        if (length < HEADER_BYTES) return null
        val bb = ByteBuffer.wrap(raw, 0, HEADER_BYTES).order(ByteOrder.BIG_ENDIAN)
        val magic = bb.int
        if (magic != MAGIC) return null
        val sessionHash = bb.int
        if (expectedSessionHash != 0 && sessionHash != expectedSessionHash) return null
        val seq = bb.int.toLong() and 0xFFFFFFFFL
        val generation = bb.int
        val positionMs = bb.long
        val hostTimestampUs = bb.long
        val sampleRate = bb.int.coerceIn(8000, 192000)
        val channels = bb.get().toInt() and 0xFF
        val flags = bb.get()
        val frameCount = bb.short.toInt() and 0xFFFF
        if (channels != 2 || flags != FLAG_ADPCM || frameCount <= 0) return null
        if (length < HEADER_BYTES + frameCount) return null

        var predL = bb.short.toInt()
        var idxL = (bb.get().toInt() and 0xFF).coerceIn(0, 88)
        bb.get()
        var predR = bb.short.toInt()
        var idxR = (bb.get().toInt() and 0xFF).coerceIn(0, 88)
        bb.get()

        val pcm = ShortArray(frameCount * 2)
        for (i in 0 until frameCount) {
            val packed = raw[HEADER_BYTES + i].toInt() and 0xFF
            val nibL = (packed ushr 4) and 0x0F
            val nibR = packed and 0x0F

            val stepL = STEP_TABLE[idxL]
            var vpDiffL = stepL shr 3
            if ((nibL and 4) != 0) vpDiffL += stepL
            if ((nibL and 2) != 0) vpDiffL += (stepL shr 1)
            if ((nibL and 1) != 0) vpDiffL += (stepL shr 2)
            predL = if ((nibL and 8) != 0) predL - vpDiffL else predL + vpDiffL
            predL = predL.coerceIn(-32768, 32767)
            idxL = (idxL + INDEX_TABLE[nibL]).coerceIn(0, 88)

            val stepR = STEP_TABLE[idxR]
            var vpDiffR = stepR shr 3
            if ((nibR and 4) != 0) vpDiffR += stepR
            if ((nibR and 2) != 0) vpDiffR += (stepR shr 1)
            if ((nibR and 1) != 0) vpDiffR += (stepR shr 2)
            predR = if ((nibR and 8) != 0) predR - vpDiffR else predR + vpDiffR
            predR = predR.coerceIn(-32768, 32767)
            idxR = (idxR + INDEX_TABLE[nibR]).coerceIn(0, 88)

            pcm[i * 2] = predL.toShort()
            pcm[i * 2 + 1] = predR.toShort()
        }

        return DecodedAudioPacket(
            sessionHash = sessionHash,
            sequence = seq,
            generation = generation,
            positionMs = positionMs,
            hostTimestampUs = hostTimestampUs,
            sampleRate = sampleRate,
            frameCount = frameCount,
            pcmInterleaved = pcm
        )
    }
}
