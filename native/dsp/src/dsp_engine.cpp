#include "dsp_c_api.h"
#include "dsp_modules.h"

#include <algorithm>
#include <chrono>
#include <cstring>

namespace desibeats {

DspEngine::DspEngine(double sampleRate, int32_t maxBlockFrames) {
  defaultParameters(activeParams_);
  prepare(sampleRate, maxBlockFrames);
  paramBox_.write(activeParams_);
}

void DspEngine::defaultParameters(DspParameters& out) noexcept {
  std::memset(&out, 0, sizeof(DspParameters));
  out.globalBypass = 0;
  out.gainStagingEnabled = 1;
  out.inputGainDb = 0.0f;
  out.preampDb = 0.0f;

  out.graphicEqEnabled = 1;
  out.graphicMode = DSP_GRAPHIC_6_BAND;
  for (int i = 0; i < DESIBEATS_GRAPHIC_BANDS; ++i) {
    out.graphicBandGainsDb[i] = 0.0f;
    out.graphicBandFilterTypes[i] = DSP_FILTER_PEAK;
  }

  out.parametricEqEnabled = 0;
  static constexpr float kDefaultParamFreqs[DESIBEATS_PARAMETRIC_NODES] = {
      32.0f, 64.0f, 125.0f, 250.0f, 500.0f, 1000.0f,
      2000.0f, 4000.0f, 6500.0f, 9000.0f, 12000.0f, 16000.0f};
  for (int i = 0; i < DESIBEATS_PARAMETRIC_NODES; ++i) {
    out.parametricNodes[i].enabled = 0;
    out.parametricNodes[i].filterType = DSP_FILTER_PEAK;
    out.parametricNodes[i].frequencyHz = kDefaultParamFreqs[i];
    out.parametricNodes[i].gainDb = 0.0f;
    out.parametricNodes[i].qFactor = 1.4f;
  }

  out.bassEnabled = 0;
  out.subBassDb = 0.0f;
  out.ultraBassDb = 0.0f;
  out.extraBassDb = 0.0f;
  out.punchBassIntensity = 0.0f;
  out.bassClarity = 0.35f;
  out.bassCrossoverHz = 115.0f;
  out.bassRangeMaxHz = 145.0f;
  out.bassMonoEnabled = 1;
  out.bassCompressorAmount = 0.30f;
  out.harmonicBassEnabled = 0;
  out.harmonicIntensity = 0.0f;
  out.subHarmonicAmount = 0.0f;
  out.harmonicSaturation = 0.3f;
  out.adaptiveBassEnabled = 1;
  out.bassTightness = 0.45f;
  out.bassDynamicsEnabled = 1;

  out.vocalEnabled = 0;
  out.vocalEnhanceAmount = 0.0f;
  out.vocalClarityAmount = 0.0f;
  out.trebleEnabled = 0;
  out.trebleEnhanceDb = 0.0f;
  out.highFreqDetail = 0.0f;

  out.exciterEnabled = 0;
  out.exciterIntensity = 0.0f;
  out.exciterDrive = 0.35f;
  out.exciterWarmth = 0.5f;
  out.exciterPresence = 0.5f;
  out.exciterHighFreqHz = 3500.0f;

  out.loudnessEnabled = 0;
  out.targetLufs = -14.0f;
  out.autoGainMaxDb = 6.0f;

  out.multibandEnabled = 0;
  out.mbLowMidCrossoverHz = 220.0f;
  out.mbMidHighCrossoverHz = 3200.0f;
  out.mbStereoLinked = 1;
  out.mbLow = {-14.0f, 2.2f, 18.0f, 150.0f, 6.0f, 0.0f};
  out.mbMid = {-15.0f, 2.0f, 12.0f, 130.0f, 6.0f, 0.0f};
  out.mbHigh = {-16.0f, 2.0f, 8.0f, 100.0f, 6.0f, 0.0f};

  out.limiterEnabled = 1;
  out.limiterCeilingDb = -0.8f;
  out.limiterAttackMs = 0.8f;
  out.limiterReleaseMs = 55.0f;
  out.limiterLookaheadMs = 2.5f;

  out.stereoEnabled = 0;
  out.stereoWidth = 1.0f;
  out.stereoBalance = 0.0f;
  out.crossfeedAmount = 0.0f;
  out.virtualSurround = 0.0f;
  out.hrtfSpatialEnabled = 0;

  out.dynamicEqEnabled = 0;
  static constexpr float kDynFreqs[DESIBEATS_DYNAMIC_BANDS] = {
      80.0f, 300.0f, 2800.0f, 7500.0f};
  for (int i = 0; i < DESIBEATS_DYNAMIC_BANDS; ++i) {
    out.dynamicBands[i] = {0, kDynFreqs[i], 1.5f, -18.0f, 2.5f, 10.0f, 120.0f, -4.0f};
  }

  out.reverbEnabled = 0;
  out.reverbRoomSize = 0.45f;
  out.reverbDecay = 0.4f;
  out.reverbDamping = 0.45f;
  out.reverbWetDry = 0.18f;
  out.reverbPreDelayMs = 15.0f;
  out.reverbStereoWidth = 0.85f;

  out.headphoneCalibrationEnabled = 0;
  for (int i = 0; i < 8; ++i) {
    out.calibrationNodes[i] = {0, DSP_FILTER_PEAK, 1000.0f, 0.0f, 1.4f};
  }
  for (int i = 0; i < DESIBEATS_PIPELINE_SLOTS; ++i) {
    out.moduleOrder[i] = i;
  }

  out.funnyFxEnabled = 0;
  out.funnyPitchSemitones = 0.0f;
  out.funnyWobbleAmount = 0.0f;
  out.funnyWobbleRateHz = 5.5f;
  out.funnyRobotAmount = 0.0f;
  out.funnyEchoAmount = 0.0f;
}

void DspEngine::prepare(double sampleRate, int32_t maxBlockFrames) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  maxBlockFrames_ = std::max<int32_t>(64, maxBlockFrames);

  graphicEq_.prepare(sampleRate_);
  parametricEq_.prepare(sampleRate_);
  calibrationEq_.prepare(sampleRate_);
  dynamicEq_.prepare(sampleRate_);
  bassEngine_.prepare(sampleRate_);
  vocalTrebleExciter_.prepare(sampleRate_);
  multiband_.prepare(sampleRate_);
  loudnessLimiter_.prepare(sampleRate_);
  spatialReverb_.prepare(sampleRate_);
  funnyFx_.prepare(sampleRate_);
  analyzer_.prepare(sampleRate_);

  applyParameterSnapshot(activeParams_, true);
}

void DspEngine::reset() noexcept {
  graphicEq_.reset();
  parametricEq_.reset();
  calibrationEq_.reset();
  dynamicEq_.reset();
  bassEngine_.reset();
  vocalTrebleExciter_.reset();
  multiband_.reset();
  loudnessLimiter_.reset();
  spatialReverb_.reset();
  funnyFx_.reset();
  analyzer_.reset();
  processedFrames_ = 0;
}

void DspEngine::setParameters(const DspParameters& params) noexcept {
  paramBox_.write(params);
}

void DspEngine::applyParameterSnapshot(
    const DspParameters& params,
    bool immediate) noexcept {
  activeParams_ = params;
  const bool stageOn = params.gainStagingEnabled != 0;
  targetInputGainLin_ =
      stageOn ? dbToLinear(std::clamp(params.inputGainDb, -24.0f, 24.0f)) : 1.0f;
  targetPreampLin_ =
      stageOn ? dbToLinear(std::clamp(params.preampDb, -24.0f, 24.0f)) : 1.0f;
  if (immediate) {
    currentInputGainLin_ = targetInputGainLin_;
    currentPreampLin_ = targetPreampLin_;
  }

  graphicEq_.updateParameters(params, immediate);
  parametricEq_.updateNodes(
      params.parametricEqEnabled != 0,
      params.parametricNodes,
      DESIBEATS_PARAMETRIC_NODES,
      immediate);
  calibrationEq_.updateNodes(
      params.headphoneCalibrationEnabled != 0,
      params.calibrationNodes,
      8,
      immediate);
  dynamicEq_.updateParameters(params);
  bassEngine_.updateParameters(params, immediate);
  vocalTrebleExciter_.updateParameters(params, immediate);
  multiband_.updateParameters(params);
  loudnessLimiter_.updateParameters(params);
  spatialReverb_.updateParameters(params);
  funnyFx_.updateParameters(params);

  // Sanitize configurable moduleOrder so every valid stage 0..6 executes once
  bool used[DESIBEATS_PIPELINE_SLOTS]{};
  int writePos = 0;
  for (int i = 0; i < DESIBEATS_PIPELINE_SLOTS; ++i) {
    const int stage = params.moduleOrder[i];
    if (stage >= 0 && stage < DESIBEATS_PIPELINE_SLOTS && !used[stage]) {
      activeOrder_[writePos++] = stage;
      used[stage] = true;
    }
  }
  for (int s = 0; s < DESIBEATS_PIPELINE_SLOTS; ++s) {
    if (!used[s]) {
      activeOrder_[writePos++] = s;
    }
  }
}

void DspEngine::processInterleaved(
    const float* inputInterleaved,
    float* outputInterleaved,
    int32_t numFrames,
    int32_t numChannels) noexcept {
  if (!inputInterleaved || !outputInterleaved || numFrames <= 0 || numChannels <= 0) {
    return;
  }

  const auto startTime = std::chrono::steady_clock::now();

  DspParameters pending{};
  if (paramBox_.readIfUpdated(pending, lastParamSeq_)) {
    applyParameterSnapshot(pending, false);
  }

  const bool bypassed = activeParams_.globalBypass != 0;

  for (int32_t i = 0; i < numFrames; ++i) {
    const float rawL = inputInterleaved[i * numChannels];
    const float rawR = numChannels > 1 ? inputInterleaved[i * numChannels + 1] : rawL;

    float l = rawL;
    float r = rawR;

    if (!bypassed) {
      currentInputGainLin_ += (targetInputGainLin_ - currentInputGainLin_) * 0.005f;
      currentPreampLin_ += (targetPreampLin_ - currentPreampLin_) * 0.005f;
      const float stageGain = currentInputGainLin_ * currentPreampLin_;
      l *= stageGain;
      r *= stageGain;

      for (int s = 0; s < DESIBEATS_PIPELINE_SLOTS; ++s) {
        switch (activeOrder_[s]) {
          case DSP_STAGE_GRAPHIC_EQ:
            graphicEq_.processSample(l, r);
            break;
          case DSP_STAGE_PARAMETRIC_EQ:
            parametricEq_.processSample(l, r);
            calibrationEq_.processSample(l, r);
            break;
          case DSP_STAGE_DYNAMIC_EQ:
            dynamicEq_.processSample(l, r);
            break;
          case DSP_STAGE_BASS_HARMONIC:
            bassEngine_.processSample(l, r);
            break;
          case DSP_STAGE_VOCAL_TREBLE_EXCITER:
            vocalTrebleExciter_.processSample(l, r);
            break;
          case DSP_STAGE_MULTIBAND_COMP:
            multiband_.processSample(l, r);
            break;
          case DSP_STAGE_SPATIAL_REVERB:
            spatialReverb_.processSample(l, r);
            break;
        }
      }
      funnyFx_.processSample(l, r);
      loudnessLimiter_.processSample(l, r);
    }

    analyzer_.pushSample(rawL, rawR, l, r);

    outputInterleaved[i * numChannels] = l;
    if (numChannels > 1) {
      outputInterleaved[i * numChannels + 1] = r;
    }
    for (int32_t ch = 2; ch < numChannels; ++ch) {
      outputInterleaved[i * numChannels + ch] = (ch & 1) == 0 ? l : r;
    }
  }

  processedFrames_ += static_cast<uint64_t>(numFrames);

  const auto endTime = std::chrono::steady_clock::now();
  const double elapsedUs =
      std::chrono::duration<double, std::micro>(endTime - startTime).count();
  const double budgetUs = (static_cast<double>(numFrames) / sampleRate_) * 1.0e6;
  const float instantCpu =
      budgetUs > 0.0 ? static_cast<float>((elapsedUs / budgetUs) * 100.0) : 0.0f;
  lastCpuPercent_ = lastCpuPercent_ * 0.9f + instantCpu * 0.1f;

  DspTelemetry t{};
  analyzer_.fillTelemetry(t);
  t.truePeakDb = loudnessLimiter_.truePeakDb();
  t.shortTermLufs = loudnessLimiter_.shortTermLufs();
  t.mbGainReductionLowDb = multiband_.lowGrDb();
  t.mbGainReductionMidDb = multiband_.midGrDb();
  t.mbGainReductionHighDb = multiband_.highGrDb();
  t.limiterGainReductionDb = loudnessLimiter_.limiterGrDb();
  for (int b = 0; b < DESIBEATS_DYNAMIC_BANDS; ++b) {
    t.dynamicBandReductionDb[b] = dynamicEq_.reductionDb(b);
  }
  t.processedFrames = processedFrames_;
  t.cpuLoadPercent = lastCpuPercent_;
  telemetryBox_.write(t);
}

void DspEngine::getTelemetry(DspTelemetry& outTelemetry) noexcept {
  telemetryBox_.readLatest(outTelemetry);
}

void DspEngine::computeFrequencyResponse(
    const float* frequenciesHz,
    float* outMagnitudeDb,
    int32_t numPoints) const noexcept {
  if (!frequenciesHz || !outMagnitudeDb || numPoints <= 0) return;

  DspParameters latest = activeParams_;
  const_cast<LockFreeSnapshotBox<DspParameters>&>(paramBox_).readLatest(latest);

  if (latest.globalBypass != 0) {
    for (int32_t i = 0; i < numPoints; ++i) outMagnitudeDb[i] = 0.0f;
    return;
  }

  static constexpr int k6BandIdx[6] = {5, 9, 14, 19, 23, 28};
  static constexpr int k10BandIdx[10] = {2, 5, 8, 11, 14, 17, 20, 23, 26, 29};
  static constexpr int k15BandIdx[15] = {
      1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23, 25, 27, 29};

  bool activeGraphic[DESIBEATS_GRAPHIC_BANDS]{};
  double graphicQ = 4.31;
  if (latest.graphicEqEnabled != 0) {
    if (latest.graphicMode == DSP_GRAPHIC_6_BAND) {
      graphicQ = 0.90;
      for (int idx : k6BandIdx) activeGraphic[idx] = true;
    } else if (latest.graphicMode == DSP_GRAPHIC_10_BAND) {
      graphicQ = 1.414;
      for (int idx : k10BandIdx) activeGraphic[idx] = true;
    } else if (latest.graphicMode == DSP_GRAPHIC_15_BAND) {
      graphicQ = 2.15;
      for (int idx : k15BandIdx) activeGraphic[idx] = true;
    } else {
      for (bool& b : activeGraphic) b = true;
    }
  }

  // Pre-compute active biquad coefficients once outside the frequency sweep
  static constexpr int kMaxSurveyFilters =
      DESIBEATS_GRAPHIC_BANDS + DESIBEATS_PARAMETRIC_NODES + 8 + 10;
  BiquadCoeffs activeCoeffs[kMaxSurveyFilters]{};
  int activeCoeffCount = 0;

  if (latest.graphicEqEnabled != 0) {
    for (int b = 0; b < DESIBEATS_GRAPHIC_BANDS; ++b) {
      if (!activeGraphic[b]) continue;
      const auto fType = static_cast<DspFilterType>(
          std::clamp(latest.graphicBandFilterTypes[b], 0, 4));
      const double gain = std::clamp(
          static_cast<double>(latest.graphicBandGainsDb[b]), -24.0, 24.0);
      if (fType == DSP_FILTER_PEAK && std::abs(gain) < 0.01) continue;
      const double q =
          (fType == DSP_FILTER_LOW_SHELF || fType == DSP_FILTER_HIGH_SHELF)
              ? 0.707
              : graphicQ;
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          fType, sampleRate_, kIso31Frequencies[b], q, gain);
    }
  }

  if (latest.parametricEqEnabled != 0) {
    for (int n = 0; n < DESIBEATS_PARAMETRIC_NODES; ++n) {
      const auto& node = latest.parametricNodes[n];
      if (node.enabled == 0) continue;
      const auto fType =
          static_cast<DspFilterType>(std::clamp(node.filterType, 0, 6));
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          fType,
          sampleRate_,
          std::clamp(static_cast<double>(node.frequencyHz), 15.0, sampleRate_ * 0.47),
          std::clamp(static_cast<double>(node.qFactor), 0.1, 20.0),
          std::clamp(static_cast<double>(node.gainDb), -24.0, 24.0));
    }
  }

  if (latest.headphoneCalibrationEnabled != 0) {
    for (int n = 0; n < 8; ++n) {
      const auto& node = latest.calibrationNodes[n];
      if (node.enabled == 0) continue;
      const auto fType =
          static_cast<DspFilterType>(std::clamp(node.filterType, 0, 6));
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          fType,
          sampleRate_,
          std::clamp(static_cast<double>(node.frequencyHz), 15.0, sampleRate_ * 0.47),
          std::clamp(static_cast<double>(node.qFactor), 0.1, 20.0),
          std::clamp(static_cast<double>(node.gainDb), -24.0, 24.0));
    }
  }

  // Include active BassWave™ + Vocal/Treble Clarity curves so the live EQ graph
  // and Global Equalizer reflect the true composite tonal response.
  if (latest.bassEnabled != 0) {
    const double rawSumDb = std::max(0.0f, latest.subBassDb) +
                            std::max(0.0f, latest.ultraBassDb) +
                            std::max(0.0f, latest.extraBassDb);
    const double stackScale =
        rawSumDb > 13.0 ? (13.0 + (rawSumDb - 13.0) * 0.42) / rawSumDb : 1.0;
    const double tightQ = 1.05 + std::clamp(latest.bassTightness, 0.0f, 1.0f) * 0.35;
    const double rangeMaxHz =
        std::clamp(static_cast<double>(latest.bassRangeMaxHz), 75.0, 320.0);

    if (std::abs(latest.subBassDb) > 0.01f) {
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          DSP_FILTER_LOW_SHELF, sampleRate_, 44.0, 0.707, latest.subBassDb * stackScale);
    }
    if (std::abs(latest.ultraBassDb) > 0.01f) {
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 72.0, tightQ, latest.ultraBassDb * stackScale);
    }
    if (std::abs(latest.extraBassDb) > 0.01f) {
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          DSP_FILTER_PEAK,
          sampleRate_,
          std::clamp(rangeMaxHz * 0.86, 100.0, 210.0),
          tightQ,
          latest.extraBassDb * stackScale);
    }
    const double clarityCutDb = -(std::clamp(latest.bassClarity, 0.0f, 1.0f) * 1.8 +
                                  std::clamp(latest.bassTightness, 0.0f, 1.0f) * 0.8);
    if (std::abs(clarityCutDb) > 0.05) {
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          DSP_FILTER_PEAK,
          sampleRate_,
          215.0,
          1.35,
          std::clamp(clarityCutDb, -2.6, 0.0));
    }
  }

  if (latest.vocalEnabled != 0) {
    const double vocalClarity = std::clamp(latest.vocalClarityAmount, 0.0f, 1.0f);
    const double vocalEnhance = std::clamp(latest.vocalEnhanceAmount, 0.0f, 1.0f);
    if (vocalClarity > 0.01) {
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 265.0, 1.25, -vocalClarity * 2.0);
    }
    if (vocalEnhance > 0.01) {
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 2700.0, 0.80, vocalEnhance * 5.6);
    }
  }

  if (latest.trebleEnabled != 0) {
    const double trebleDb = std::clamp(latest.trebleEnhanceDb, -12.0f, 14.0f);
    const double detail = std::clamp(latest.highFreqDetail, 0.0f, 1.0f);
    if (std::abs(trebleDb) > 0.05) {
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          DSP_FILTER_HIGH_SHELF, sampleRate_, 9000.0, 0.707, trebleDb);
    }
    if (detail > 0.01) {
      activeCoeffs[activeCoeffCount++] = BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 12500.0, 1.15, detail * 4.2);
    }
  }

  const float stageDb =
      latest.gainStagingEnabled != 0 ? (latest.inputGainDb + latest.preampDb) : 0.0f;
  const float stageLin = dbToLinear(stageDb);

  for (int32_t i = 0; i < numPoints; ++i) {
    const double f = std::clamp(
        static_cast<double>(frequenciesHz[i]), 10.0, sampleRate_ * 0.48);
    float mag = stageLin;
    for (int k = 0; k < activeCoeffCount; ++k) {
      mag *= BiquadFilter::magnitudeResponse(activeCoeffs[k], sampleRate_, f);
    }
    outMagnitudeDb[i] = linearToDb(mag);
  }
}

}  // namespace desibeats

extern "C" {

DspEngineHandle desibeats_dsp_create(double sampleRate, int32_t maxBlockFrames) {
  return new desibeats::DspEngine(sampleRate, maxBlockFrames);
}

void desibeats_dsp_destroy(DspEngineHandle handle) {
  delete static_cast<desibeats::DspEngine*>(handle);
}

void desibeats_dsp_prepare(
    DspEngineHandle handle,
    double sampleRate,
    int32_t maxBlockFrames) {
  if (!handle) return;
  static_cast<desibeats::DspEngine*>(handle)->prepare(sampleRate, maxBlockFrames);
}

void desibeats_dsp_reset(DspEngineHandle handle) {
  if (!handle) return;
  static_cast<desibeats::DspEngine*>(handle)->reset();
}

void desibeats_dsp_default_parameters(DspParameters* outParams) {
  if (!outParams) return;
  desibeats::DspEngine::defaultParameters(*outParams);
}

void desibeats_dsp_set_parameters(
    DspEngineHandle handle,
    const DspParameters* params) {
  if (!handle || !params) return;
  static_cast<desibeats::DspEngine*>(handle)->setParameters(*params);
}

void desibeats_dsp_process_interleaved(
    DspEngineHandle handle,
    const float* inputInterleaved,
    float* outputInterleaved,
    int32_t numFrames,
    int32_t numChannels) {
  if (!handle) return;
  static_cast<desibeats::DspEngine*>(handle)->processInterleaved(
      inputInterleaved, outputInterleaved, numFrames, numChannels);
}

void desibeats_dsp_get_telemetry(
    DspEngineHandle handle,
    DspTelemetry* outTelemetry) {
  if (!handle || !outTelemetry) return;
  static_cast<desibeats::DspEngine*>(handle)->getTelemetry(*outTelemetry);
}

void desibeats_dsp_compute_frequency_response(
    DspEngineHandle handle,
    const float* frequenciesHz,
    float* outMagnitudeDb,
    int32_t numPoints) {
  if (!handle) return;
  static_cast<desibeats::DspEngine*>(handle)->computeFrequencyResponse(
      frequenciesHz, outMagnitudeDb, numPoints);
}

const float* desibeats_dsp_iso31_frequencies(void) {
  return desibeats::kIso31Frequencies;
}

}  // extern "C"
