#pragma once

#include <array>
#include <cstdint>
#include <vector>

#include "biquad_filter.h"
#include "dsp_types.h"
#include "lock_free_ring_buffer.h"

namespace desibeats {

extern const float kIso31Frequencies[DESIBEATS_GRAPHIC_BANDS];

class GraphicEqualizerModule {
 public:
  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void updateParameters(const DspParameters& params, bool immediate) noexcept;
  void processSample(float& l, float& r) noexcept;
  float magnitudeAt(double freqHz) const noexcept;

 private:
  double sampleRate_{48000.0};
  bool enabled_{true};
  std::array<BiquadFilter, DESIBEATS_GRAPHIC_BANDS> filters_{};
  std::array<bool, DESIBEATS_GRAPHIC_BANDS> activeMask_{};
};

class ParametricEqualizerModule {
 public:
  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void updateNodes(
      bool enabled,
      const DspParametricNodeConfig* nodes,
      int count,
      bool immediate) noexcept;
  void processSample(float& l, float& r) noexcept;
  float magnitudeAt(double freqHz) const noexcept;

 private:
  static constexpr int kMaxNodes = 12;
  double sampleRate_{48000.0};
  bool enabled_{false};
  int activeCount_{0};
  std::array<BiquadFilter, kMaxNodes> filters_{};
  std::array<bool, kMaxNodes> nodeEnabled_{};
};

class DynamicEqualizerModule {
 public:
  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void updateParameters(const DspParameters& params) noexcept;
  void processSample(float& l, float& r) noexcept;
  float reductionDb(int band) const noexcept;

 private:
  struct BandState {
    BiquadFilter detectorBp;
    BiquadFilter dynamicFilter;
    DspDynamicBandConfig config{};
    float env{0.0f};
    float attackCoeff{0.0f};
    float releaseCoeff{0.0f};
    float currentGainDb{0.0f};
    double lastFreq{0.0};
    double lastQ{0.0};
  };

  double sampleRate_{48000.0};
  bool enabled_{false};
  std::array<BandState, DESIBEATS_DYNAMIC_BANDS> bands_{};
};

class BassAndHarmonicEngine {
 public:
  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void updateParameters(const DspParameters& params, bool immediate) noexcept;
  void processSample(float& l, float& r) noexcept;

 private:
  double sampleRate_{48000.0};
  bool bassEnabled_{false};
  bool bassMono_{true};
  bool harmonicEnabled_{false};

  LinkwitzRiley4Crossover crossover_;
  BiquadFilter subsonicHpf_;
  BiquadFilter subShelf_;
  BiquadFilter ultraPeak_;
  BiquadFilter extraPeak_;
  BiquadFilter clarityCut_;
  BiquadFilter subBandLp_;
  BiquadFilter harmonicBandBp_;
  BiquadFilter dcBlocker_;
  BiquadFilter subOctaveLp_;

  bool adaptiveBassEnabled_{true};
  bool bassDynamicsEnabled_{true};
  bool hasBassBoost_{false};
  float bassTightness_{0.45f};
  float punchAmount_{0.0f};
  float bassCompAmount_{0.0f};
  float harmonicIntensity_{0.0f};
  float subHarmonicAmount_{0.0f};
  float harmonicSaturation_{0.0f};

  float punchEnvFast_{0.0f};
  float punchEnvSlow_{0.0f};
  float punchGainSmooth_{1.0f};
  float punchAttackCoeff_{0.99f};
  float punchFastDecayCoeff_{0.999f};
  float punchSlowDecayCoeff_{0.9999f};
  float adaptiveLowEnv_{0.0f};
  float adaptiveFullEnv_{0.0f};
  float adaptiveBassGain_{1.0f};
  float adaptiveAttackCoeff_{0.999f};
  float adaptiveReleaseCoeff_{0.9999f};
  float subBandEnv_{0.0f};
  float midBandEnv_{0.0f};
  float bassCompEnv_{0.0f};
  float bassHighEnv_{0.0f};
  float bassDynGainSmooth_{1.0f};
  float bassCompAttackCoeff_{0.99f};
  float bassCompReleaseCoeff_{0.9995f};
  float prevMonoLow_{0.0f};
  float subFlipSignL_{1.0f};
  float subFlipSignR_{1.0f};
  float subEnv_{0.0f};
};

class VocalTrebleExciterModule {
 public:
  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void updateParameters(const DspParameters& params, bool immediate) noexcept;
  void processSample(float& l, float& r) noexcept;

 private:
  double sampleRate_{48000.0};
  bool vocalEnabled_{false};
  bool trebleEnabled_{false};
  bool exciterEnabled_{false};

  BiquadFilter vocalMudTrim_;
  BiquadFilter vocalPresence_;
  BiquadFilter trebleAir_;
  BiquadFilter trebleDetail_;
  BiquadFilter exciterHpf_;
  BiquadFilter exciterDcBlock_;

  float exciterIntensity_{0.0f};
  float exciterDrive_{0.0f};
  float exciterWarmth_{0.0f};
  float exciterPresence_{0.0f};
};

class MultibandCompressorModule {
 public:
  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void updateParameters(const DspParameters& params) noexcept;
  void processSample(float& l, float& r) noexcept;

  float lowGrDb() const noexcept { return grLowDb_; }
  float midGrDb() const noexcept { return grMidDb_; }
  float highGrDb() const noexcept { return grHighDb_; }

 private:
  struct CompBand {
    DspCompressorBandConfig cfg{};
    float envL{0.0f};
    float envR{0.0f};
    float attackCoeff{0.0f};
    float releaseCoeff{0.0f};
    float makeupLin{1.0f};
  };

  float computeBandGain(CompBand& b, float levelDb) const noexcept;
  void processBand(CompBand& b, float& l, float& r, bool linked, float& outGrDb) noexcept;

  double sampleRate_{48000.0};
  bool enabled_{false};
  bool stereoLinked_{true};
  double lowMidHz_{220.0};
  double midHighHz_{3200.0};

  LinkwitzRiley4Crossover xoverLowMid_;
  LinkwitzRiley4Crossover xoverMidHigh_;
  BiquadFilter phaseAllpassHigh_;

  CompBand low_{};
  CompBand mid_{};
  CompBand high_{};
  float grLowDb_{0.0f};
  float grMidDb_{0.0f};
  float grHighDb_{0.0f};
};

class LoudnessAndLimiterModule {
 public:
  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void updateParameters(const DspParameters& params) noexcept;
  void processSample(float& l, float& r) noexcept;

  float shortTermLufs() const noexcept { return shortTermLufs_; }
  float limiterGrDb() const noexcept { return limiterGrDb_; }
  float truePeakDb() const noexcept { return linearToDb(lastTruePeakLin_); }

 private:
  float estimateOversampledPeak(float l0, float l1, float l2, float l3,
                                float r0, float r1, float r2, float r3) const noexcept;

  double sampleRate_{48000.0};
  bool loudnessEnabled_{false};
  bool limiterEnabled_{true};

  // K-weighting filter for ITU-R BS.1770 LUFS
  BiquadFilter kShelf_;
  BiquadFilter kHpf_;
  float kMeanSquare_{0.0f};
  float kSmoothCoeff_{0.0001f};
  float shortTermLufs_{-60.0f};
  float targetLufs_{-14.0f};
  float autoGainMaxDb_{6.0f};
  float agcGainLin_{1.0f};

  // Look-ahead true-peak limiter
  std::vector<float> delayL_;
  std::vector<float> delayR_;
  int delaySize_{1};
  int writeIdx_{0};
  int lookaheadSamples_{64};

  float histL_[4]{};
  float histR_[4]{};
  float ceilingLin_{0.89125f};
  float attackCoeff_{0.9f};
  float releaseCoeff_{0.999f};
  float limiterGain_{1.0f};
  float heldTargetGain_{1.0f};
  int lookaheadHoldCounter_{0};
  float limiterGrDb_{0.0f};
  float lastTruePeakLin_{0.0f};
};

class StereoSpatialAndReverbModule {
 public:
  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void updateParameters(const DspParameters& params) noexcept;
  void processSample(float& l, float& r) noexcept;

 private:
  struct CombFilter {
    std::vector<float> buffer;
    int index{0};
    float filterStore{0.0f};
    void init(int size) {
      buffer.assign(size > 1 ? size : 2, 0.0f);
      index = 0;
      filterStore = 0.0f;
    }
    void clear() noexcept {
      std::fill(buffer.begin(), buffer.end(), 0.0f);
      index = 0;
      filterStore = 0.0f;
    }
    inline float process(float input, float feedback, float damp1, float damp2) noexcept {
      const float output = buffer[index];
      filterStore = flushDenormal(output * damp2 + filterStore * damp1);
      buffer[index] = flushDenormal(input + filterStore * feedback);
      if (++index >= static_cast<int>(buffer.size())) index = 0;
      return output;
    }
  };

  struct AllpassFilter {
    std::vector<float> buffer;
    int index{0};
    void init(int size) {
      buffer.assign(size > 1 ? size : 2, 0.0f);
      index = 0;
    }
    void clear() noexcept {
      std::fill(buffer.begin(), buffer.end(), 0.0f);
      index = 0;
    }
    inline float process(float input) noexcept {
      const float bufout = buffer[index];
      const float output = -input + bufout;
      buffer[index] = flushDenormal(input + bufout * 0.5f);
      if (++index >= static_cast<int>(buffer.size())) index = 0;
      return output;
    }
  };

  double sampleRate_{48000.0};
  bool stereoEnabled_{false};
  float width_{1.0f};
  float balance_{0.0f};
  float crossfeed_{0.0f};
  float virtualSurround_{0.0f};
  bool hrtfEnabled_{false};

  std::vector<float> crossDelayL_;
  std::vector<float> crossDelayR_;
  int crossIdx_{0};
  BiquadFilter crossLpf_;
  BiquadFilter hrtfPinnaShelf_;

  bool reverbEnabled_{false};
  float reverbWet_{0.22f};
  float reverbRoom_{0.5f};
  float reverbDecay_{0.5f};
  float reverbDamp_{0.4f};
  float reverbWidth_{1.0f};

  std::vector<float> preDelayL_;
  std::vector<float> preDelayR_;
  int preDelayWrite_{0};
  int preDelaySamples_{0};

  static constexpr int kNumCombs = 8;
  static constexpr int kNumAllpasses = 4;
  std::array<CombFilter, kNumCombs> combL_{};
  std::array<CombFilter, kNumCombs> combR_{};
  std::array<AllpassFilter, kNumAllpasses> allpassL_{};
  std::array<AllpassFilter, kNumAllpasses> allpassR_{};
};

class FunnyFxModule {
 public:
  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void updateParameters(const DspParameters& params) noexcept;
  void processSample(float& l, float& r) noexcept;

 private:
  static constexpr int kPitchGrainSamples = 2048;
  static constexpr int kPitchBufSize = 4096;  // power of 2
  static constexpr int kPitchBufMask = kPitchBufSize - 1;
  static constexpr int kEchoBufSize = 16384;  // power of 2 (>340ms @ 48 kHz)
  static constexpr int kEchoBufMask = kEchoBufSize - 1;

  double sampleRate_{48000.0};
  bool enabled_{false};
  float targetPitchSt_{0.0f};
  float currentPitchSt_{0.0f};
  float targetWobbleAmt_{0.0f};
  float currentWobbleAmt_{0.0f};
  float wobbleRateHz_{5.5f};
  float targetRobotAmt_{0.0f};
  float currentRobotAmt_{0.0f};
  float targetEchoAmt_{0.0f};
  float currentEchoAmt_{0.0f};

  float wobblePhase_{0.0f};
  float robotPhase_{0.0f};
  float tapPhase_{0.0f};
  int pitchWriteIdx_{0};
  int echoWriteIdx_{0};
  int echoDelaySamples_{5520};

  std::array<float, kPitchBufSize> pitchBufL_{};
  std::array<float, kPitchBufSize> pitchBufR_{};
  std::array<float, kEchoBufSize> echoBufL_{};
  std::array<float, kEchoBufSize> echoBufR_{};
};

class AudioAnalyzerModule {
 public:
  static constexpr int kFftSize = 512;

  void prepare(double sampleRate) noexcept;
  void reset() noexcept;
  void pushSample(float inL, float inR, float outL, float outR) noexcept;
  void fillTelemetry(DspTelemetry& telemetry) noexcept;

 private:
  void computeLogSpectrum(const float* timeRing, int writePos, float* outBins) const noexcept;

  double sampleRate_{48000.0};
  std::array<float, kFftSize> hannWindow_{};
  std::array<float, kFftSize> inMonoRing_{};
  std::array<float, kFftSize> outMonoRing_{};
  int ringWrite_{0};
  int hopCounter_{0};

  float inPeakL_{0.0f}, inPeakR_{0.0f};
  float outPeakL_{0.0f}, outPeakR_{0.0f};
  double inSqL_{0.0}, inSqR_{0.0};
  double outSqL_{0.0}, outSqR_{0.0};
  double outProdLR_{0.0};
  int accumSamples_{0};

  std::array<float, DESIBEATS_FFT_BINS> cachedInSpec_{};
  std::array<float, DESIBEATS_FFT_BINS> cachedOutSpec_{};
  float cachedCorrelation_{1.0f};
};

class DspEngine {
 public:
  DspEngine(double sampleRate, int32_t maxBlockFrames);

  void prepare(double sampleRate, int32_t maxBlockFrames) noexcept;
  void reset() noexcept;
  static void defaultParameters(DspParameters& out) noexcept;
  void setParameters(const DspParameters& params) noexcept;
  void processInterleaved(
      const float* inputInterleaved,
      float* outputInterleaved,
      int32_t numFrames,
      int32_t numChannels) noexcept;
  void getTelemetry(DspTelemetry& outTelemetry) noexcept;
  void computeFrequencyResponse(
      const float* frequenciesHz,
      float* outMagnitudeDb,
      int32_t numPoints) const noexcept;

 private:
  void applyParameterSnapshot(const DspParameters& params, bool immediate) noexcept;

  double sampleRate_{48000.0};
  int32_t maxBlockFrames_{2048};

  LockFreeSnapshotBox<DspParameters> paramBox_;
  LockFreeSnapshotBox<DspTelemetry> telemetryBox_;
  uint64_t lastParamSeq_{0};
  DspParameters activeParams_{};
  std::array<int32_t, DESIBEATS_PIPELINE_SLOTS> activeOrder_{0, 1, 2, 3, 4, 5, 6};

  float currentInputGainLin_{1.0f};
  float targetInputGainLin_{1.0f};
  float currentPreampLin_{1.0f};
  float targetPreampLin_{1.0f};

  GraphicEqualizerModule graphicEq_;
  ParametricEqualizerModule parametricEq_;
  ParametricEqualizerModule calibrationEq_;
  DynamicEqualizerModule dynamicEq_;
  BassAndHarmonicEngine bassEngine_;
  VocalTrebleExciterModule vocalTrebleExciter_;
  MultibandCompressorModule multiband_;
  LoudnessAndLimiterModule loudnessLimiter_;
  StereoSpatialAndReverbModule spatialReverb_;
  FunnyFxModule funnyFx_;
  AudioAnalyzerModule analyzer_;

  uint64_t processedFrames_{0};
  float lastCpuPercent_{0.0f};
};

}  // namespace desibeats
