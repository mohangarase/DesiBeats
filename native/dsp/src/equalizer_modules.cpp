#include "dsp_modules.h"

#include <algorithm>
#include <cmath>

namespace desibeats {

const float kIso31Frequencies[DESIBEATS_GRAPHIC_BANDS] = {
    20.0f,   25.0f,   31.5f,   40.0f,   50.0f,   63.0f,   80.0f,   100.0f,
    125.0f,  160.0f,  200.0f,  250.0f,  315.0f,  400.0f,  500.0f,  630.0f,
    800.0f,  1000.0f, 1250.0f, 1600.0f, 2000.0f, 2500.0f, 3150.0f, 4000.0f,
    5000.0f, 6300.0f, 8000.0f, 10000.0f, 12500.0f, 16000.0f, 20000.0f,
};

// Indices into kIso31Frequencies for 6-band, 10-band, and 15-band modes
static constexpr int k6BandIndices[6] = {5, 9, 14, 19, 23, 28};
static constexpr int k10BandIndices[10] = {2, 5, 8, 11, 14, 17, 20, 23, 26, 29};
static constexpr int k15BandIndices[15] = {
    1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23, 25, 27, 29};

void GraphicEqualizerModule::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  reset();
}

void GraphicEqualizerModule::reset() noexcept {
  for (auto& f : filters_) f.reset();
}

void GraphicEqualizerModule::updateParameters(
    const DspParameters& params,
    bool immediate) noexcept {
  enabled_ = params.graphicEqEnabled != 0;
  activeMask_.fill(false);

  double defaultQ = 4.31;  // 1/3 octave ISO 31-band Q
  if (params.graphicMode == DSP_GRAPHIC_6_BAND) {
    defaultQ = 0.90;  // Smooth wide musical overlap across 63Hz..12.5kHz
    for (int idx : k6BandIndices) activeMask_[idx] = true;
  } else if (params.graphicMode == DSP_GRAPHIC_10_BAND) {
    defaultQ = 1.414;
    for (int idx : k10BandIndices) activeMask_[idx] = true;
  } else if (params.graphicMode == DSP_GRAPHIC_15_BAND) {
    defaultQ = 2.15;
    for (int idx : k15BandIndices) activeMask_[idx] = true;
  } else {
    activeMask_.fill(true);
  }

  for (int i = 0; i < DESIBEATS_GRAPHIC_BANDS; ++i) {
    if (!activeMask_[i]) continue;
    const auto fType = static_cast<DspFilterType>(
        std::clamp(params.graphicBandFilterTypes[i], 0, 4));
    const double gain = std::clamp(
        static_cast<double>(params.graphicBandGainsDb[i]), -24.0, 24.0);

    // Skip flat peaking bands for CPU efficiency while keeping smooth transition
    const double q = (fType == DSP_FILTER_LOW_SHELF || fType == DSP_FILTER_HIGH_SHELF)
                         ? 0.707
                         : defaultQ;
    const auto coeffs = BiquadFilter::design(
        fType, sampleRate_, kIso31Frequencies[i], q, gain);
    filters_[i].setTargetCoefficients(coeffs, immediate);
  }
}

void GraphicEqualizerModule::processSample(float& l, float& r) noexcept {
  if (!enabled_) return;
  for (int i = 0; i < DESIBEATS_GRAPHIC_BANDS; ++i) {
    if (!activeMask_[i] || filters_[i].isFlatBypassReady()) continue;
    filters_[i].processSample(l, r, 0.015f);
  }
}

float GraphicEqualizerModule::magnitudeAt(double freqHz) const noexcept {
  if (!enabled_) return 1.0f;
  float total = 1.0f;
  for (int i = 0; i < DESIBEATS_GRAPHIC_BANDS; ++i) {
    if (!activeMask_[i]) continue;
    total *= BiquadFilter::magnitudeResponse(
        filters_[i].target(), sampleRate_, freqHz);
  }
  return total;
}

void ParametricEqualizerModule::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  reset();
}

void ParametricEqualizerModule::reset() noexcept {
  for (auto& f : filters_) f.reset();
}

void ParametricEqualizerModule::updateNodes(
    bool enabled,
    const DspParametricNodeConfig* nodes,
    int count,
    bool immediate) noexcept {
  enabled_ = enabled;
  activeCount_ = std::clamp(count, 0, kMaxNodes);
  for (int i = 0; i < activeCount_; ++i) {
    const auto& n = nodes[i];
    nodeEnabled_[i] = n.enabled != 0;
    if (!nodeEnabled_[i]) continue;
    const auto fType = static_cast<DspFilterType>(std::clamp(n.filterType, 0, 6));
    const auto coeffs = BiquadFilter::design(
        fType,
        sampleRate_,
        std::clamp(static_cast<double>(n.frequencyHz), 15.0, sampleRate_ * 0.47),
        std::clamp(static_cast<double>(n.qFactor), 0.1, 20.0),
        std::clamp(static_cast<double>(n.gainDb), -24.0, 24.0));
    filters_[i].setTargetCoefficients(coeffs, immediate);
  }
}

void ParametricEqualizerModule::processSample(float& l, float& r) noexcept {
  if (!enabled_) return;
  for (int i = 0; i < activeCount_; ++i) {
    if (!nodeEnabled_[i]) continue;
    filters_[i].processSample(l, r, 0.02f);
  }
}

float ParametricEqualizerModule::magnitudeAt(double freqHz) const noexcept {
  if (!enabled_) return 1.0f;
  float total = 1.0f;
  for (int i = 0; i < activeCount_; ++i) {
    if (!nodeEnabled_[i]) continue;
    total *= BiquadFilter::magnitudeResponse(
        filters_[i].target(), sampleRate_, freqHz);
  }
  return total;
}

void DynamicEqualizerModule::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  reset();
}

void DynamicEqualizerModule::reset() noexcept {
  for (auto& b : bands_) {
    b.detectorBp.reset();
    b.dynamicFilter.reset();
    b.env = 0.0f;
    b.currentGainDb = 0.0f;
  }
}

void DynamicEqualizerModule::updateParameters(const DspParameters& params) noexcept {
  enabled_ = params.dynamicEqEnabled != 0;
  for (int i = 0; i < DESIBEATS_DYNAMIC_BANDS; ++i) {
    auto& b = bands_[i];
    b.config = params.dynamicBands[i];
    const double attSec = std::max(0.001, b.config.attackMs * 0.001);
    const double relSec = std::max(0.005, b.config.releaseMs * 0.001);
    b.attackCoeff = static_cast<float>(std::exp(-1.0 / (attSec * sampleRate_)));
    b.releaseCoeff = static_cast<float>(std::exp(-1.0 / (relSec * sampleRate_)));

    const double fc = std::clamp(static_cast<double>(b.config.frequencyHz), 20.0, sampleRate_ * 0.45);
    const double q = std::clamp(static_cast<double>(b.config.qFactor), 0.3, 12.0);
    if (std::abs(fc - b.lastFreq) > 0.1 || std::abs(q - b.lastQ) > 0.01) {
      b.lastFreq = fc;
      b.lastQ = q;
      b.detectorBp.setTargetCoefficients(
          BiquadFilter::design(DSP_FILTER_BAND_PASS, sampleRate_, fc, q, 0.0),
          true);
    }
  }
}

void DynamicEqualizerModule::processSample(float& l, float& r) noexcept {
  if (!enabled_) {
    for (auto& b : bands_) b.currentGainDb = 0.0f;
    return;
  }

  for (auto& b : bands_) {
    if (b.config.enabled == 0) {
      b.currentGainDb = 0.0f;
      continue;
    }

    float detL = l;
    float detR = r;
    b.detectorBp.processSample(detL, detR, 1.0f);
    const float peak = std::max(std::abs(detL), std::abs(detR));
    const float coeff = peak > b.env ? b.attackCoeff : b.releaseCoeff;
    b.env = flushDenormal(coeff * b.env + (1.0f - coeff) * peak);

    const float envDb = linearToDb(b.env);
    float targetGainDb = 0.0f;
    if (envDb > b.config.thresholdDb) {
      const float overDb = envDb - b.config.thresholdDb;
      const float ratio = std::max(1.0f, b.config.ratio);
      const float reduction = overDb * (1.0f - 1.0f / ratio);
      const float sign = b.config.maxGainDb < 0.0f ? -1.0f : 1.0f;
      targetGainDb = std::clamp(
          sign * reduction,
          -std::abs(b.config.maxGainDb),
          std::abs(b.config.maxGainDb));
    }

    // Update dynamic filter smoothly
    b.currentGainDb += (targetGainDb - b.currentGainDb) * 0.01f;
    if (std::abs(b.currentGainDb) > 0.02f) {
      b.dynamicFilter.setTargetCoefficients(
          BiquadFilter::design(
              DSP_FILTER_PEAK, sampleRate_, b.lastFreq, b.lastQ, b.currentGainDb),
          true);
      b.dynamicFilter.processSample(l, r, 1.0f);
    }
  }
}

float DynamicEqualizerModule::reductionDb(int band) const noexcept {
  if (band < 0 || band >= DESIBEATS_DYNAMIC_BANDS) return 0.0f;
  return bands_[band].currentGainDb;
}

}  // namespace desibeats
