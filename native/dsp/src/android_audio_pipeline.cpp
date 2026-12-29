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
#undef LOAD_SYM
    return true;
  }
};

constexpr int32_t kChannels = 2;
constexpr int32_t kMaxCallbackFrames = 4096;
constexpr size_t kRingCapacityFloats = 262144;  // ~2.7s stereo @ 48 kHz (power of 2)

class AndroidAudioPipeline {
 public:
  AndroidAudioPipeline()
      : dspEngine_(48000.0, kMaxCallbackFrames),
        ringBuffer_(kRingCapacityFloats),
        callbackScratch_(kMaxCallbackFrames * kChannels, 0.0f),
        openslFloatScratch_(1024 * kChannels, 0.0f) {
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
      pendingFd_ = dupFd;
      pendingLength_ = resolvedLength;
      cmdLoad_ = true;
      cmdAutoPlay_ = autoPlay;
      cmdSeekMs_ = -1;
      cmdStop_ = false;
    }
    completed_.store(false, std::memory_order_release);
    durationMs_.store(0, std::memory_order_release);
    seekBaseUs_.store(0, std::memory_order_release);
    framesPlayedSinceSeek_.store(0, std::memory_order_release);
    cmdCv_.notify_all();
    return true;
  }

  void play() {
    if (completed_.load(std::memory_order_acquire)) {
      seekTo(0);
    }
    playing_.store(true, std::memory_order_release);
    cmdCv_.notify_all();
  }

  void pause() {
    playing_.store(false, std::memory_order_release);
  }

  void seekTo(int64_t positionMs) {
    const int64_t clamped = std::max<int64_t>(0, positionMs);
    {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      cmdSeekMs_ = clamped;
    }
    completed_.store(false, std::memory_order_release);
    cmdCv_.notify_all();
  }

  void stop() {
    playing_.store(false, std::memory_order_release);
    {
      std::lock_guard<std::mutex> lock(cmdMutex_);
      cmdStop_ = true;
      cmdLoad_ = false;
      if (pendingFd_ >= 0) {
        close(pendingFd_);
        pendingFd_ = -1;
      }
    }
    completed_.store(false, std::memory_order_release);
    cmdCv_.notify_all();
  }

  void setDucking(bool ducked) noexcept {
    targetDuckGain_.store(ducked ? 0.25f : 1.0f, std::memory_order_release);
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

  // Real-time audio thread: strictly wait-free, zero allocations, zero locks.
  aaudio_data_callback_result_t onAudioCallback(
      float* outputInterleaved,
      int32_t numFrames) noexcept {
    const int32_t safeFrames = std::min(numFrames, kMaxCallbackFrames);
    const size_t floatsNeeded = static_cast<size_t>(safeFrames * kChannels);

    float* dry = callbackScratch_.data();
    size_t readFloats = 0;

    if (playing_.load(std::memory_order_acquire)) {
      readFloats = ringBuffer_.read(dry, floatsNeeded);
      if (readFloats < floatsNeeded) {
        std::memset(dry + readFloats, 0, (floatsNeeded - readFloats) * sizeof(float));
        if (decoderEof_.load(std::memory_order_acquire) && ringBuffer_.availableRead() == 0) {
          playing_.store(false, std::memory_order_release);
          completed_.store(true, std::memory_order_release);
        }
      }
      const uint64_t framesAdvanced = static_cast<uint64_t>(readFloats / kChannels);
      framesPlayedSinceSeek_.fetch_add(framesAdvanced, std::memory_order_relaxed);
    } else {
      std::memset(dry, 0, floatsNeeded * sizeof(float));
    }

    const float targetDuck = targetDuckGain_.load(std::memory_order_relaxed);
    if (std::abs(targetDuck - currentDuckGain_) > 1.0e-4f || targetDuck < 0.999f) {
      for (size_t i = 0; i < floatsNeeded; i += 2) {
        currentDuckGain_ += (targetDuck - currentDuckGain_) * 0.002f;
        dry[i] *= currentDuckGain_;
        dry[i + 1] *= currentDuckGain_;
      }
    }

    dspEngine_.processInterleaved(dry, outputInterleaved, safeFrames, kChannels);

    if (numFrames > safeFrames) {
      const size_t rem = static_cast<size_t>((numFrames - safeFrames) * kChannels);
      std::memset(outputInterleaved + floatsNeeded, 0, rem * sizeof(float));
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
    // Double-burst buffer minimizes glitches while keeping low latency
    const int32_t capacity = aaudio_.streamGetBufferCapacityInFrames(nextStream);
    const int32_t targetBuf = std::min(capacity, burst * 2);
    if (targetBuf > 0) {
      aaudio_.streamSetBufferSizeInFrames(nextStream, targetBuf);
    }

    outputSampleRate_.store(sr, std::memory_order_release);
    framesPerBurst_.store(burst, std::memory_order_release);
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
      float& prevL,
      float& prevR,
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
        const size_t written = ringBuffer_.write(inStereo + offset, totalFloats - offset);
        offset += written;
        if (offset < totalFloats) {
          std::this_thread::sleep_for(std::chrono::milliseconds(4));
        }
      }
      return;
    }

    if (!hasPrev) {
      prevL = inStereo[0];
      prevR = inStereo[1];
      hasPrev = true;
    }

    const double step = static_cast<double>(srcSr) / static_cast<double>(dstSr);
    outChunk.clear();

    // Index -1 refers to (prevL, prevR), indices 0..inFrames-1 refer to inStereo
    while (phase < static_cast<double>(inFrames - 1)) {
      const int idx0 = static_cast<int>(std::floor(phase));
      const float frac = static_cast<float>(phase - idx0);
      const float l0 = idx0 < 0 ? prevL : inStereo[idx0 * 2];
      const float r0 = idx0 < 0 ? prevR : inStereo[idx0 * 2 + 1];
      const float l1 = inStereo[(idx0 + 1) * 2];
      const float r1 = inStereo[(idx0 + 1) * 2 + 1];
      outChunk.push_back(l0 + (l1 - l0) * frac);
      outChunk.push_back(r0 + (r1 - r0) * frac);
      phase += step;
    }

    phase -= static_cast<double>(inFrames);
    prevL = inStereo[(inFrames - 1) * 2];
    prevR = inStereo[(inFrames - 1) * 2 + 1];

    size_t offset = 0;
    while (offset < outChunk.size() && !shuttingDown_.load(std::memory_order_acquire)) {
      {
        std::lock_guard<std::mutex> lock(cmdMutex_);
        if (cmdLoad_ || cmdStop_ || cmdSeekMs_ >= 0) return;
      }
      const size_t written = ringBuffer_.write(outChunk.data() + offset, outChunk.size() - offset);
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
    float prevL = 0.0f;
    float prevR = 0.0f;
    bool hasPrev = false;

    std::vector<float> stereoScratch;
    std::vector<float> resampledScratch;

    auto releaseSource = [&]() {
      closeExtractorAndCodec(extractor, codec);
      if (activeFd >= 0) {
        close(activeFd);
        activeFd = -1;
      }
      inputEos = false;
      outputEos = false;
      decoderEof_.store(false, std::memory_order_release);
      ringBuffer_.clear();
      resamplePhase = 0.0;
      hasPrev = false;
    };

    while (!shuttingDown_.load(std::memory_order_acquire)) {
      if (streamRestartRequested_.exchange(false, std::memory_order_acq_rel)) {
        closeAudioStream();
        openAudioStream();
      }

      int nextFd = -1;
      int64_t nextLen = 0;
      bool doLoad = false;
      bool autoPlay = false;
      bool doStop = false;
      int64_t seekMs = -1;

      {
        std::unique_lock<std::mutex> lock(cmdMutex_);
        if (!cmdLoad_ && !cmdStop_ && cmdSeekMs_ < 0 &&
            (!codec || outputEos || ringBuffer_.availableWrite() < 4096)) {
          cmdCv_.wait_for(lock, std::chrono::milliseconds(15));
        }
        if (cmdStop_) {
          doStop = true;
          cmdStop_ = false;
        }
        if (cmdLoad_) {
          doLoad = true;
          cmdLoad_ = false;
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

      if (doStop) {
        releaseSource();
      }

      if (doLoad && nextFd >= 0) {
        releaseSource();
        activeFd = nextFd;
        extractor = AMediaExtractor_new();
        media_status_t status = AMediaExtractor_setDataSourceFd(
            extractor, activeFd, 0, nextLen);

        if (status != AMEDIA_OK) {
          LOGE("AMediaExtractor_setDataSourceFd failed: %d", status);
          releaseSource();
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
          releaseSource();
          continue;
        }

        AMediaExtractor_selectTrack(extractor, static_cast<size_t>(audioTrackIdx));
        int64_t durUs = 0;
        if (AMediaFormat_getInt64(selectedFmt, AMEDIAFORMAT_KEY_DURATION, &durUs)) {
          durationMs_.store(std::max<int64_t>(0, durUs / 1000), std::memory_order_release);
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
          releaseSource();
          continue;
        }

        if (AMediaCodec_configure(codec, selectedFmt, nullptr, nullptr, 0) != AMEDIA_OK ||
            AMediaCodec_start(codec) != AMEDIA_OK) {
          LOGE("AMediaCodec configure/start failed for %s", mime);
          AMediaFormat_delete(selectedFmt);
          releaseSource();
          continue;
        }
        AMediaFormat_delete(selectedFmt);

        seekBaseUs_.store(0, std::memory_order_release);
        framesPlayedSinceSeek_.store(0, std::memory_order_release);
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
        ringBuffer_.clear();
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

              pushResampledStereo(
                  stereoScratch.data(),
                  frames,
                  std::max(8000, srcSampleRate),
                  std::max(8000, outputSampleRate_.load(std::memory_order_acquire)),
                  resampledScratch,
                  resamplePhase,
                  prevL,
                  prevR,
                  hasPrev);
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

    releaseSource();
  }

  desibeats::DspEngine dspEngine_;
  desibeats::LockFreePcmRingBuffer ringBuffer_;
  std::vector<float> callbackScratch_;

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
  int openslBufIndex_{0};

  std::atomic<int32_t> outputSampleRate_{48000};
  std::atomic<int32_t> framesPerBurst_{192};
  std::atomic<bool> playing_{false};
  std::atomic<bool> completed_{false};
  std::atomic<bool> decoderEof_{false};
  std::atomic<bool> shuttingDown_{false};
  std::atomic<bool> streamRestartRequested_{false};

  std::atomic<int64_t> durationMs_{0};
  std::atomic<int64_t> seekBaseUs_{0};
  std::atomic<uint64_t> framesPlayedSinceSeek_{0};

  std::atomic<float> targetDuckGain_{1.0f};
  float currentDuckGain_{1.0f};

  std::mutex cmdMutex_;
  std::condition_variable cmdCv_;
  bool cmdLoad_{false};
  bool cmdAutoPlay_{false};
  bool cmdStop_{false};
  int pendingFd_{-1};
  int64_t pendingLength_{0};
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

JNIEXPORT void JNICALL
Java_com_velour_music_velour_1music_NativeAudioEngine_nativePlay(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  if (auto* p = reinterpret_cast<AndroidAudioPipeline*>(handle)) p->play();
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

}  // extern "C"

#endif  // __ANDROID__
