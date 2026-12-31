package com.velour.music.velour_music

import android.content.Context
import android.util.Log
import org.json.JSONObject
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs

/**
 * 3-point PCM diagnostic capture and Phase 1-5 distortion telemetry analyzer.
 * Records up to [maxCaptureSeconds] of synchronized stereo PCM16 WAV files at:
 *  1) Host PCM before ADPCM encoding (`diag_stage1_host_pre_adpcm.wav`)
 *  2) Receiver PCM immediately after ADPCM decoding (`diag_stage2_recv_post_adpcm.wav`)
 *  3) Receiver PCM immediately before AAudio output (`diag_stage3_recv_pre_aaudio.wav`)
 */
class SyncPcmDiagnostics(
    private val context: Context,
    private val nativeAudioEngine: NativeAudioEngine
) {
    private class WavSink(
        val file: File,
        private val sampleRate: Int,
        private val maxFrames: Int
    ) {
        private val stream = BufferedOutputStream(FileOutputStream(file), 16384)
        private val byteScratch = ByteArray(8192)
        var framesWritten: Long = 0L
        var discontinuityCount: Long = 0L
        var zeroDropoutCount: Long = 0L
        var peakAbs: Int = 0
        private var prevL: Int = 0
        private var prevR: Int = 0
        private var hasPrev: Boolean = false
        private var consecutiveZeros: Int = 0

        init {
            stream.write(ByteArray(44)) // Placeholder for RIFF/WAVE header
        }

        @Synchronized
        fun writePcm16(pcmInterleaved: ShortArray, frameCount: Int) {
            val remaining = maxFrames - framesWritten.toInt()
            if (remaining <= 0 || frameCount <= 0) return
            val safeFrames = minOf(frameCount, remaining)
            val totalShorts = safeFrames * 2
            var outIdx = 0

            for (i in 0 until safeFrames) {
                val l = pcmInterleaved[i * 2].toInt()
                val r = pcmInterleaved[i * 2 + 1].toInt()
                val al = abs(l)
                val ar = abs(r)
                if (al > peakAbs) peakAbs = al
                if (ar > peakAbs) peakAbs = ar

                if (hasPrev) {
                    if (abs(l - prevL) > 14000 || abs(r - prevR) > 14000) {
                        discontinuityCount++
                    }
                    if (al == 0 && ar == 0) {
                        if (consecutiveZeros == 0 && (abs(prevL) > 350 || abs(prevR) > 350)) {
                            zeroDropoutCount++
                        }
                        consecutiveZeros++
                    } else {
                        consecutiveZeros = 0
                    }
                }
                prevL = l
                prevR = r
                hasPrev = true

                if (outIdx + 4 > byteScratch.size) {
                    stream.write(byteScratch, 0, outIdx)
                    outIdx = 0
                }
                byteScratch[outIdx++] = (l and 0xFF).toByte()
                byteScratch[outIdx++] = ((l shr 8) and 0xFF).toByte()
                byteScratch[outIdx++] = (r and 0xFF).toByte()
                byteScratch[outIdx++] = ((r shr 8) and 0xFF).toByte()
            }
            if (outIdx > 0) {
                stream.write(byteScratch, 0, outIdx)
            }
            framesWritten += safeFrames.toLong()
        }

        @Synchronized
        fun closeAndFinalize() {
            runCatching {
                stream.flush()
                stream.close()
                val dataBytes = framesWritten * 4L
                val riffSize = 36L + dataBytes
                val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
                header.put("RIFF".toByteArray(Charsets.US_ASCII))
                header.putInt(riffSize.toInt())
                header.put("WAVE".toByteArray(Charsets.US_ASCII))
                header.put("fmt ".toByteArray(Charsets.US_ASCII))
                header.putInt(16)
                header.putShort(1) // PCM
                header.putShort(2) // Stereo
                header.putInt(sampleRate)
                header.putInt(sampleRate * 4)
                header.putShort(4) // block align
                header.putShort(16) // bits per sample
                header.put("data".toByteArray(Charsets.US_ASCII))
                header.putInt(dataBytes.toInt())
                RandomAccessFile(file, "rw").use { raf ->
                    raf.seek(0L)
                    raf.write(header.array())
                }
            }
        }
    }

    val isRecording = AtomicBoolean(false)
    private var stage1Sink: WavSink? = null
    private var stage2Sink: WavSink? = null
    private var stage3Sink: WavSink? = null
    private var stage3Thread: Thread? = null
    private var startTimeMs: Long = 0L

    // Phase 2 & 3 counters
    @Volatile var hostCapturedFrames: Long = 0L
    @Volatile var hostEncodedFrames: Long = 0L
    @Volatile var udpPacketsReceived: Long = 0L
    @Volatile var udpDecodeErrors: Long = 0L
    @Volatile var udpDuplicates: Long = 0L
    @Volatile var udpOutOfOrder: Long = 0L
    @Volatile var udpSequenceGaps: Long = 0L
    @Volatile var udpMaxGap: Long = 0L
    @Volatile var plcConcealedCount: Long = 0L
    @Volatile var lastSeqReceived: Long = -1L
    @Volatile var lastPacketArrivalNs: Long = 0L
    @Volatile var arrivalCount: Long = 0L
    @Volatile var arrivalMinMs: Double = 9999.0
    @Volatile var arrivalMaxMs: Double = 0.0
    @Volatile var arrivalSumMs: Double = 0.0
    private val seenSeqs = HashSet<Long>(512)

    fun start(isHost: Boolean, durationSeconds: Int = 8): String {
        stop()
        val dir = context.getExternalFilesDir(null) ?: context.filesDir
        val sr = nativeAudioEngine.getSampleRate().coerceIn(8000, 192000)
        val maxFrames = sr * durationSeconds.coerceIn(2, 20)

        resetCounters()
        startTimeMs = System.currentTimeMillis()
        if (isHost) {
            stage1Sink = WavSink(File(dir, "diag_stage1_host_pre_adpcm.wav"), sr, maxFrames)
        } else {
            stage2Sink = WavSink(File(dir, "diag_stage2_recv_post_adpcm.wav"), sr, maxFrames)
            stage3Sink = WavSink(File(dir, "diag_stage3_recv_pre_aaudio.wav"), sr, maxFrames)
        }

        nativeAudioEngine.setPcmDiagnosticsEnabled(true)
        isRecording.set(true)

        if (!isHost) {
            stage3Thread = Thread({
                val buf = ShortArray(2048 * 2)
                while (isRecording.get()) {
                    val got = nativeAudioEngine.readDiagStage3Pcm16(buf, 2048)
                    if (got > 0) {
                        stage3Sink?.writePcm16(buf, got)
                    } else {
                        Thread.sleep(10)
                    }
                }
                // Final drain
                while (true) {
                    val got = nativeAudioEngine.readDiagStage3Pcm16(buf, 2048)
                    if (got <= 0) break
                    stage3Sink?.writePcm16(buf, got)
                }
            }, "DesiBeats-DiagStage3").apply { start() }
        }
        return dir.absolutePath
    }

    fun recordHostPreAdpcm(pcm: ShortArray, frameCount: Int, encodedFrames: Int) {
        if (!isRecording.get()) return
        hostCapturedFrames += frameCount.toLong()
        hostEncodedFrames += encodedFrames.toLong()
        stage1Sink?.writePcm16(pcm, frameCount)
    }

    @Synchronized
    fun recordUdpPacketArrival(seq: Long) {
        if (!isRecording.get()) return
        val nowNs = System.nanoTime()
        if (lastPacketArrivalNs > 0L) {
            val deltaMs = (nowNs - lastPacketArrivalNs) / 1_000_000.0
            if (deltaMs < arrivalMinMs) arrivalMinMs = deltaMs
            if (deltaMs > arrivalMaxMs) arrivalMaxMs = deltaMs
            arrivalSumMs += deltaMs
            arrivalCount++
        }
        lastPacketArrivalNs = nowNs
        udpPacketsReceived++

        if (!seenSeqs.add(seq)) {
            udpDuplicates++
            return
        }
        if (seenSeqs.size > 2048) seenSeqs.clear()
        if (lastSeqReceived >= 0L) {
            if (seq < lastSeqReceived) {
                udpOutOfOrder++
            } else if (seq > lastSeqReceived + 1L) {
                val gap = seq - lastSeqReceived - 1L
                udpSequenceGaps++
                if (gap > udpMaxGap) udpMaxGap = gap
            }
        }
        if (seq > lastSeqReceived) lastSeqReceived = seq
    }

    fun recordUdpDecodeFailure() {
        if (isRecording.get()) udpDecodeErrors++
    }

    fun recordReceiverPostAdpcm(pcm: ShortArray, frameCount: Int, concealed: Boolean) {
        if (!isRecording.get()) return
        if (concealed) plcConcealedCount++
        stage2Sink?.writePcm16(pcm, frameCount)
    }

    fun stop(): Map<String, Any> {
        val wasRunning = isRecording.getAndSet(false)
        nativeAudioEngine.setPcmDiagnosticsEnabled(false)
        runCatching { stage3Thread?.join(500) }
        stage3Thread = null

        val s1 = stage1Sink.also { stage1Sink = null }
        val s2 = stage2Sink.also { stage2Sink = null }
        val s3 = stage3Sink.also { stage3Sink = null }
        s1?.closeAndFinalize()
        s2?.closeAndFinalize()
        s3?.closeAndFinalize()

        val telemetry = nativeAudioEngine.getPipelineTelemetry()
        val avgArrival = if (arrivalCount > 0) arrivalSumMs / arrivalCount else 0.0
        val report = linkedMapOf<String, Any>(
            "capturedDurationMs" to if (startTimeMs > 0) System.currentTimeMillis() - startTimeMs else 0L,
            "sampleRate" to (telemetry["sampleRate"] ?: 48000L),
            "framesPerBurst" to (telemetry["framesPerBurst"] ?: 0L),
            "bufferSizeFrames" to (telemetry["bufferSizeFrames"] ?: 0L),
            "xruns" to (telemetry["xruns"] ?: 0L),
            "hostTapDrops" to (telemetry["hostTapDrops"] ?: 0L),
            "recvUnderruns" to (telemetry["recvUnderruns"] ?: 0L),
            "callbackCount" to (telemetry["callbackCount"] ?: 0L),
            "avgCallbackUs" to (telemetry["avgCallbackUs"] ?: 0L),
            "maxCallbackUs" to (telemetry["maxCallbackUs"] ?: 0L),
            "deadlineMisses" to (telemetry["deadlineMisses"] ?: 0L),
            "recvRingMinMs" to (telemetry["recvRingMinMs"] ?: 0L),
            "recvRingMaxMs" to (telemetry["recvRingMaxMs"] ?: 0L),
            "hostCapturedFrames" to hostCapturedFrames,
            "hostEncodedFrames" to hostEncodedFrames,
            "udpPacketsReceived" to udpPacketsReceived,
            "udpDecodeErrors" to udpDecodeErrors,
            "udpDuplicates" to udpDuplicates,
            "udpOutOfOrder" to udpOutOfOrder,
            "udpSequenceGaps" to udpSequenceGaps,
            "udpMaxGap" to udpMaxGap,
            "plcConcealedCount" to plcConcealedCount,
            "arrivalMinMs" to (if (arrivalCount > 0) arrivalMinMs else 0.0),
            "arrivalAvgMs" to avgArrival,
            "arrivalMaxMs" to arrivalMaxMs,
            "stage1Frames" to (s1?.framesWritten ?: 0L),
            "stage1Discontinuities" to (s1?.discontinuityCount ?: 0L),
            "stage1ZeroDrops" to (s1?.zeroDropoutCount ?: 0L),
            "stage2Frames" to (s2?.framesWritten ?: 0L),
            "stage2Discontinuities" to (s2?.discontinuityCount ?: 0L),
            "stage2ZeroDrops" to (s2?.zeroDropoutCount ?: 0L),
            "stage3Frames" to (s3?.framesWritten ?: 0L),
            "stage3Discontinuities" to (s3?.discontinuityCount ?: 0L),
            "stage3ZeroDrops" to (s3?.zeroDropoutCount ?: 0L),
            "stage1Wav" to (s1?.file?.absolutePath ?: ""),
            "stage2Wav" to (s2?.file?.absolutePath ?: ""),
            "stage3Wav" to (s3?.file?.absolutePath ?: "")
        )

        if (wasRunning) {
            val dir = context.getExternalFilesDir(null) ?: context.filesDir
            val reportFile = File(dir, "diag_report.json")
            runCatching {
                reportFile.writeText(JSONObject(report as Map<*, *>).toString(2))
            }
            Log.i("DesiBeatsDiag", "PCM Diagnostic Report: $report")
        }
        return report
    }

    private fun resetCounters() {
        hostCapturedFrames = 0L
        hostEncodedFrames = 0L
        udpPacketsReceived = 0L
        udpDecodeErrors = 0L
        udpDuplicates = 0L
        udpOutOfOrder = 0L
        udpSequenceGaps = 0L
        udpMaxGap = 0L
        plcConcealedCount = 0L
        lastSeqReceived = -1L
        lastPacketArrivalNs = 0L
        arrivalCount = 0L
        arrivalMinMs = 9999.0
        arrivalMaxMs = 0.0
        arrivalSumMs = 0.0
        seenSeqs.clear()
    }
}
