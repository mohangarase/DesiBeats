#ifdef __ANDROID__

#include "dsp_c_api.h"
#include "dsp_modules.h"
#include "lock_free_ring_buffer.h"

#include <SLES/OpenSLES.h>
#include <SLES/OpenSLES_Android.h>
#include <android/log.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <jni.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaExtractor.h>
#include <media/NdkMediaFormat.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <thread>
#include <vector>

#define LOG_TAG "DesiBeatsNative"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

namespace {

// ---------------------------------------------------------------------------
// Minimal runtime-loaded AAudio ABI (avoids API >= 26 link-time dependency
// while using native low-latency float PCM callbacks on Android 8.0+).
// ---------------------------------------------------------------------------
struct AAudioStream;
struct AAudioStreamBuilder;

using aaudio_result_t = int32_t;
using aaudio_format_t = int32_t;
using aaudio_direction_t = int32_t;
using aaudio_sharing_mode_t = int32_t;
using aaudio_performance_mode_t = int32_t;
using aaudio_data_callback_result_t = int32_t;

constexpr aaudio_result_t kAAudioOk = 0;
constexpr aaudio_format_t kAAudioFormatPcmFloat = 2;
constexpr aaudio_direction_t kAAudioDirectionOutput = 0;
constexpr aaudio_sharing_mode_t kAAudioSharingModeShared = 1;
constexpr aaudio_performance_mode_t kAAudioPerfLowLatency = 12;
constexpr aaudio_data_callback_result_t kAAudioCallbackContinue = 0;
constexpr int32_t kAAudioStateStarting = 3;
constexpr int32_t kAAudioStateStarted = 4;

using PFN_AAudioDataCallback = aaudio_data_callback_result_t (*)(
    AAudioStream* stream,
    void* userData,
    void* audioData,
    int32_t numFrames);
using PFN_AAudioErrorCallback = void (*)(
    AAudioStream* stream,
    void* userData,
    aaudio_result_t error);

struct AAudioApi {
  void* lib{nullptr};
  aaudio_result_t (*createStreamBuilder)(AAudioStreamBuilder**) = nullptr;
  void (*builderSetDirection)(AAudioStreamBuilder*, aaudio_direction_t) = nullptr;
  void (*builderSetFormat)(AAudioStreamBuilder*, aaudio_format_t) = nullptr;
  void (*builderSetChannelCount)(AAudioStreamBuilder*, int32_t) = nullptr;
  void (*builderSetSampleRate)(AAudioStreamBuilder*, int32_t) = nullptr;
  void (*builderSetSharingMode)(AAudioStreamBuilder*, aaudio_sharing_mode_t) = nullptr;
  void (*builderSetPerformanceMode)(AAudioStreamBuilder*, aaudio_performance_mode_t) = nullptr;
  void (*builderSetDataCallback)(AAudioStreamBuilder*, PFN_AAudioDataCallback, void*) = nullptr;
  void (*builderSetErrorCallback)(AAudioStreamBuilder*, PFN_AAudioErrorCallback, void*) = nullptr;
  aaudio_result_t (*builderOpenStream)(AAudioStreamBuilder*, AAudioStream**) = nullptr;
  void (*builderDelete)(AAudioStreamBuilder*) = nullptr;
  aaudio_result_t (*streamRequestStart)(AAudioStream*) = nullptr;
  aaudio_result_t (*streamRequestStop)(AAudioStream*) = nullptr;
  aaudio_result_t (*streamClose)(AAudioStream*) = nullptr;
  int32_t (*streamGetSampleRate)(AAudioStream*) = nullptr;
  int32_t (*streamGetFramesPerBurst)(AAudioStream*) = nullptr;
  int32_t (*streamGetBufferCapacityInFrames)(AAudioStream*) = nullptr;
  int32_t (*streamGetBufferSizeInFrames)(AAudioStream*) = nullptr;
  aaudio_result_t (*streamSetBufferSizeInFrames)(AAudioStream*, int32_t) = nullptr;
  int32_t (*streamGetXRunCount)(AAudioStream*) = nullptr;
  int32_t (*streamGetState)(AAudioStream*) = nullptr;

  bool load() {
    if (lib) return true;
    lib = dlopen("libaaudio.so", RTLD_NOW);
    if (!lib) return false;
#define LOAD_SYM(field, name) \
  field = reinterpret_cast<decltype(field)>(dlsym(lib, name)); \
  if (!field) { dlclose(lib); lib = nullptr; return false; }

    LOAD_SYM(createStreamBuilder, "AAudio_createStreamBuilder");
    LOAD_SYM(builderSetDirection, "AAudioStreamBuilder_setDirection");
    LOAD_SYM(builderSetFormat, "AAudioStreamBuilder_setFormat");
    LOAD_SYM(builderSetChannelCount, "AAudioStreamBuilder_setChannelCount");
    LOAD_SYM(builderSetSampleRate, "AAudioStreamBuilder_setSampleRate");
    LOAD_SYM(builderSetSharingMode, "AAudioStreamBuilder_setSharingMode");
    LOAD_SYM(builderSetPerformanceMode, "AAudioStreamBuilder_setPerformanceMode");
    LOAD_SYM(builderSetDataCallback, "AAudioStreamBuilder_setDataCallback");
    LOAD_SYM(builderSetErrorCallback, "AAudioStreamBuilder_setErrorCallback");
    LOAD_SYM(builderOpenStream, "AAudioStreamBuilder_openStream");
    LOAD_SYM(builderDelete, "AAudioStreamBuilder_delete");
    LOAD_SYM(streamRequestStart, "AAudioStream_requestStart");
    LOAD_SYM(streamRequestStop, "AAudioStream_requestStop");
    LOAD_SYM(streamClose, "AAudioStream_close");
    LOAD_SYM(streamGetSampleRate, "AAudioStream_getSampleRate");
    LOAD_SYM(streamGetFramesPerBurst, "AAudioStream_getFramesPerBurst");
    LOAD_SYM(streamGetBufferCapacityInFrames, "AAudioStream_getBufferCapacityInFrames");
    LOAD_SYM(streamGetBufferSizeInFrames, "AAudioStream_getBufferSizeInFrames");
    LOAD_SYM(streamSetBufferSizeInFrames, "AAudioStream_setBufferSizeInFrames");
    LOAD_SYM(streamGetXRunCount, "AAudioStream_getXRunCount");
    streamGetState = reinterpret_cast<decltype(streamGetState)>(
        dlsym(lib, "AAudioStream_getState"));
#undef LOAD_SYM
    return true;
  }
};

constexpr int32_t kChannels = 2;
constexpr int32_t kMaxCallbackFrames = 4096;
constexpr size_t kRingCapacityFloats = 524288;  // ~5.46s stereo @ 48 kHz per deck (power of 2)
constexpr size_t kHostTapCapacityFloats = 131072;
constexpr size_t kHostDelayCapFrames = 16384; // >340ms @ 48 kHz (power of 2)
constexpr size_t kDiagStage3CapacityFloats = 262144; // ~2.73s stereo @ 48 kHz (SPSC lock-free)

class AndroidAudioPipeline {
 public:
  AndroidAudioPipeline()
      : dspEngine_(48000.0, kMaxCallbackFrames),
        ringBuffer_(kRingCapacityFloats),
        crossfadeRing_(kRingCapacityFloats),
        hostTapRing_(kHostTapCapacityFloats),
        hostDelayBuf_(kHostDelayCapFrames * kChannels, 0.0f),
        diagStage3Ring_(kDiagStage3CapacityFloats),
        callbackScratch_(kMaxCallbackFrames * kChannels, 0.0f),
        crossfadeScratch_(kMaxCallbackFrames * kChannels, 0.0f),
        rateWorkBuf_((kMaxCallbackFrames * 3 + 16) * kChannels, 0.0f),
        openslFloatScratch_(1024 * kChannels, 0.0f),
        receiverConvScratch_(4096 * kChannels, 0.0f) {
    openslPcmBuffers_[0].assign(1024 * kChannels, 0);
    openslPcmBuffers_[1].assign(1024 * kChannels, 0);
    aaudioLoaded_ = aaudio_.load();
    if (aaudioLoaded_) {
      openAudioStream();
    } else {
      LOGI("libaaudio.so unavailable; falling back to OpenSL ES for API < 26");
      openOpenSlStream();
    }
    decoderThread_ = std::thread(&AndroidAudioPipeline::decoderLoop, this);
  }

  ~AndroidAudioPipeline() {
    shutdown();
  }

  void shutdown() {
    bool expected = false;
    if (!shuttingDown_.compare_exchange_strong(expected, true)) {
      return;
    }
    playing_.store(false, std::memory_order_release);
    {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      cmdStop_ = true;
      if (pendingFd_ >= 0) {
        close(pendingFd_);
        pendingFd_ = -1;
      }
      if (queuedNextFd_ >= 0) {
        close(queuedNextFd_);
        queuedNextFd_ = -1;
      }
    }
    cmdCv_.notify_all();
    if (decoderThread_.joinable()) {
      decoderThread_.join();
    }
    closeAudioStream();
    closeOpenSlStream();
  }

  desibeats::DspEngine* dspHandle() noexcept { return &dspEngine_; }

  bool openFd(int fd, int64_t fileLengthBytes, bool autoPlay) {
    if (fd < 0) return false;
    const int dupFd = dup(fd);
    if (dupFd < 0) return false;

    int64_t resolvedLength = fileLengthBytes;
    if (resolvedLength <= 0) {
      struct stat st{};
      if (fstat(dupFd, &st) == 0 && st.st_size > 0) {
        resolvedLength = static_cast<int64_t>(st.st_size);
      } else {
        resolvedLength = 0x7fffffffffffffffLL;
      }
    }

    {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      if (pendingFd_ >= 0) {
        close(pendingFd_);
      }
      if (queuedNextFd_ >= 0) {
        close(queuedNextFd_);
        queuedNextFd_ = -1;
      }
      pendingFd_ = dupFd;
      pendingLength_ = resolvedLength;
      cmdLoad_ = true;
      cmdCrossfadeLoad_ = false;
      cmdCrossfadeMs_ = 0;
      cmdAutoPlay_ = autoPlay;
      cmdSeekMs_ = -1;
      cmdStop_ = false;
    }
    completed_.store(false, std::memory_order_release);
    durationMs_.store(0, std::memory_order_release);
    seekBaseUs_.store(0, std::memory_order_release);
    framesPlayedSinceSeek_.store(0, std::memory_order_release);
    hostDelayClearRequested_.store(true, std::memory_order_release);
    cmdCv_.notify_all();
    return true;
  }

  bool queueNextFd(int fd, int64_t fileLengthBytes) {
    if (fd < 0) {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      if (queuedNextFd_ >= 0) {
        close(queuedNextFd_);
        queuedNextFd_ = -1;
      }
      return true;
    }
    const int dupFd = dup(fd);
    if (dupFd < 0) return false;
    int64_t resolvedLength = fileLengthBytes;
    if (resolvedLength <= 0) {
      struct stat st{};
      if (fstat(dupFd, &st) == 0 && st.st_size > 0) {
        resolvedLength = static_cast<int64_t>(st.st_size);
      } else {
        resolvedLength = 0x7fffffffffffffffLL;
      }
    }
    {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      if (queuedNextFd_ >= 0) {
        close(queuedNextFd_);
      }
      queuedNextFd_ = dupFd;
      queuedNextLength_ = resolvedLength;
    }
    return true;
  }

  bool crossfadeToFd(int fd, int64_t fileLengthBytes, int32_t crossfadeMs) {
    if (fd < 0) return false;
    if (crossfadeMs <= 150) {
      return openFd(fd, fileLengthBytes, true);
    }
    const int dupFd = dup(fd);
    if (dupFd < 0) return false;
    int64_t resolvedLength = fileLengthBytes;
    if (resolvedLength <= 0) {
      struct stat st{};
      if (fstat(dupFd, &st) == 0 && st.st_size > 0) {
        resolvedLength = static_cast<int64_t>(st.st_size);
      } else {
        resolvedLength = 0x7fffffffffffffffLL;
      }
    }
    {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      if (pendingFd_ >= 0) {
        close(pendingFd_);
      }
      if (queuedNextFd_ >= 0) {
        close(queuedNextFd_);
        queuedNextFd_ = -1;
      }
      pendingFd_ = dupFd;
      pendingLength_ = resolvedLength;
      cmdLoad_ = true;
      cmdCrossfadeLoad_ = true;
      cmdCrossfadeMs_ = std::clamp(crossfadeMs, 200, 12000);
      cmdAutoPlay_ = true;
      cmdSeekMs_ = -1;
      cmdStop_ = false;
    }
    completed_.store(false, std::memory_order_release);
    cmdCv_.notify_all();
    return true;
  }

  void setGaplessEnabled(bool enabled) noexcept {
    gaplessEnabled_.store(enabled, std::memory_order_release);
  }

  void setSleepFadeGain(float gain) noexcept {
    targetSleepGain_.store(std::clamp(gain, 0.0f, 1.0f), std::memory_order_release);
  }

  int32_t gaplessAdvancedCount() const noexcept {
    return gaplessAdvancedCount_.load(std::memory_order_acquire);
  }

  bool play() {
    bool hasSource = hasActiveSource_.load(std::memory_order_acquire);
    if (!hasSource) {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      hasSource = cmdLoad_;
    }
    if (!receiverMode_.load(std::memory_order_acquire) && !hasSource) {
      return false;
    }

    if (aaudioLoaded_) {
      const bool streamMissing = (stream_ == nullptr);
      const bool streamDead = !streamMissing && aaudio_.streamGetState &&
          (aaudio_.streamGetState(stream_) != kAAudioStateStarted &&
           aaudio_.streamGetState(stream_) != kAAudioStateStarting);
      if (streamMissing || streamDead) {
        requestStreamRestart();
      }
    }

    if (completed_.load(std::memory_order_acquire)) {
      seekTo(0);
    } else {
      decoderEof_.store(false, std::memory_order_release);
    }
    playing_.store(true, std::memory_order_release);
    cmdCv_.notify_all();
    return true;
  }

  void pause() {
    playing_.store(false, std::memory_order_release);
  }

  void seekTo(int64_t positionMs) {
    const int64_t clamped = std::max<int64_t>(0, positionMs);
    decoderEof_.store(false, std::memory_order_release);
    completed_.store(false, std::memory_order_release);
    seekBaseUs_.store(clamped * 1000LL, std::memory_order_release);
    framesPlayedSinceSeek_.store(0, std::memory_order_release);
    hostDelayClearRequested_.store(true, std::memory_order_release);
    {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      cmdSeekMs_ = clamped;
    }
    cmdCv_.notify_all();
  }

  void stop() {
    playing_.store(false, std::memory_order_release);
    hostDelayClearRequested_.store(true, std::memory_order_release);
    {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      cmdStop_ = true;
      cmdLoad_ = false;
      cmdCrossfadeLoad_ = false;
      if (pendingFd_ >= 0) {
        close(pendingFd_);
        pendingFd_ = -1;
      }
      if (queuedNextFd_ >= 0) {
        close(queuedNextFd_);
        queuedNextFd_ = -1;
      }
    }
    crossfadeRemainingFrames_.store(0, std::memory_order_release);
    activeDeckIndex_.store(0, std::memory_order_release);
    crossfadeRing_.clear();
    completed_.store(false, std::memory_order_release);
    cmdCv_.notify_all();
  }

  void setDucking(bool ducked) noexcept {
    targetDuckGain_.store(ducked ? 0.25f : 1.0f, std::memory_order_release);
  }

  void setPlaybackSpeed(float speed) noexcept {
    const float clamped = std::clamp(speed, 0.5f, 2.0f);
    playbackSpeed_.store(clamped, std::memory_order_release);
  }

  void setDriftCorrectionRatio(float ratio) noexcept {
    const float clamped = std::clamp(ratio, 0.96f, 1.04f);
    driftRatio_.store(clamped, std::memory_order_release);
  }

  void setReceiverVolume(float gain) noexcept {
    const float clamped = std::clamp(gain, 0.0f, 1.0f);
    targetReceiverGain_.store(clamped, std::memory_order_release);
  }

  void setSpeakerChannelMode(int32_t mode) noexcept {
    const int32_t clamped = std::clamp(mode, 0, 2);
    speakerChannelMode_.store(clamped, std::memory_order_release);
  }

  void setHostTapEnabled(bool enabled) noexcept {
    if (!enabled) {
      hostTapEnabled_.store(false, std::memory_order_release);
      hostTapResetRequested_.store(true, std::memory_order_release);
      return;
    }
    hostTapResetRequested_.store(true, std::memory_order_release);
    hostTapEnabled_.store(true, std::memory_order_release);
  }

  void setHostSyncDelayMs(int32_t delayMs) noexcept {
    hostDelayTargetMs_.store(std::clamp(delayMs, 0, 180), std::memory_order_release);
  }

  int32_t streamOutputBufferMs() const noexcept {
    const int32_t sr = std::max(8000, outputSampleRate_.load(std::memory_order_acquire));
    const int32_t frames = streamBufferSizeFrames_.load(std::memory_order_acquire);
    if (frames <= 0) return 40;
    return static_cast<int32_t>((static_cast<int64_t>(frames) * 1000LL) / static_cast<int64_t>(sr));
  }

  int32_t readHostTapPcm16(int16_t* dst, int32_t maxFrames, int64_t* outPosMs) noexcept {
    if (!dst || maxFrames <= 0 || !hostTapEnabled_.load(std::memory_order_acquire)) {
      return 0;
    }
    float tmp[4096 * kChannels];
    if (hostTapResetRequested_.exchange(false, std::memory_order_acq_rel)) {
      // Drain stale pre-seek/pre-track samples purely from the SPSC consumer side
      while (hostTapRing_.read(tmp, sizeof(tmp) / sizeof(tmp[0])) > 0) {}
    }
    const size_t wantedFloats = static_cast<size_t>(maxFrames * kChannels);
    const size_t capped = std::min(wantedFloats, sizeof(tmp) / sizeof(tmp[0]));
    const size_t gotFloats = hostTapRing_.read(tmp, capped);
    const int32_t frames = static_cast<int32_t>(gotFloats / kChannels);
    for (int32_t i = 0; i < frames * kChannels; ++i) {
      const float s = std::clamp(tmp[i], -1.0f, 1.0f);
      dst[i] = static_cast<int16_t>(std::lrintf(s * 32767.0f));
    }
    if (outPosMs) {
      *outPosMs = lastTappedPosMs_.load(std::memory_order_acquire);
    }
    return frames;
  }

  void setDiagCaptureEnabled(bool enabled) noexcept {
    if (enabled) {
      diagCaptureEnabled_.store(false, std::memory_order_release);
      diagStage3ResetRequested_.store(true, std::memory_order_release);
      hostTapWriteCount_.store(0, std::memory_order_relaxed);
      hostTapDropCount_.store(0, std::memory_order_relaxed);
      recvUnderrunCount_.store(0, std::memory_order_relaxed);
      callbackCount_.store(0, std::memory_order_relaxed);
      callbackTotalNs_.store(0, std::memory_order_relaxed);
      callbackMaxNs_.store(0, std::memory_order_relaxed);
      callbackDeadlineMisses_.store(0, std::memory_order_relaxed);
      recvMinOccupancyMs_.store(999999, std::memory_order_relaxed);
      recvMaxOccupancyMs_.store(0, std::memory_order_relaxed);
      diagCaptureEnabled_.store(true, std::memory_order_release);
    } else {
      diagCaptureEnabled_.store(false, std::memory_order_release);
    }
  }

  int32_t readDiagStage3Pcm16(int16_t* dst, int32_t maxFrames) noexcept {
    if (!dst || maxFrames <= 0) return 0;
    float tmp[4096 * kChannels];
    if (diagStage3ResetRequested_.exchange(false, std::memory_order_acq_rel)) {
      while (diagStage3Ring_.read(tmp, sizeof(tmp) / sizeof(tmp[0])) > 0) {}
    }
    const size_t wanted = static_cast<size_t>(maxFrames * kChannels);
    const size_t capped = std::min(wanted, sizeof(tmp) / sizeof(tmp[0]));
    const size_t got = diagStage3Ring_.read(tmp, capped);
    const int32_t frames = static_cast<int32_t>(got / kChannels);
    for (int32_t i = 0; i < frames * kChannels; ++i) {
      const float s = std::clamp(tmp[i], -1.0f, 1.0f);
      dst[i] = static_cast<int16_t>(std::lrintf(s * 32767.0f));
    }
    return frames;
  }

  void readTelemetry(int64_t* out12) noexcept {
    if (!out12) return;
    const uint64_t cbs = callbackCount_.load(std::memory_order_relaxed);
    const uint64_t totNs = callbackTotalNs_.load(std::memory_order_relaxed);
    const uint64_t avgUs = cbs > 0 ? (totNs / cbs) / 1000ULL : 0ULL;
    const uint64_t maxUs = callbackMaxNs_.load(std::memory_order_relaxed) / 1000ULL;
    const uint32_t minOcc = recvMinOccupancyMs_.load(std::memory_order_relaxed);
    out12[0] = static_cast<int64_t>(xrunCount());
    out12[1] = static_cast<int64_t>(hostTapDropCount_.load(std::memory_order_relaxed));
    out12[2] = static_cast<int64_t>(recvUnderrunCount_.load(std::memory_order_relaxed));
    out12[3] = static_cast<int64_t>(cbs);
    out12[4] = static_cast<int64_t>(avgUs);
    out12[5] = static_cast<int64_t>(maxUs);
    out12[6] = static_cast<int64_t>(callbackDeadlineMisses_.load(std::memory_order_relaxed));
    out12[7] = minOcc == 999999 ? 0 : static_cast<int64_t>(minOcc);
    out12[8] = static_cast<int64_t>(recvMaxOccupancyMs_.load(std::memory_order_relaxed));
    out12[9] = static_cast<int64_t>(outputSampleRate_.load(std::memory_order_acquire));
    out12[10] = static_cast<int64_t>(framesPerBurst_.load(std::memory_order_acquire));
    out12[11] = static_cast<int64_t>(streamBufferSizeFrames_.load(std::memory_order_acquire));
  }

  void enterReceiverMode(bool autoPlay) {
    playing_.store(false, std::memory_order_release);
    {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      cmdStop_ = true;
      cmdLoad_ = false;
      cmdCrossfadeLoad_ = false;
      if (pendingFd_ >= 0) {
        close(pendingFd_);
        pendingFd_ = -1;
      }
      if (queuedNextFd_ >= 0) {
        close(queuedNextFd_);
        queuedNextFd_ = -1;
      }
    }
    decoderIdle_.store(false, std::memory_order_release);
    receiverMode_.store(true, std::memory_order_release);
    cmdCv_.notify_all();
    // Wait until decoder thread finishes releasing any file codec and stops touching ringBuffer_
    for (int i = 0; i < 60 && !decoderIdle_.load(std::memory_order_acquire); ++i) {
      std::this_thread::sleep_for(std::chrono::milliseconds(2));
    }
    {
      std::lock_guard<std::mutex> pushLock(receiverPushMutex_);
      crossfadeRemainingFrames_.store(0, std::memory_order_release);
      activeDeckIndex_.store(0, std::memory_order_release);
      writeDeckIndex_.store(0, std::memory_order_release);
      crossfadeRing_.clear();
      ringBuffer_.clear();
      seekBaseUs_.store(0, std::memory_order_release);
      framesPlayedSinceSeek_.store(0, std::memory_order_release);
      completed_.store(false, std::memory_order_release);
      decoderEof_.store(false, std::memory_order_release);
      driftRatio_.store(1.0f, std::memory_order_release);
      playbackSpeed_.store(1.0f, std::memory_order_release);
      ratePhase_ = 0.0;
      rateBufferedFrames_ = 0;
      rateWasActive_ = false;
      recvResamplePhase_ = 0.0;
      recvHasPrev_ = false;
      lastDryL_ = 0.0f;
      lastDryR_ = 0.0f;
      inUnderrun_ = false;
      hostDelayTargetMs_.store(0, std::memory_order_release);
      hostDelayFade_ = 0.0f;
      hostDelayClearRequested_.store(true, std::memory_order_release);
    }
    LOGI("enterReceiverMode(autoPlay=%d) receiverMode=1", autoPlay ? 1 : 0);
    playing_.store(autoPlay, std::memory_order_release);
  }

  void resetReceiverBuffer(int64_t positionMs) {
    if (!receiverMode_.load(std::memory_order_acquire)) return;
    std::lock_guard<std::mutex> lock(receiverPushMutex_);
    ringBuffer_.clear();
    seekBaseUs_.store(std::max<int64_t>(0, positionMs) * 1000LL, std::memory_order_release);
    framesPlayedSinceSeek_.store(0, std::memory_order_release);
    ratePhase_ = 0.0;
    rateBufferedFrames_ = 0;
    rateWasActive_ = false;
    recvResamplePhase_ = 0.0;
    recvHasPrev_ = false;
  }

  int32_t pushReceiverPcm16(
      const int16_t* pcm,
      int32_t frameCount,
      int32_t srcSampleRate,
      int64_t positionMs) {
    if (!pcm || frameCount <= 0 || !receiverMode_.load(std::memory_order_acquire)) {
      return 0;
    }
    std::lock_guard<std::mutex> lock(receiverPushMutex_);
    if (framesPlayedSinceSeek_.load(std::memory_order_acquire) == 0 &&
        seekBaseUs_.load(std::memory_order_acquire) == 0 &&
        positionMs > 0) {
      seekBaseUs_.store(positionMs * 1000LL, std::memory_order_release);
    }

    const int32_t dstSr = std::max(8000, outputSampleRate_.load(std::memory_order_acquire));
    const int32_t safeSrcSr = std::max(8000, srcSampleRate);
    constexpr float kInv32768 = 1.0f / 32768.0f;

    if (safeSrcSr == dstSr) {
      recvResamplePhase_ = 0.0;
      recvHasPrev_ = false;
      const size_t floatsCount = static_cast<size_t>(frameCount * kChannels);
      if (receiverConvScratch_.size() < floatsCount) {
        receiverConvScratch_.resize(floatsCount);
      }
      for (size_t i = 0; i < floatsCount; ++i) {
        receiverConvScratch_[i] = static_cast<float>(pcm[i]) * kInv32768;
      }
      const size_t written = ringBuffer_.write(receiverConvScratch_.data(), floatsCount);
      return static_cast<int32_t>(written / kChannels);
    }

    // Continuous-phase linear resample across packet boundaries when device rates differ
    const double step = static_cast<double>(safeSrcSr) / static_cast<double>(dstSr);
    receiverConvScratch_.clear();
    if (!recvHasPrev_) {
      recvPrevL_ = static_cast<float>(pcm[0]) * kInv32768;
      recvPrevR_ = static_cast<float>(pcm[1]) * kInv32768;
      recvHasPrev_ = true;
    }
    while (recvResamplePhase_ < static_cast<double>(frameCount - 1)) {
      const int32_t idx0 = static_cast<int32_t>(std::floor(recvResamplePhase_));
      const float frac = static_cast<float>(recvResamplePhase_ - static_cast<double>(idx0));
      const float l0 = idx0 < 0 ? recvPrevL_ : static_cast<float>(pcm[idx0 * 2]) * kInv32768;
      const float r0 = idx0 < 0 ? recvPrevR_ : static_cast<float>(pcm[idx0 * 2 + 1]) * kInv32768;
      const int32_t idx1 = idx0 + 1;
      const float l1 = static_cast<float>(pcm[idx1 * 2]) * kInv32768;
      const float r1 = static_cast<float>(pcm[idx1 * 2 + 1]) * kInv32768;
      receiverConvScratch_.push_back(l0 + (l1 - l0) * frac);
      receiverConvScratch_.push_back(r0 + (r1 - r0) * frac);
      recvResamplePhase_ += step;
    }
    recvResamplePhase_ -= static_cast<double>(frameCount);
    recvPrevL_ = static_cast<float>(pcm[(frameCount - 1) * 2]) * kInv32768;
    recvPrevR_ = static_cast<float>(pcm[(frameCount - 1) * 2 + 1]) * kInv32768;
    if (receiverConvScratch_.empty()) return 0;
    const size_t written = ringBuffer_.write(receiverConvScratch_.data(), receiverConvScratch_.size());
    return static_cast<int32_t>(written / kChannels);
  }

  void exitReceiverMode() {
    playing_.store(false, std::memory_order_release);
    receiverMode_.store(false, std::memory_order_release);
    {
      std::lock_guard<std::mutex> pushLock(receiverPushMutex_);
      driftRatio_.store(1.0f, std::memory_order_release);
      targetReceiverGain_.store(1.0f, std::memory_order_release);
      speakerChannelMode_.store(0, std::memory_order_release);
      ratePhase_ = 0.0;
      rateBufferedFrames_ = 0;
      rateWasActive_ = false;
      recvResamplePhase_ = 0.0;
      recvHasPrev_ = false;
      lastDryL_ = 0.0f;
      lastDryR_ = 0.0f;
      inUnderrun_ = false;
      ringBuffer_.clear();
    }
    cmdCv_.notify_all();
  }

  int32_t receiverBufferedMs() const noexcept {
    const int32_t sr = std::max(8000, outputSampleRate_.load(std::memory_order_acquire));
    const size_t frames = ringBuffer_.availableRead() / kChannels;
    return static_cast<int32_t>((frames * 1000ULL) / static_cast<uint64_t>(sr));
  }

  void requestStreamRestart() noexcept {
    streamRestartRequested_.store(true, std::memory_order_release);
    cmdCv_.notify_all();
  }

  int64_t positionMs() const noexcept {
    const int32_t sr = std::max(8000, outputSampleRate_.load(std::memory_order_acquire));
    const int64_t baseUs = seekBaseUs_.load(std::memory_order_acquire);
    const uint64_t played = framesPlayedSinceSeek_.load(std::memory_order_acquire);
    return baseUs / 1000 + static_cast<int64_t>((played * 1000ULL) / static_cast<uint64_t>(sr));
  }

  int64_t durationMs() const noexcept {
    return durationMs_.load(std::memory_order_acquire);
  }

  bool isPlaying() const noexcept {
    return playing_.load(std::memory_order_acquire);
  }

  bool isCompleted() const noexcept {
    return completed_.load(std::memory_order_acquire);
  }

  int32_t outputSampleRate() const noexcept {
    return outputSampleRate_.load(std::memory_order_acquire);
  }

  int32_t framesPerBurst() const noexcept {
    return framesPerBurst_.load(std::memory_order_acquire);
  }

  int32_t xrunCount() const noexcept {
    if (!aaudioLoaded_ || !stream_) return 0;
    return aaudio_.streamGetXRunCount(stream_);
  }

 private:
  static aaudio_data_callback_result_t sDataCallback(
      AAudioStream* /*stream*/,
      void* userData,
      void* audioData,
      int32_t numFrames) {
    return static_cast<AndroidAudioPipeline*>(userData)->onAudioCallback(
        static_cast<float*>(audioData), numFrames);
  }

  static void sErrorCallback(
      AAudioStream* /*stream*/,
      void* userData,
      aaudio_result_t error) {
    LOGE("AAudio errorCallback code=%d; scheduling stream recovery", error);
    static_cast<AndroidAudioPipeline*>(userData)->requestStreamRestart();
  }

  desibeats::LockFreePcmRingBuffer& writeRing() noexcept {
    return writeDeckIndex_.load(std::memory_order_relaxed) == 0
               ? ringBuffer_
               : crossfadeRing_;
  }

  desibeats::LockFreePcmRingBuffer& readRing() noexcept {
    return activeDeckIndex_.load(std::memory_order_acquire) == 0
               ? ringBuffer_
               : crossfadeRing_;
  }

  desibeats::LockFreePcmRingBuffer& altReadRing() noexcept {
    return activeDeckIndex_.load(std::memory_order_acquire) == 0
               ? crossfadeRing_
               : ringBuffer_;
  }

  // Real-time audio thread: strictly wait-free, zero allocations, zero locks.
  aaudio_data_callback_result_t onAudioCallback(
      float* outputInterleaved,
      int32_t numFrames) noexcept {
    const auto cbStart = std::chrono::steady_clock::now();
    const int32_t safeFrames = std::min(numFrames, kMaxCallbackFrames);
    const size_t floatsNeeded = static_cast<size_t>(safeFrames * kChannels);
    const bool diagActive = diagCaptureEnabled_.load(std::memory_order_acquire);
    const bool isRecv = receiverMode_.load(std::memory_order_acquire);

    float* dry = callbackScratch_.data();
    size_t readFloats = 0;

    if (playing_.load(std::memory_order_acquire)) {
      auto& mainRing = readRing();
      if (isRecv && diagActive) {
        const uint32_t occMs = static_cast<uint32_t>(receiverBufferedMs());
        uint32_t prevMin = recvMinOccupancyMs_.load(std::memory_order_relaxed);
        while (occMs < prevMin && !recvMinOccupancyMs_.compare_exchange_weak(
                   prevMin, occMs, std::memory_order_relaxed)) {}
        uint32_t prevMax = recvMaxOccupancyMs_.load(std::memory_order_relaxed);
        while (occMs > prevMax && !recvMaxOccupancyMs_.compare_exchange_weak(
                   prevMax, occMs, std::memory_order_relaxed)) {}
      }
      const double rate = std::clamp(
          static_cast<double>(playbackSpeed_.load(std::memory_order_relaxed)) *
              (isRecv
                   ? static_cast<double>(driftRatio_.load(std::memory_order_relaxed))
                   : 1.0),
          0.5,
          2.2);

      if (std::abs(rate - 1.0) < 0.0005) {
        size_t prefixFloats = 0;
        if (rateWasActive_) {
          rateWasActive_ = false;
          ratePhase_ = 0.0;
          if (rateBufferedFrames_ > 0) {
            const size_t carryFrames = std::min(rateBufferedFrames_, static_cast<size_t>(safeFrames));
            prefixFloats = carryFrames * kChannels;
            std::memcpy(dry, rateWorkBuf_.data(), prefixFloats * sizeof(float));
            rateBufferedFrames_ = 0;
          }
        }
        const size_t ringGot = prefixFloats < floatsNeeded
            ? mainRing.read(dry + prefixFloats, floatsNeeded - prefixFloats)
            : 0;
        readFloats = prefixFloats + ringGot;
        if (readFloats < floatsNeeded) {
          if (isRecv) {
            recvUnderrunCount_.fetch_add(1, std::memory_order_relaxed);
          }
          std::memset(dry + readFloats, 0, (floatsNeeded - readFloats) * sizeof(float));
          if (!receiverMode_.load(std::memory_order_acquire) &&
              decoderEof_.load(std::memory_order_acquire) &&
              mainRing.availableRead() == 0 &&
              crossfadeRemainingFrames_.load(std::memory_order_acquire) <= 0) {
            playing_.store(false, std::memory_order_release);
            completed_.store(true, std::memory_order_release);
          }
        }
        const uint64_t framesAdvanced = static_cast<uint64_t>(readFloats / kChannels);
        framesPlayedSinceSeek_.fetch_add(framesAdvanced, std::memory_order_relaxed);
      } else {
        // Wait-free, phase-continuous fractional resampler (0.0 <= ratePhase_ < 1.0)
        if (!rateWasActive_) {
          rateWasActive_ = true;
          ratePhase_ = 0.0;
          rateBufferedFrames_ = 0;
        }
        const double maxP = ratePhase_ + static_cast<double>(safeFrames - 1) * rate;
        const double nextP = ratePhase_ + static_cast<double>(safeFrames) * rate;
        const size_t advFrames = static_cast<size_t>(std::floor(nextP));
        const size_t maxIdx1 = static_cast<size_t>(std::floor(maxP)) + 1;
        const size_t minRequired = std::max(advFrames, maxIdx1 + 1);
        const size_t maxWorkFrames = rateWorkBuf_.size() / kChannels;
        const size_t targetReadFrames = std::min(minRequired, maxWorkFrames);
        if (rateBufferedFrames_ < targetReadFrames) {
          const size_t wantFloats = (targetReadFrames - rateBufferedFrames_) * kChannels;
          const size_t gotFloats = mainRing.read(
              rateWorkBuf_.data() + rateBufferedFrames_ * kChannels,
              wantFloats);
          rateBufferedFrames_ += gotFloats / kChannels;
        }

        if (rateBufferedFrames_ >= targetReadFrames && targetReadFrames >= minRequired) {
          for (int32_t i = 0; i < safeFrames; ++i) {
            const double p = ratePhase_ + static_cast<double>(i) * rate;
            const size_t idx0 = static_cast<size_t>(std::floor(p));
            const size_t idx1 = idx0 + 1;
            const float frac = static_cast<float>(p - static_cast<double>(idx0));
            const float l0 = rateWorkBuf_[idx0 * 2];
            const float r0 = rateWorkBuf_[idx0 * 2 + 1];
            const float l1 = rateWorkBuf_[idx1 * 2];
            const float r1 = rateWorkBuf_[idx1 * 2 + 1];
            dry[i * 2] = l0 + (l1 - l0) * frac;
            dry[i * 2 + 1] = r0 + (r1 - r0) * frac;
          }
          ratePhase_ = nextP - static_cast<double>(advFrames);
          const size_t remain = rateBufferedFrames_ - advFrames;
          for (size_t k = 0; k < remain * kChannels; ++k) {
            rateWorkBuf_[k] = rateWorkBuf_[advFrames * kChannels + k];
          }
          rateBufferedFrames_ = remain;
          framesPlayedSinceSeek_.fetch_add(static_cast<uint64_t>(advFrames), std::memory_order_relaxed);
          readFloats = floatsNeeded;
        } else {
          if (isRecv) {
            recvUnderrunCount_.fetch_add(1, std::memory_order_relaxed);
          }
          const size_t outFrames = std::min(static_cast<size_t>(safeFrames), rateBufferedFrames_);
          if (outFrames > 0) {
            std::memcpy(dry, rateWorkBuf_.data(), outFrames * kChannels * sizeof(float));
          }
          if (outFrames < static_cast<size_t>(safeFrames)) {
            std::memset(
                dry + outFrames * kChannels,
                0,
                (static_cast<size_t>(safeFrames) - outFrames) * kChannels * sizeof(float));
          }
          framesPlayedSinceSeek_.fetch_add(static_cast<uint64_t>(outFrames), std::memory_order_relaxed);
          const size_t remain = rateBufferedFrames_ - outFrames;
          for (size_t k = 0; k < remain * kChannels; ++k) {
            rateWorkBuf_[k] = rateWorkBuf_[outFrames * kChannels + k];
          }
          rateBufferedFrames_ = remain;
          ratePhase_ = 0.0;
          readFloats = outFrames * kChannels;
          if (!receiverMode_.load(std::memory_order_acquire) &&
              decoderEof_.load(std::memory_order_acquire) &&
              mainRing.availableRead() == 0 &&
              crossfadeRemainingFrames_.load(std::memory_order_acquire) <= 0) {
            playing_.store(false, std::memory_order_release);
            completed_.store(true, std::memory_order_release);
          }
        }
      }

      // Equal-Power Dual-Deck Crossfade Mixing (Song A outgoing altReadRing -> Song B incoming mainRing)
      const int64_t xfRem = crossfadeRemainingFrames_.load(std::memory_order_acquire);
      if (xfRem > 0 && crossfadeTotalFrames_ > 0) {
        auto& outgoingRing = altReadRing();
        float* xfOut = crossfadeScratch_.data();
        const size_t gotOut = outgoingRing.read(xfOut, floatsNeeded);
        if (gotOut < floatsNeeded) {
          std::memset(xfOut + gotOut, 0, (floatsNeeded - gotOut) * sizeof(float));
        }
        constexpr double kHalfPi = 1.5707963267948966;
        const int64_t total = crossfadeTotalFrames_;
        int64_t rem = xfRem;
        for (int32_t f = 0; f < safeFrames; ++f) {
          const double prog = rem > 0
              ? std::clamp(1.0 - static_cast<double>(rem) / static_cast<double>(total), 0.0, 1.0)
              : 1.0;
          const float gainIn = static_cast<float>(std::sin(prog * kHalfPi));
          const float gainOut = static_cast<float>(std::cos(prog * kHalfPi));
          dry[f * 2] = dry[f * 2] * gainIn + xfOut[f * 2] * gainOut;
          dry[f * 2 + 1] = dry[f * 2 + 1] * gainIn + xfOut[f * 2 + 1] * gainOut;
          if (rem > 0) --rem;
        }
        if (gotOut == 0 || rem <= 0) {
          crossfadeRemainingFrames_.store(0, std::memory_order_release);
        } else {
          crossfadeRemainingFrames_.store(rem, std::memory_order_release);
        }
      }

      // Smooth underrun edges (0.67ms ramp) so rare network dropouts never step-click into silence or back
      if (readFloats < floatsNeeded) {
        const size_t validFrames = readFloats / kChannels;
        const size_t missingFrames = static_cast<size_t>(safeFrames) - validFrames;
        const float tailL = validFrames > 0 ? dry[(validFrames - 1) * 2] : lastDryL_;
        const float tailR = validFrames > 0 ? dry[(validFrames - 1) * 2 + 1] : lastDryR_;
        if (tailL != 0.0f || tailR != 0.0f) {
          const size_t rampFrames = std::min<size_t>(missingFrames, 32);
          for (size_t j = 0; j < rampFrames; ++j) {
            const float fade = static_cast<float>(rampFrames - 1 - j) / static_cast<float>(rampFrames);
            dry[(validFrames + j) * 2] = tailL * fade;
            dry[(validFrames + j) * 2 + 1] = tailR * fade;
          }
        }
        lastDryL_ = 0.0f;
        lastDryR_ = 0.0f;
        inUnderrun_ = true;
      } else {
        if (inUnderrun_) {
          const size_t fadeInFrames = std::min<size_t>(static_cast<size_t>(safeFrames), 32);
          for (size_t j = 0; j < fadeInFrames; ++j) {
            const float fade = static_cast<float>(j) / static_cast<float>(fadeInFrames);
            dry[j * 2] *= fade;
            dry[j * 2 + 1] *= fade;
          }
          inUnderrun_ = false;
        }
        if (floatsNeeded >= 2) {
          lastDryL_ = dry[floatsNeeded - 2];
          lastDryR_ = dry[floatsNeeded - 1];
        }
      }

      // Gapless seamless boundary tracking: resets position & bumps notification counter cleanly
      if (gaplessPendingBoundaryFrames_.load(std::memory_order_acquire) > 0) {
        const uint64_t adv = static_cast<uint64_t>(readFloats / kChannels);
        const int64_t prevRem = gaplessPendingBoundaryFrames_.fetch_sub(
            static_cast<int64_t>(adv), std::memory_order_acq_rel);
        if (prevRem - static_cast<int64_t>(adv) <= 0) {
          gaplessPendingBoundaryFrames_.store(0, std::memory_order_release);
          seekBaseUs_.store(0, std::memory_order_release);
          framesPlayedSinceSeek_.store(0, std::memory_order_release);
          durationMs_.store(
              gaplessNextDurationMs_.load(std::memory_order_acquire),
              std::memory_order_release);
          gaplessAdvancedCount_.fetch_add(1, std::memory_order_release);
        }
      }

      if (readFloats > 0 &&
          hostTapEnabled_.load(std::memory_order_acquire) &&
          !isRecv) {
        const size_t tapWritten = hostTapRing_.write(dry, floatsNeeded);
        hostTapWriteCount_.fetch_add(1, std::memory_order_relaxed);
        if (tapWritten < floatsNeeded) {
          hostTapDropCount_.fetch_add(1, std::memory_order_relaxed);
        }
        lastTappedPosMs_.store(positionMs(), std::memory_order_release);
      }

      // Optional Host-speaker alignment delay (only when >=1 Receiver is connected)
      if (!isRecv) {
        if (hostDelayClearRequested_.exchange(false, std::memory_order_acq_rel)) {
          std::fill(hostDelayBuf_.begin(), hostDelayBuf_.end(), 0.0f);
          hostDelayWritePos_ = 0;
        }
        const int32_t delayMs = hostDelayTargetMs_.load(std::memory_order_relaxed);
        const int32_t sr = std::max(8000, outputSampleRate_.load(std::memory_order_relaxed));
        const size_t delayFrames = delayMs > 0
            ? std::min<size_t>(
                  static_cast<size_t>((static_cast<int64_t>(sr) * delayMs) / 1000LL),
                  kHostDelayCapFrames - static_cast<size_t>(safeFrames) - 1)
            : 0;
        const float targetFade = delayMs > 0 ? 1.0f : 0.0f;
        const bool applyDelay = delayMs > 0 || hostDelayFade_ > 0.001f;
        constexpr size_t kDelayMask = kHostDelayCapFrames - 1;

        for (int32_t f = 0; f < safeFrames; ++f) {
          const float liveL = dry[f * 2];
          const float liveR = dry[f * 2 + 1];
          const size_t wSlot = (hostDelayWritePos_ & kDelayMask) * 2;
          hostDelayBuf_[wSlot] = liveL;
          hostDelayBuf_[wSlot + 1] = liveR;
          if (applyDelay) {
            const size_t rPos = (hostDelayWritePos_ - delayFrames) & kDelayMask;
            const size_t rSlot = rPos * 2;
            const float delL = hostDelayBuf_[rSlot];
            const float delR = hostDelayBuf_[rSlot + 1];
            hostDelayFade_ += (targetFade - hostDelayFade_) * 0.0015f;
            if (hostDelayFade_ < 0.0005f && targetFade == 0.0f) hostDelayFade_ = 0.0f;
            dry[f * 2] = liveL * (1.0f - hostDelayFade_) + delL * hostDelayFade_;
            dry[f * 2 + 1] = liveR * (1.0f - hostDelayFade_) + delR * hostDelayFade_;
          }
          ++hostDelayWritePos_;
        }
      }
    } else {
      std::memset(dry, 0, floatsNeeded * sizeof(float));
      lastDryL_ = 0.0f;
      lastDryR_ = 0.0f;
      inUnderrun_ = false;
      hostDelayFade_ = 0.0f;
      hostDelayClearRequested_.store(true, std::memory_order_release);
    }

    const float targetDuck = targetDuckGain_.load(std::memory_order_relaxed);
    const float targetSleep = targetSleepGain_.load(std::memory_order_relaxed);
    if (std::abs(targetDuck - currentDuckGain_) > 1.0e-4f || targetDuck < 0.999f ||
        std::abs(targetSleep - currentSleepGain_) > 1.0e-4f || targetSleep < 0.999f) {
      for (size_t i = 0; i < floatsNeeded; i += 2) {
        currentDuckGain_ += (targetDuck - currentDuckGain_) * 0.002f;
        currentSleepGain_ += (targetSleep - currentSleepGain_) * 0.002f;
        const float combined = currentDuckGain_ * currentSleepGain_;
        dry[i] *= combined;
        dry[i + 1] *= combined;
      }
    }

    // Optional Multi-Speaker L/R channel separation (0=Stereo, 1=Left, 2=Right)
    const int32_t chMode = speakerChannelMode_.load(std::memory_order_relaxed);
    if (chMode == 1) {
      for (size_t i = 0; i < floatsNeeded; i += 2) {
        dry[i + 1] = dry[i];
      }
    } else if (chMode == 2) {
      for (size_t i = 0; i < floatsNeeded; i += 2) {
        dry[i] = dry[i + 1];
      }
    }

    // Independent local Receiver gain (never sent to or overridden by Host)
    if (receiverMode_.load(std::memory_order_relaxed)) {
      const float targetGain = targetReceiverGain_.load(std::memory_order_relaxed);
      if (std::abs(targetGain - currentReceiverGain_) > 1.0e-4f || targetGain < 0.999f) {
        for (size_t i = 0; i < floatsNeeded; i += 2) {
          currentReceiverGain_ += (targetGain - currentReceiverGain_) * 0.005f;
          dry[i] *= currentReceiverGain_;
          dry[i + 1] *= currentReceiverGain_;
        }
      }
    }

    dspEngine_.processInterleaved(dry, outputInterleaved, safeFrames, kChannels);

    if (diagActive && playing_.load(std::memory_order_relaxed)) {
      diagStage3Ring_.write(outputInterleaved, floatsNeeded);
    }

    if (numFrames > safeFrames) {
      const size_t rem = static_cast<size_t>((numFrames - safeFrames) * kChannels);
      std::memset(outputInterleaved + floatsNeeded, 0, rem * sizeof(float));
    }

    if (diagActive) {
      const auto cbEnd = std::chrono::steady_clock::now();
      const uint64_t durNs = static_cast<uint64_t>(
          std::chrono::duration_cast<std::chrono::nanoseconds>(cbEnd - cbStart).count());
      callbackCount_.fetch_add(1, std::memory_order_relaxed);
      callbackTotalNs_.fetch_add(durNs, std::memory_order_relaxed);
      uint64_t prevMax = callbackMaxNs_.load(std::memory_order_relaxed);
      while (durNs > prevMax && !callbackMaxNs_.compare_exchange_weak(
                 prevMax, durNs, std::memory_order_relaxed)) {}
      const int32_t sr = std::max(8000, outputSampleRate_.load(std::memory_order_relaxed));
      const uint64_t budgetNs =
          (static_cast<uint64_t>(safeFrames) * 1000000000ULL) / static_cast<uint64_t>(sr);
      if (durNs > budgetNs) {
        callbackDeadlineMisses_.fetch_add(1, std::memory_order_relaxed);
      }
    }
    return kAAudioCallbackContinue;
  }

  void openAudioStream() {
    if (!aaudioLoaded_) return;
    AAudioStreamBuilder* builder = nullptr;
    if (aaudio_.createStreamBuilder(&builder) != kAAudioOk || !builder) {
      LOGE("AAudio_createStreamBuilder failed");
      return;
    }

    aaudio_.builderSetDirection(builder, kAAudioDirectionOutput);
    aaudio_.builderSetFormat(builder, kAAudioFormatPcmFloat);
    aaudio_.builderSetChannelCount(builder, kChannels);
    aaudio_.builderSetSharingMode(builder, kAAudioSharingModeShared);
    aaudio_.builderSetPerformanceMode(builder, kAAudioPerfLowLatency);
    aaudio_.builderSetDataCallback(builder, sDataCallback, this);
    aaudio_.builderSetErrorCallback(builder, sErrorCallback, this);

    AAudioStream* nextStream = nullptr;
    const aaudio_result_t res = aaudio_.builderOpenStream(builder, &nextStream);
    aaudio_.builderDelete(builder);

    if (res != kAAudioOk || !nextStream) {
      LOGE("AAudioStreamBuilder_openStream failed (%d)", res);
      return;
    }

    const int32_t sr = std::max(8000, aaudio_.streamGetSampleRate(nextStream));
    const int32_t burst = std::max(64, aaudio_.streamGetFramesPerBurst(nextStream));
    // Cushion of 6 bursts (~40ms) prevents XRun micro-stutters during UI/Wi-Fi/background load
    const int32_t capacity = aaudio_.streamGetBufferCapacityInFrames(nextStream);
    const int32_t targetBuf = std::min(capacity, std::max(burst * 6, 1920));
    if (targetBuf > 0) {
      aaudio_.streamSetBufferSizeInFrames(nextStream, targetBuf);
    }

    outputSampleRate_.store(sr, std::memory_order_release);
    framesPerBurst_.store(burst, std::memory_order_release);
    streamBufferSizeFrames_.store(
        aaudio_.streamGetBufferSizeInFrames(nextStream),
        std::memory_order_release);
    dspEngine_.prepare(static_cast<double>(sr), kMaxCallbackFrames);

    stream_ = nextStream;
    const aaudio_result_t startRes = aaudio_.streamRequestStart(stream_);
    if (startRes != kAAudioOk) {
      LOGE("AAudioStream_requestStart failed (%d)", startRes);
    } else {
      LOGI("AAudio started: sr=%d Hz, burst=%d, buf=%d",
           sr, burst, aaudio_.streamGetBufferSizeInFrames(stream_));
    }
  }

  void closeAudioStream() {
    if (aaudioLoaded_ && stream_) {
      aaudio_.streamRequestStop(stream_);
      aaudio_.streamClose(stream_);
      stream_ = nullptr;
    }
  }

  static void sOpenSlCallback(SLAndroidSimpleBufferQueueItf bq, void* context) {
    static_cast<AndroidAudioPipeline*>(context)->onOpenSlBuffer(bq);
  }

  void onOpenSlBuffer(SLAndroidSimpleBufferQueueItf bq) noexcept {
    constexpr int32_t kSlFrames = 1024;
    onAudioCallback(openslFloatScratch_.data(), kSlFrames);
    auto& dst = openslPcmBuffers_[openslBufIndex_];
    openslBufIndex_ = (openslBufIndex_ + 1) & 1;
    for (size_t i = 0; i < dst.size(); ++i) {
      const float s = std::clamp(openslFloatScratch_[i], -1.0f, 1.0f);
      dst[i] = static_cast<int16_t>(s * 32767.0f);
    }
    (*bq)->Enqueue(bq, dst.data(), static_cast<SLuint32>(dst.size() * sizeof(int16_t)));
  }

  void openOpenSlStream() {
    if (slCreateEngine(&slEngineObj_, 0, nullptr, 0, nullptr, nullptr) != SL_RESULT_SUCCESS) return;
    if ((*slEngineObj_)->Realize(slEngineObj_, SL_BOOLEAN_FALSE) != SL_RESULT_SUCCESS) return;
    if ((*slEngineObj_)->GetInterface(slEngineObj_, SL_IID_ENGINE, &slEngine_) != SL_RESULT_SUCCESS) return;
    if ((*slEngine_)->CreateOutputMix(slEngine_, &slOutputMixObj_, 0, nullptr, nullptr) != SL_RESULT_SUCCESS) return;
    if ((*slOutputMixObj_)->Realize(slOutputMixObj_, SL_BOOLEAN_FALSE) != SL_RESULT_SUCCESS) return;

    SLDataLocator_AndroidSimpleBufferQueue locBq = {SL_DATALOCATOR_ANDROIDSIMPLEBUFFERQUEUE, 2};
    SLDataFormat_PCM fmtPcm = {
        SL_DATAFORMAT_PCM, 2, SL_SAMPLINGRATE_48, SL_PCMSAMPLEFORMAT_FIXED_16,
        SL_PCMSAMPLEFORMAT_FIXED_16, SL_SPEAKER_FRONT_LEFT | SL_SPEAKER_FRONT_RIGHT,
        SL_BYTEORDER_LITTLEENDIAN};
    SLDataSource audioSrc = {&locBq, &fmtPcm};
    SLDataLocator_OutputMix locOut = {SL_DATALOCATOR_OUTPUTMIX, slOutputMixObj_};
    SLDataSink audioSnk = {&locOut, nullptr};
    const SLInterfaceID ids[1] = {SL_IID_BUFFERQUEUE};
    const SLboolean req[1] = {SL_BOOLEAN_TRUE};
    if ((*slEngine_)->CreateAudioPlayer(slEngine_, &slPlayerObj_, &audioSrc, &audioSnk, 1, ids, req) != SL_RESULT_SUCCESS) return;
    if ((*slPlayerObj_)->Realize(slPlayerObj_, SL_BOOLEAN_FALSE) != SL_RESULT_SUCCESS) return;
    if ((*slPlayerObj_)->GetInterface(slPlayerObj_, SL_IID_PLAY, &slPlayer_) != SL_RESULT_SUCCESS) return;
    if ((*slPlayerObj_)->GetInterface(slPlayerObj_, SL_IID_BUFFERQUEUE, &slBufferQueue_) != SL_RESULT_SUCCESS) return;
    (*slBufferQueue_)->RegisterCallback(slBufferQueue_, sOpenSlCallback, this);

    outputSampleRate_.store(48000, std::memory_order_release);
    framesPerBurst_.store(1024, std::memory_order_release);
    dspEngine_.prepare(48000.0, kMaxCallbackFrames);

    (*slPlayer_)->SetPlayState(slPlayer_, SL_PLAYSTATE_PLAYING);
    onOpenSlBuffer(slBufferQueue_);
    onOpenSlBuffer(slBufferQueue_);
    LOGI("OpenSL ES fallback stream started @ 48000 Hz");
  }

  void closeOpenSlStream() {
    if (slPlayer_) (*slPlayer_)->SetPlayState(slPlayer_, SL_PLAYSTATE_STOPPED);
    if (slPlayerObj_) { (*slPlayerObj_)->Destroy(slPlayerObj_); slPlayerObj_ = nullptr; slPlayer_ = nullptr; slBufferQueue_ = nullptr; }
    if (slOutputMixObj_) { (*slOutputMixObj_)->Destroy(slOutputMixObj_); slOutputMixObj_ = nullptr; }
    if (slEngineObj_) { (*slEngineObj_)->Destroy(slEngineObj_); slEngineObj_ = nullptr; slEngine_ = nullptr; }
  }

  void closeExtractorAndCodec(AMediaExtractor*& extractor, AMediaCodec*& codec) {
    if (codec) {
      AMediaCodec_stop(codec);
      AMediaCodec_delete(codec);
      codec = nullptr;
    }
    if (extractor) {
      AMediaExtractor_delete(extractor);
      extractor = nullptr;
    }
  }

  void pushResampledStereo(
      const float* inStereo,
      int32_t inFrames,
      int32_t srcSr,
      int32_t dstSr,
      std::vector<float>& outChunk,
      double& phase,
      float histL[2],
      float histR[2],
      bool& hasPrev) {
    if (inFrames <= 0) return;
    if (srcSr == dstSr) {
      size_t offset = 0;
      const size_t totalFloats = static_cast<size_t>(inFrames * 2);
      while (offset < totalFloats && !shuttingDown_.load(std::memory_order_acquire)) {
        {
          std::lock_guard<std::mutex> lock(cmdMutex_);
          if (cmdLoad_ || cmdStop_ || cmdSeekMs_ >= 0) return;
        }
        const size_t written = writeRing().write(inStereo + offset, totalFloats - offset);
        offset += written;
        if (offset < totalFloats) {
          std::this_thread::sleep_for(std::chrono::milliseconds(4));
        }
      }
      return;
    }

    if (!hasPrev) {
      histL[0] = inStereo[0];
      histR[0] = inStereo[1];
      histL[1] = inStereo[0];
      histR[1] = inStereo[1];
      hasPrev = true;
    }

    const double step = static_cast<double>(srcSr) / static_cast<double>(dstSr);
    outChunk.clear();

    auto sampleL = [&](int idx) noexcept -> float {
      if (idx == -2) return histL[0];
      if (idx == -1) return histL[1];
      const int clamped = std::clamp(idx, 0, inFrames - 1);
      return inStereo[clamped * 2];
    };
    auto sampleR = [&](int idx) noexcept -> float {
      if (idx == -2) return histR[0];
      if (idx == -1) return histR[1];
      const int clamped = std::clamp(idx, 0, inFrames - 1);
      return inStereo[clamped * 2 + 1];
    };
    auto catmull = [](float y0, float y1, float y2, float y3, float t) noexcept {
      const float t2 = t * t;
      const float t3 = t2 * t;
      return 0.5f * ((2.0f * y1) +
                     (-y0 + y2) * t +
                     (2.0f * y0 - 5.0f * y1 + 4.0f * y2 - y3) * t2 +
                     (-y0 + 3.0f * y1 - 3.0f * y2 + y3) * t3);
    };

    // High-purity 4-point Catmull-Rom cubic interpolation avoids linear aliasing on 44.1k->48k music
    const double limit = static_cast<double>(inFrames - 2);
    while (phase < limit) {
      const int idx1 = static_cast<int>(std::floor(phase));
      const float t = static_cast<float>(phase - idx1);
      outChunk.push_back(catmull(sampleL(idx1 - 1), sampleL(idx1), sampleL(idx1 + 1), sampleL(idx1 + 2), t));
      outChunk.push_back(catmull(sampleR(idx1 - 1), sampleR(idx1), sampleR(idx1 + 1), sampleR(idx1 + 2), t));
      phase += step;
    }

    phase -= static_cast<double>(inFrames);
    if (inFrames >= 2) {
      histL[0] = inStereo[(inFrames - 2) * 2];
      histR[0] = inStereo[(inFrames - 2) * 2 + 1];
      histL[1] = inStereo[(inFrames - 1) * 2];
      histR[1] = inStereo[(inFrames - 1) * 2 + 1];
    } else {
      histL[0] = histL[1];
      histR[0] = histR[1];
      histL[1] = inStereo[0];
      histR[1] = inStereo[1];
    }

    size_t offset = 0;
    while (offset < outChunk.size() && !shuttingDown_.load(std::memory_order_acquire)) {
      {
        std::lock_guard<std::mutex> lock(cmdMutex_);
        if (cmdLoad_ || cmdStop_ || cmdSeekMs_ >= 0) return;
      }
      const size_t written = writeRing().write(outChunk.data() + offset, outChunk.size() - offset);
      offset += written;
      if (offset < outChunk.size()) {
        std::this_thread::sleep_for(std::chrono::milliseconds(4));
      }
    }
  }

  void decoderLoop() {
    AMediaExtractor* extractor = nullptr;
    AMediaCodec* codec = nullptr;
    int activeFd = -1;

    int32_t srcSampleRate = 48000;
    int32_t srcChannels = 2;
    int32_t pcmEncoding = 2;  // 2 = PCM_16BIT, 4 = PCM_FLOAT
    bool inputEos = false;
    bool outputEos = false;

    double resamplePhase = 0.0;
    float histL[2] = {0.0f, 0.0f};
    float histR[2] = {0.0f, 0.0f};
    bool hasPrev = false;

    std::vector<float> stereoScratch;
    std::vector<float> resampledScratch;
    bool trimmingLeadingSilence = false;
    int32_t leadingTrimmedFrames = 0;

    auto releaseSource = [&](bool clearAudioBuffers) {
      closeExtractorAndCodec(extractor, codec);
      if (activeFd >= 0) {
        close(activeFd);
        activeFd = -1;
      }
      inputEos = false;
      outputEos = false;
      hasActiveSource_.store(false, std::memory_order_release);
      decoderEof_.store(false, std::memory_order_release);
      if (clearAudioBuffers) {
        ringBuffer_.clear();
        crossfadeRing_.clear();
        crossfadeRemainingFrames_.store(0, std::memory_order_release);
        activeDeckIndex_.store(0, std::memory_order_release);
        writeDeckIndex_.store(0, std::memory_order_release);
        gaplessPendingBoundaryFrames_.store(0, std::memory_order_release);
      }
      resamplePhase = 0.0;
      hasPrev = false;
      trimmingLeadingSilence = false;
      leadingTrimmedFrames = 0;
    };

    while (!shuttingDown_.load(std::memory_order_acquire)) {
      if (streamRestartRequested_.exchange(false, std::memory_order_acq_rel)) {
        closeAudioStream();
        openAudioStream();
      }

      int nextFd = -1;
      int64_t nextLen = 0;
      bool doLoad = false;
      bool doCrossfade = false;
      int32_t crossfadeMs = 0;
      bool isGaplessHandoff = false;
      bool autoPlay = false;
      bool doStop = false;
      int64_t seekMs = -1;

      {
        std::unique_lock<std::mutex> lock(cmdMutex_);
        if (receiverMode_.load(std::memory_order_acquire)) {
          if (!cmdLoad_ && !cmdStop_ && cmdSeekMs_ < 0) {
            cmdCv_.wait_for(lock, std::chrono::milliseconds(150));
          }
        } else if (!cmdLoad_ && !cmdStop_ && cmdSeekMs_ < 0 &&
            (!codec || outputEos || writeRing().availableWrite() < 4096)) {
          cmdCv_.wait_for(lock, std::chrono::milliseconds(15));
        }
        if (cmdStop_) {
          doStop = true;
          cmdStop_ = false;
        }
        if (cmdLoad_) {
          doLoad = true;
          cmdLoad_ = false;
          doCrossfade = cmdCrossfadeLoad_;
          crossfadeMs = cmdCrossfadeMs_;
          cmdCrossfadeLoad_ = false;
          cmdCrossfadeMs_ = 0;
          nextFd = pendingFd_;
          nextLen = pendingLength_;
          autoPlay = cmdAutoPlay_;
          pendingFd_ = -1;
        }
        if (cmdSeekMs_ >= 0) {
          seekMs = cmdSeekMs_;
          cmdSeekMs_ = -1;
        }
      }

      if (shuttingDown_.load(std::memory_order_acquire)) break;

      if (receiverMode_.load(std::memory_order_acquire)) {
        // Close any lingering local media decoder WITHOUT wiping receiverMode_'s ringBuffer_.
        if (doStop || !decoderIdle_.load(std::memory_order_relaxed) ||
            extractor != nullptr || codec != nullptr || activeFd >= 0) {
          releaseSource(false);
          decoderIdle_.store(true, std::memory_order_release);
        }
        continue;
      }

      if (doStop) {
        releaseSource(true);
      }
      decoderIdle_.store(false, std::memory_order_release);

      // Automatic Gapless Transition: consume pre-queued next track at decoder EOF without clearing buffer!
      if (!doLoad && outputEos && gaplessEnabled_.load(std::memory_order_acquire)) {
        std::lock_guard<std::mutex> lock(cmdMutex_);
        if (queuedNextFd_ >= 0) {
          nextFd = queuedNextFd_;
          nextLen = queuedNextLength_;
          queuedNextFd_ = -1;
          queuedNextLength_ = 0;
          doLoad = true;
          isGaplessHandoff = true;
          autoPlay = true;
        }
      }

      if (doLoad && nextFd >= 0) {
        if (doCrossfade) {
          // Flip incoming writes to alternate ring buffer while outgoing tail fades seamlessly
          const int32_t prevDeck = activeDeckIndex_.load(std::memory_order_acquire);
          const int32_t nextDeck = 1 - prevDeck;
          releaseSource(false);
          writeDeckIndex_.store(nextDeck, std::memory_order_release);
          (nextDeck == 0 ? ringBuffer_ : crossfadeRing_).clear();
          const int32_t sr = std::max(8000, outputSampleRate_.load(std::memory_order_acquire));
          crossfadeTotalFrames_ = (static_cast<int64_t>(sr) * crossfadeMs) / 1000LL;
          activeDeckIndex_.store(nextDeck, std::memory_order_release);
          crossfadeRemainingFrames_.store(crossfadeTotalFrames_, std::memory_order_release);
        } else if (isGaplessHandoff) {
          const int64_t bufferedFramesBeforeNext =
              static_cast<int64_t>(writeRing().availableRead() / kChannels);
          gaplessPendingBoundaryFrames_.store(
              std::max<int64_t>(1, bufferedFramesBeforeNext),
              std::memory_order_release);
          releaseSource(false);
        } else {
          releaseSource(true);
        }

        activeFd = nextFd;
        trimmingLeadingSilence = gaplessEnabled_.load(std::memory_order_acquire);
        leadingTrimmedFrames = 0;
        extractor = AMediaExtractor_new();
        media_status_t status = AMediaExtractor_setDataSourceFd(
            extractor, activeFd, 0, nextLen);

        if (status != AMEDIA_OK) {
          LOGE("AMediaExtractor_setDataSourceFd failed: %d", status);
          releaseSource(!isGaplessHandoff);
          continue;
        }

        const size_t trackCount = AMediaExtractor_getTrackCount(extractor);
        int audioTrackIdx = -1;
        const char* mime = nullptr;
        AMediaFormat* selectedFmt = nullptr;

        for (size_t i = 0; i < trackCount; ++i) {
          AMediaFormat* fmt = AMediaExtractor_getTrackFormat(extractor, i);
          const char* trackMime = nullptr;
          if (fmt && AMediaFormat_getString(fmt, AMEDIAFORMAT_KEY_MIME, &trackMime) &&
              trackMime && std::strncmp(trackMime, "audio/", 6) == 0) {
            audioTrackIdx = static_cast<int>(i);
            mime = trackMime;
            selectedFmt = fmt;
            break;
          }
          if (fmt) AMediaFormat_delete(fmt);
        }

        if (audioTrackIdx < 0 || !selectedFmt || !mime) {
          LOGE("No audio track found in media source");
          if (selectedFmt) AMediaFormat_delete(selectedFmt);
          releaseSource(!isGaplessHandoff);
          continue;
        }

        AMediaExtractor_selectTrack(extractor, static_cast<size_t>(audioTrackIdx));
        int64_t durUs = 0;
        int64_t parsedDurMs = 0;
        if (AMediaFormat_getInt64(selectedFmt, AMEDIAFORMAT_KEY_DURATION, &durUs)) {
          parsedDurMs = std::max<int64_t>(0, durUs / 1000);
        }
        if (isGaplessHandoff) {
          gaplessNextDurationMs_.store(parsedDurMs, std::memory_order_release);
        } else {
          durationMs_.store(parsedDurMs, std::memory_order_release);
        }
        AMediaFormat_getInt32(selectedFmt, AMEDIAFORMAT_KEY_SAMPLE_RATE, &srcSampleRate);
        AMediaFormat_getInt32(selectedFmt, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &srcChannels);
        int32_t enc = 2;
        if (AMediaFormat_getInt32(selectedFmt, "pcm-encoding", &enc)) {
          pcmEncoding = enc;
        } else {
          pcmEncoding = 2;
        }

        codec = AMediaCodec_createDecoderByType(mime);
        if (!codec) {
          LOGE("AMediaCodec_createDecoderByType failed for %s", mime);
          AMediaFormat_delete(selectedFmt);
          releaseSource(!isGaplessHandoff);
          continue;
        }

        if (AMediaCodec_configure(codec, selectedFmt, nullptr, nullptr, 0) != AMEDIA_OK ||
            AMediaCodec_start(codec) != AMEDIA_OK) {
          LOGE("AMediaCodec configure/start failed for %s", mime);
          AMediaFormat_delete(selectedFmt);
          releaseSource(!isGaplessHandoff);
          continue;
        }
        AMediaFormat_delete(selectedFmt);

        if (!isGaplessHandoff) {
          seekBaseUs_.store(0, std::memory_order_release);
          framesPlayedSinceSeek_.store(0, std::memory_order_release);
        }
        hasActiveSource_.store(true, std::memory_order_release);
        completed_.store(false, std::memory_order_release);
        playing_.store(autoPlay, std::memory_order_release);
      }

      if (!extractor || !codec) {
        continue;
      }

      if (seekMs >= 0) {
        AMediaCodec_flush(codec);
        AMediaExtractor_seekTo(extractor, seekMs * 1000, AMEDIAEXTRACTOR_SEEK_CLOSEST_SYNC);
        const int64_t actualUs = AMediaExtractor_getSampleTime(extractor);
        seekBaseUs_.store(actualUs >= 0 ? actualUs : seekMs * 1000, std::memory_order_release);
        framesPlayedSinceSeek_.store(0, std::memory_order_release);
        writeRing().clear();
        crossfadeRemainingFrames_.store(0, std::memory_order_release);
        inputEos = false;
        outputEos = false;
        decoderEof_.store(false, std::memory_order_release);
        resamplePhase = 0.0;
        hasPrev = false;
      }

      if (outputEos) {
        continue;
      }

      // 1. Feed compressed packets into codec input queue
      if (!inputEos) {
        const ssize_t inIdx = AMediaCodec_dequeueInputBuffer(codec, 2000);
        if (inIdx >= 0) {
          size_t bufSize = 0;
          uint8_t* inBuf = AMediaCodec_getInputBuffer(
              codec, static_cast<size_t>(inIdx), &bufSize);
          if (inBuf) {
            const ssize_t sampleSize = AMediaExtractor_readSampleData(extractor, inBuf, bufSize);
            if (sampleSize < 0) {
              AMediaCodec_queueInputBuffer(
                  codec, static_cast<size_t>(inIdx), 0, 0, 0, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
              inputEos = true;
            } else {
              const int64_t ptsUs = AMediaExtractor_getSampleTime(extractor);
              AMediaCodec_queueInputBuffer(
                  codec,
                  static_cast<size_t>(inIdx),
                  0,
                  static_cast<size_t>(sampleSize),
                  ptsUs >= 0 ? static_cast<uint64_t>(ptsUs) : 0ULL,
                  0);
              AMediaExtractor_advance(extractor);
            }
          }
        }
      }

      // 2. Drain decoded PCM buffers and push into lock-free ring buffer
      AMediaCodecBufferInfo info{};
      const ssize_t outIdx = AMediaCodec_dequeueOutputBuffer(codec, &info, 4000);
      if (outIdx >= 0) {
        if (info.size > 0) {
          size_t outBufSize = 0;
          uint8_t* outBuf = AMediaCodec_getOutputBuffer(
              codec, static_cast<size_t>(outIdx), &outBufSize);
          if (outBuf) {
            const uint8_t* pcmPtr = outBuf + info.offset;
            const int32_t ch = std::max(1, srcChannels);
            const int32_t bytesPerSample = (pcmEncoding == 4) ? 4 : 2;
            const int32_t frames = info.size / (ch * bytesPerSample);
            if (frames > 0) {
              stereoScratch.resize(static_cast<size_t>(frames * 2));
              if (pcmEncoding == 4) {
                const float* fPtr = reinterpret_cast<const float*>(pcmPtr);
                for (int32_t f = 0; f < frames; ++f) {
                  const float l = fPtr[f * ch];
                  const float r = ch > 1 ? fPtr[f * ch + 1] : l;
                  stereoScratch[f * 2] = l;
                  stereoScratch[f * 2 + 1] = r;
                }
              } else {
                const int16_t* sPtr = reinterpret_cast<const int16_t*>(pcmPtr);
                constexpr float kInv32768 = 1.0f / 32768.0f;
                for (int32_t f = 0; f < frames; ++f) {
                  const float l = static_cast<float>(sPtr[f * ch]) * kInv32768;
                  const float r = ch > 1 ? static_cast<float>(sPtr[f * ch + 1]) * kInv32768 : l;
                  stereoScratch[f * 2] = l;
                  stereoScratch[f * 2 + 1] = r;
                }
              }

              int32_t startFrame = 0;
              if (trimmingLeadingSilence) {
                constexpr float kSilenceThreshold = 0.00125f; // ~ -58 dBFS
                constexpr int32_t kMaxTrimFrames = 72000;
                while (startFrame < frames && leadingTrimmedFrames < kMaxTrimFrames) {
                  if (std::abs(stereoScratch[startFrame * 2]) > kSilenceThreshold ||
                      std::abs(stereoScratch[startFrame * 2 + 1]) > kSilenceThreshold) {
                    trimmingLeadingSilence = false;
                    break;
                  }
                  ++startFrame;
                  ++leadingTrimmedFrames;
                }
                if (leadingTrimmedFrames >= kMaxTrimFrames) {
                  trimmingLeadingSilence = false;
                }
              }

              const int32_t emitFrames = frames - startFrame;
              if (emitFrames > 0) {
                pushResampledStereo(
                    stereoScratch.data() + startFrame * 2,
                    emitFrames,
                    std::max(8000, srcSampleRate),
                    std::max(8000, outputSampleRate_.load(std::memory_order_acquire)),
                    resampledScratch,
                    resamplePhase,
                    histL,
                    histR,
                    hasPrev);
              }
            }
          }
        }
        AMediaCodec_releaseOutputBuffer(codec, static_cast<size_t>(outIdx), false);
        if ((info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) != 0) {
          outputEos = true;
          decoderEof_.store(true, std::memory_order_release);
        }
      } else if (outIdx == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
        AMediaFormat* outFmt = AMediaCodec_getOutputFormat(codec);
        if (outFmt) {
          AMediaFormat_getInt32(outFmt, AMEDIAFORMAT_KEY_SAMPLE_RATE, &srcSampleRate);
          AMediaFormat_getInt32(outFmt, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &srcChannels);
          int32_t enc = 2;
          if (AMediaFormat_getInt32(outFmt, "pcm-encoding", &enc)) {
            pcmEncoding = enc;
          }
          AMediaFormat_delete(outFmt);
        }
      }
    }

    releaseSource(true);
  }

  desibeats::DspEngine dspEngine_;
  desibeats::LockFreePcmRingBuffer ringBuffer_;
  desibeats::LockFreePcmRingBuffer crossfadeRing_;
  desibeats::LockFreePcmRingBuffer hostTapRing_;
  std::vector<float> hostDelayBuf_;
  desibeats::LockFreePcmRingBuffer diagStage3Ring_;
  std::vector<float> callbackScratch_;
  std::vector<float> crossfadeScratch_;
  std::vector<float> rateWorkBuf_;

  AAudioApi aaudio_{};
  bool aaudioLoaded_{false};
  AAudioStream* stream_{nullptr};

  SLObjectItf slEngineObj_{nullptr};
  SLEngineItf slEngine_{nullptr};
  SLObjectItf slOutputMixObj_{nullptr};
  SLObjectItf slPlayerObj_{nullptr};
  SLPlayItf slPlayer_{nullptr};
  SLAndroidSimpleBufferQueueItf slBufferQueue_{nullptr};
  std::vector<float> openslFloatScratch_;
  std::vector<int16_t> openslPcmBuffers_[2];
  std::vector<float> receiverConvScratch_;
  int openslBufIndex_{0};

  std::atomic<int32_t> outputSampleRate_{48000};
  std::atomic<int32_t> framesPerBurst_{192};
  std::atomic<bool> playing_{false};
  std::atomic<bool> completed_{false};
  std::atomic<bool> decoderEof_{false};
  std::atomic<bool> shuttingDown_{false};
  std::atomic<bool> hasActiveSource_{false};
  std::atomic<bool> streamRestartRequested_{false};
  std::atomic<bool> receiverMode_{false};
  std::atomic<bool> decoderIdle_{true};
  std::atomic<bool> hostTapEnabled_{false};
  std::atomic<bool> hostTapResetRequested_{false};
  std::atomic<int32_t> hostDelayTargetMs_{0};
  std::atomic<bool> hostDelayClearRequested_{false};
  size_t hostDelayWritePos_{0};
  float hostDelayFade_{0.0f};
  std::atomic<bool> diagCaptureEnabled_{false};
  std::atomic<bool> diagStage3ResetRequested_{false};
  std::atomic<bool> gaplessEnabled_{true};

  std::atomic<uint64_t> hostTapWriteCount_{0};
  std::atomic<uint64_t> hostTapDropCount_{0};
  std::atomic<uint64_t> recvUnderrunCount_{0};
  std::atomic<uint64_t> callbackCount_{0};
  std::atomic<uint64_t> callbackTotalNs_{0};
  std::atomic<uint64_t> callbackMaxNs_{0};
  std::atomic<uint64_t> callbackDeadlineMisses_{0};
  std::atomic<uint32_t> recvMinOccupancyMs_{999999};
  std::atomic<uint32_t> recvMaxOccupancyMs_{0};
  std::atomic<int32_t> streamBufferSizeFrames_{0};

  std::atomic<int32_t> activeDeckIndex_{0};
  std::atomic<int32_t> writeDeckIndex_{0};
  std::atomic<int64_t> crossfadeRemainingFrames_{0};
  int64_t crossfadeTotalFrames_{0};
  std::atomic<int64_t> gaplessPendingBoundaryFrames_{0};
  std::atomic<int64_t> gaplessNextDurationMs_{0};
  std::atomic<int32_t> gaplessAdvancedCount_{0};

  std::atomic<float> playbackSpeed_{1.0f};
  std::atomic<float> driftRatio_{1.0f};
  double ratePhase_{0.0};
  size_t rateBufferedFrames_{0};
  bool rateWasActive_{false};
  double recvResamplePhase_{0.0};
  float recvPrevL_{0.0f};
  float recvPrevR_{0.0f};
  bool recvHasPrev_{false};
  float lastDryL_{0.0f};
  float lastDryR_{0.0f};
  bool inUnderrun_{false};

  std::atomic<int64_t> durationMs_{0};
  std::atomic<int64_t> seekBaseUs_{0};
  std::atomic<uint64_t> framesPlayedSinceSeek_{0};
  std::atomic<int64_t> lastTappedPosMs_{0};

  std::atomic<float> targetDuckGain_{1.0f};
  float currentDuckGain_{1.0f};
  std::atomic<float> targetSleepGain_{1.0f};
  float currentSleepGain_{1.0f};
  std::atomic<float> targetReceiverGain_{1.0f};
  float currentReceiverGain_{1.0f};
  std::atomic<int32_t> speakerChannelMode_{0};

  std::mutex receiverPushMutex_;
  std::mutex cmdMutex_;
  std::condition_variable cmdCv_;
  bool cmdLoad_{false};
  bool cmdCrossfadeLoad_{false};
  int32_t cmdCrossfadeMs_{0};
  bool cmdAutoPlay_{false};
  bool cmdStop_{false};
  int pendingFd_{-1};
  int64_t pendingLength_{0};
  int queuedNextFd_{-1};
  int64_t queuedNextLength_{0};
  int64_t cmdSeekMs_{-1};
  std::thread decoderThread_;
};

}  // namespace

extern "C" {

JNIEXPORT jlong JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeCreate(
    JNIEnv* /*env*/,
    jobject /*thiz*/) {
  auto* pipeline = new AndroidAudioPipeline();
  return reinterpret_cast<jlong>(pipeline);
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeDestroy(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* pipeline = reinterpret_cast<AndroidAudioPipeline*>(handle);
  delete pipeline;
}

JNIEXPORT jlong JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeGetDspHandle(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* pipeline = reinterpret_cast<AndroidAudioPipeline*>(handle);
  if (!pipeline) return 0;
  return reinterpret_cast<jlong>(static_cast<DspEngineHandle>(pipeline->dspHandle()));
}

JNIEXPORT jboolean JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeOpenFd(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jint fd,
    jlong lengthBytes,
    jboolean autoPlay) {
  auto* pipeline = reinterpret_cast<AndroidAudioPipeline*>(handle);
  if (!pipeline) return JNI_FALSE;
  return pipeline->openFd(fd, lengthBytes, autoPlay == JNI_TRUE) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativePlay(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return (p && p->play()) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativePause(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) p->pause();
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSeekTo(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jlong positionMs) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) p->seekTo(positionMs);
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeStop(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) p->stop();
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetDucking(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jboolean ducked) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setDucking(ducked == JNI_TRUE);
  }
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeRequestStreamRestart(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->requestStreamRestart();
  }
}

JNIEXPORT jlong JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeGetPositionMs(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return p ? static_cast<jlong>(p->positionMs()) : 0;
}

JNIEXPORT jlong JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeGetDurationMs(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return p ? static_cast<jlong>(p->durationMs()) : 0;
}

JNIEXPORT jboolean JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeIsPlaying(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return (p && p->isPlaying()) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeIsCompleted(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return (p && p->isCompleted()) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jint JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeGetSampleRate(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return p ? static_cast<jint>(p->outputSampleRate()) : 48000;
}

JNIEXPORT jint JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeGetFramesPerBurst(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return p ? static_cast<jint>(p->framesPerBurst()) : 192;
}

JNIEXPORT jint JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeGetXRunCount(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return p ? static_cast<jint>(p->xrunCount()) : 0;
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetPlaybackSpeed(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jfloat speed) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setPlaybackSpeed(speed);
  }
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetDriftRatio(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jfloat ratio) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setDriftCorrectionRatio(ratio);
  }
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetHostTapEnabled(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jboolean enabled) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setHostTapEnabled(enabled == JNI_TRUE);
  }
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetHostSyncDelayMs(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jint delayMs) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setHostSyncDelayMs(delayMs);
  }
}

JNIEXPORT jint JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeReadHostTapPcm16(
    JNIEnv* env,
    jobject /*thiz*/,
    jlong handle,
    jshortArray outPcm,
    jint maxFrames,
    jlongArray outPosMs) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  if (!p || !outPcm || maxFrames <= 0) return 0;
  const jsize cap = env->GetArrayLength(outPcm);
  const int32_t safeFrames = std::min(static_cast<int32_t>(maxFrames), static_cast<int32_t>(cap / 2));
  if (safeFrames <= 0) return 0;
  jshort* dst = env->GetShortArrayElements(outPcm, nullptr);
  if (!dst) return 0;
  int64_t posMs = 0;
  const int32_t readFrames = p->readHostTapPcm16(reinterpret_cast<int16_t*>(dst), safeFrames, &posMs);
  env->ReleaseShortArrayElements(outPcm, dst, 0);
  if (outPosMs && env->GetArrayLength(outPosMs) >= 1) {
    jlong jpos = static_cast<jlong>(posMs);
    env->SetLongArrayRegion(outPosMs, 0, 1, &jpos);
  }
  return static_cast<jint>(readFrames);
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeEnterReceiverMode(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jboolean autoPlay) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->enterReceiverMode(autoPlay == JNI_TRUE);
  }
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeResetReceiverBuffer(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jlong positionMs) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->resetReceiverBuffer(positionMs);
  }
}

JNIEXPORT jint JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativePushReceiverPcm16(
    JNIEnv* env,
    jobject /*thiz*/,
    jlong handle,
    jshortArray pcm,
    jint frameCount,
    jint srcSampleRate,
    jlong positionMs) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  if (!p || !pcm || frameCount <= 0) return 0;
  const jsize len = env->GetArrayLength(pcm);
  const int32_t safeFrames = std::min(static_cast<int32_t>(frameCount), static_cast<int32_t>(len / 2));
  if (safeFrames <= 0) return 0;
  jshort* src = env->GetShortArrayElements(pcm, nullptr);
  if (!src) return 0;
  const int32_t pushed = p->pushReceiverPcm16(
      reinterpret_cast<const int16_t*>(src),
      safeFrames,
      srcSampleRate,
      positionMs);
  env->ReleaseShortArrayElements(pcm, src, JNI_ABORT);
  return static_cast<jint>(pushed);
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeExitReceiverMode(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->exitReceiverMode();
  }
}

JNIEXPORT jint JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeGetReceiverBufferedMs(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return p ? static_cast<jint>(p->receiverBufferedMs()) : 0;
}

JNIEXPORT jint JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeGetStreamOutputBufferMs(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return p ? static_cast<jint>(p->streamOutputBufferMs()) : 40;
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetReceiverVolume(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jfloat gain) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setReceiverVolume(gain);
  }
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetSpeakerChannelMode(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jint mode) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setSpeakerChannelMode(mode);
  }
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetGaplessEnabled(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jboolean enabled) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setGaplessEnabled(enabled == JNI_TRUE);
  }
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetSleepFadeGain(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jfloat gain) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setSleepFadeGain(gain);
  }
}

JNIEXPORT jboolean JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeQueueNextFd(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jint fd,
    jlong lengthBytes) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  if (!p) return JNI_FALSE;
  return p->queueNextFd(fd, lengthBytes) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeCrossfadeToFd(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jint fd,
    jlong lengthBytes,
    jint crossfadeMs) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  if (!p) return JNI_FALSE;
  return p->crossfadeToFd(fd, lengthBytes, crossfadeMs) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jint JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeGetGaplessAdvancedCount(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  return p ? static_cast<jint>(p->gaplessAdvancedCount()) : 0;
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeSetPcmDiagnosticsEnabled(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle,
    jboolean enabled) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) {
    p->setDiagCaptureEnabled(enabled == JNI_TRUE);
  }
}

JNIEXPORT jint JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeReadDiagStage3Pcm16(
    JNIEnv* env,
    jobject /*thiz*/,
    jlong handle,
    jshortArray outPcm,
    jint maxFrames) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  if (!p || !outPcm || maxFrames <= 0) return 0;
  const jsize arrLen = env->GetArrayLength(outPcm);
  const jint safeFrames = std::min<jint>(maxFrames, arrLen / kChannels);
  if (safeFrames <= 0) return 0;
  jshort* dst = env->GetShortArrayElements(outPcm, nullptr);
  if (!dst) return 0;
  const int32_t readFrames =
      p->readDiagStage3Pcm16(reinterpret_cast<int16_t*>(dst), safeFrames);
  env->ReleaseShortArrayElements(outPcm, dst, 0);
  return static_cast<jint>(readFrames);
}

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativeReadPipelineTelemetry(
    JNIEnv* env,
    jobject /*thiz*/,
    jlong handle,
    jlongArray out12) {
  auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle);
  if (!p || !out12 || env->GetArrayLength(out12) < 12) return;
  jlong* dst = env->GetLongArrayElements(out12, nullptr);
  if (!dst) return;
  static_assert(sizeof(jlong) == sizeof(int64_t), "jlong must be 64-bit");
  p->readTelemetry(reinterpret_cast<int64_t*>(dst));
  env->ReleaseLongArrayElements(out12, dst, 0);
}

}  // extern "C"

#endif  // __ANDROID__
