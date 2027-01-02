#include "dsp_modules.h"

#include <algorithm>
#include <cmath>

namespace desibeats {

void BassAndHarmonicEngine::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  // Sample-rate calibrated envelopes prevent low-frequency waveform ripple distortion
  punchAttackCoeff_ = static_cast<float>(std::exp(-1.0 / (0.008 * sampleRate_)));
  punchFastDecayCoeff_ = static_cast<float>(std::exp(-1.0 / (0.055 * sampleRate_)));
  punchSlowDecayCoeff_ = static_cast<float>(std::exp(-1.0 / (0.240 * sampleRate_)));
  bassCompAttackCoeff_ = static_cast<float>(std::exp(-1.0 / (0.005 * sampleRate_)));
  bassCompReleaseCoeff_ = static_cast<float>(std::exp(-1.0 / (0.110 * sampleRate_)));
  reset();
}

void BassAndHarmonicEngine::reset() noexcept {
  crossover_.reset();
  subShelf_.reset();
  ultraPeak_.reset();
  extraPeak_.reset();
  clarityCut_.reset();
  harmonicBandBp_.reset();
  dcBlocker_.reset();
  subOctaveLp_.reset();
  punchEnvFast_ = 0.0f;
  punchEnvSlow_ = 0.0f;
  punchGainSmooth_ = 1.0f;
  bassCompEnv_ = 0.0f;
  prevMonoLow_ = 0.0f;
  subFlipSignL_ = 1.0f;
  subFlipSignR_ = 1.0f;
  subEnv_ = 0.0f;
}

void BassAndHarmonicEngine::updateParameters(
    const DspParameters& params,
    bool immediate) noexcept {
  bassEnabled_ = params.bassEnabled != 0;
  bassMono_ = params.bassMonoEnabled != 0;
  harmonicEnabled_ = params.harmonicBassEnabled != 0;

  const double crossoverHz = std::clamp(
      static_cast<double>(params.bassCrossoverHz), 55.0, 250.0);
  const double rangeMaxHz = std::clamp(
      static_cast<double>(params.bassRangeMaxHz), 75.0, 320.0);

  crossover_.configure(sampleRate_, crossoverHz);

  // Soft gain scaling prevents uncontrolled overload when Sub + Ultra + Extra are all stacked high
  const double rawSumDb = std::max(0.0f, params.subBassDb) +
                          std::max(0.0f, params.ultraBassDb) +
                          std::max(0.0f, params.extraBassDb);
  const double stackScale = rawSumDb > 14.0 ? (14.0 + (rawSumDb - 14.0) * 0.48) / rawSumDb : 1.0;

  // Dynamic BassWave centers: deep 42Hz sub weight + tight 68Hz chest punch + 215Hz mud cleanup
  subShelf_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_LOW_SHELF, sampleRate_, 42.0, 0.707, params.subBassDb * stackScale),
      immediate);
  ultraPeak_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 68.0, 1.15, params.ultraBassDb * stackScale),
      immediate);
  extraPeak_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, std::min(98.0, rangeMaxHz * 0.74), 1.05, params.extraBassDb * stackScale),
      immediate);
  clarityCut_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK,
          sampleRate_,
          215.0,
          1.30,
          -std::clamp(params.bassClarity, 0.0f, 1.0f) * 4.2),
      immediate);

  harmonicBandBp_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_BAND_PASS,
          sampleRate_,
          std::clamp(rangeMaxHz * 0.85, 85.0, 210.0),
          0.85,
          0.0),
      true);
  dcBlocker_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_HIGH_PASS, sampleRate_, 28.0, 0.707, 0.0),
      true);
  subOctaveLp_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_LOW_PASS, sampleRate_, 78.0, 0.707, 0.0),
      true);

  punchAmount_ = std::clamp(params.punchBassIntensity, 0.0f, 1.0f);
  bassCompAmount_ = std::clamp(params.bassCompressorAmount, 0.0f, 1.0f);
  harmonicIntensity_ = std::clamp(params.harmonicIntensity, 0.0f, 1.0f);
  subHarmonicAmount_ = std::clamp(params.subHarmonicAmount, 0.0f, 1.0f);
  harmonicSaturation_ = std::clamp(params.harmonicSaturation, 0.0f, 1.0f);
}

void BassAndHarmonicEngine::processSample(float& l, float& r) noexcept {
  if (!bassEnabled_ && !harmonicEnabled_) return;

  float lowL = 0.0f, lowR = 0.0f;
  float highL = 0.0f, highR = 0.0f;
  crossover_.split(l, r, lowL, lowR, highL, highR);

  // Bass Mono collapsing below crossover keeps sub phase-locked & speaker-safe
  if (bassMono_) {
    const float monoLow = 0.5f * (lowL + lowR);
    lowL = monoLow;
    lowR = monoLow;
  }

  if (bassEnabled_) {
    const float dryLowL = lowL;
    const float dryLowR = lowR;

    subShelf_.processSample(lowL, lowR, 0.02f);
    ultraPeak_.processSample(lowL, lowR, 0.02f);
    extraPeak_.processSample(lowL, lowR, 0.02f);

    // Smooth transient kick punch (enhances attack snap without squashing sustain)
    if (punchAmount_ > 0.001f) {
      const float envIn = 0.5f * (std::abs(lowL) + std::abs(lowR));
      const float fastC = envIn > punchEnvFast_ ? punchAttackCoeff_ : punchFastDecayCoeff_;
      punchEnvFast_ = flushDenormal(fastC * punchEnvFast_ + (1.0f - fastC) * envIn);
      const float slowC = envIn > punchEnvSlow_ ? punchFastDecayCoeff_ : punchSlowDecayCoeff_;
      punchEnvSlow_ = flushDenormal(slowC * punchEnvSlow_ + (1.0f - slowC) * envIn);
      const float transient = std::max(0.0f, punchEnvFast_ - punchEnvSlow_);
      const float targetPunch = 1.0f + std::min(0.65f, transient * 2.5f * punchAmount_);
      punchGainSmooth_ = flushDenormal(0.992f * punchGainSmooth_ + 0.008f * targetPunch);
      lowL *= punchGainSmooth_;
      lowR *= punchGainSmooth_;
    } else {
      punchGainSmooth_ = 1.0f;
    }

    // Dynamic Headroom BassWave leveling: preserves 100% sub & punch up to high peaks,
    // and smoothly blends only excess boost down near 0 dBFS so vocals & kicks never pump!
    const float fullInPeak = std::max(std::abs(l), std::abs(r));
    const float lowOutPeak = std::max(std::abs(lowL), std::abs(lowR));
    const float peak = std::max(lowOutPeak, fullInPeak * 0.92f);
    const float c = peak > bassCompEnv_ ? bassCompAttackCoeff_ : bassCompReleaseCoeff_;
    bassCompEnv_ = flushDenormal(c * bassCompEnv_ + (1.0f - c) * peak);
    const float threshold = 0.78f - bassCompAmount_ * 0.16f;  // 0.62..0.78 (no flat squashing!)
    if (bassCompEnv_ > threshold) {
      const float excess = std::clamp((bassCompEnv_ - threshold) / (1.05f - threshold), 0.0f, 0.85f);
      // Morph cleanly back toward unboosted low end instead of ducking below dry level
      lowL = lowL * (1.0f - excess * 0.55f) + dryLowL * (excess * 0.55f);
      lowR = lowR * (1.0f - excess * 0.55f) + dryLowR * (excess * 0.55f);
    }
  }

  // Musical psychoacoustic harmonic bass warmth (clear sub perception on phones & earbuds)
  float harmonicL = 0.0f;
  float harmonicR = 0.0f;
  if (harmonicEnabled_ && (harmonicIntensity_ > 0.001f || subHarmonicAmount_ > 0.001f)) {
    const float drive = 1.0f + harmonicSaturation_ * 2.4f;
    const float dL = std::tanh(lowL * drive);
    const float dR = std::tanh(lowR * drive);

    float h2L = dL * dL;
    float h2R = dR * dR;
    const float h3L = dL * dL * dL;
    const float h3R = dR * dR * dR;

    float synthL = (h2L * 0.70f + h3L * 0.30f) * harmonicIntensity_ * 0.48f;
    float synthR = (h2R * 0.70f + h3R * 0.30f) * harmonicIntensity_ * 0.48f;

    dcBlocker_.processSample(synthL, synthR, 1.0f);
    harmonicBandBp_.processSample(synthL, synthR, 1.0f);

    if (subHarmonicAmount_ > 0.001f) {
      const float monoLow = 0.5f * (lowL + lowR);
      if (prevMonoLow_ <= 0.0f && monoLow > 0.0f) {
        subFlipSignL_ = -subFlipSignL_;
        subFlipSignR_ = subFlipSignL_;
      }
      prevMonoLow_ = monoLow;
      subEnv_ = flushDenormal(0.992f * subEnv_ + 0.008f * std::abs(monoLow));
      float subL = subFlipSignL_ * subEnv_ * subHarmonicAmount_ * 0.42f;
      float subR = subFlipSignR_ * subEnv_ * subHarmonicAmount_ * 0.42f;
      subOctaveLp_.processSample(subL, subR, 1.0f);
      synthL += subL;
      synthR += subR;
    }

    harmonicL = synthL;
    harmonicR = synthR;
  }

  // Transparent soft-knee guard only above 0.92 linear (-0.7 dBFS)
  auto protectClip = [](float x) noexcept {
    constexpr float kKnee = 0.92f;
    const float ax = std::abs(x);
    if (ax <= kKnee) return x;
    const float over = std::tanh((ax - kKnee) / (1.0f - kKnee)) * (1.0f - kKnee);
    return x >= 0.0f ? (kKnee + over) : -(kKnee + over);
  };
  lowL = protectClip(lowL);
  lowR = protectClip(lowR);

  l = lowL + highL + harmonicL;
  r = lowR + highR + harmonicR;

  if (bassEnabled_) {
    clarityCut_.processSample(l, r, 0.02f);
  }
}

void VocalTrebleExciterModule::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  reset();
}

void VocalTrebleExciterModule::reset() noexcept {
  vocalMudTrim_.reset();
  vocalPresence_.reset();
  trebleAir_.reset();
  trebleDetail_.reset();
  exciterHpf_.reset();
  exciterDcBlock_.reset();
}

void VocalTrebleExciterModule::updateParameters(
    const DspParameters& params,
    bool immediate) noexcept {
  vocalEnabled_ = params.vocalEnabled != 0;
  trebleEnabled_ = params.trebleEnabled != 0;
  exciterEnabled_ = params.exciterEnabled != 0;

  const double vocalClarity = std::clamp(params.vocalClarityAmount, 0.0f, 1.0f);
  const double vocalEnhance = std::clamp(params.vocalEnhanceAmount, 0.0f, 1.0f);
  vocalMudTrim_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 290.0, 1.2, -vocalClarity * 3.5),
      immediate);
  vocalPresence_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 2600.0, 0.9, vocalEnhance * 6.0),
      immediate);

  const double trebleDb = std::clamp(params.trebleEnhanceDb, -12.0f, 14.0f);
  const double detail = std::clamp(params.highFreqDetail, 0.0f, 1.0f);
  trebleAir_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_HIGH_SHELF, sampleRate_, 8500.0, 0.707, trebleDb),
      immediate);
  trebleDetail_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 12000.0, 1.2, detail * 5.0),
      immediate);

  const double exciterHz = std::clamp(
      static_cast<double>(params.exciterHighFreqHz), 1500.0, 10000.0);
  exciterHpf_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_HIGH_PASS, sampleRate_, exciterHz, 0.707, 0.0),
      true);
  exciterDcBlock_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_HIGH_PASS, sampleRate_, 40.0, 0.707, 0.0),
      true);

  exciterIntensity_ = std::clamp(params.exciterIntensity, 0.0f, 1.0f);
  exciterDrive_ = std::clamp(params.exciterDrive, 0.0f, 1.0f);
  exciterWarmth_ = std::clamp(params.exciterWarmth, 0.0f, 1.0f);
  exciterPresence_ = std::clamp(params.exciterPresence, 0.0f, 1.0f);
}

void VocalTrebleExciterModule::processSample(float& l, float& r) noexcept {
  if (vocalEnabled_) {
    vocalMudTrim_.processSample(l, r, 0.02f);
    vocalPresence_.processSample(l, r, 0.02f);
  }
  if (trebleEnabled_) {
    trebleAir_.processSample(l, r, 0.02f);
    trebleDetail_.processSample(l, r, 0.02f);
  }
  if (exciterEnabled_ && exciterIntensity_ > 0.001f) {
    float hiL = l;
    float hiR = r;
    exciterHpf_.processSample(hiL, hiR, 1.0f);

    const float drive = 1.0f + exciterDrive_ * 4.0f;
    const float satL = std::tanh(hiL * drive);
    const float satR = std::tanh(hiR * drive);

    // Warmth = 2nd harmonic asymmetry; Presence = 3rd harmonic sparkle
    float exL = (satL * satL * 0.45f * exciterWarmth_) +
                ((satL - hiL * 0.5f) * exciterPresence_);
    float exR = (satR * satR * 0.45f * exciterWarmth_) +
                ((satR - hiR * 0.5f) * exciterPresence_);

    exciterDcBlock_.processSample(exL, exR, 1.0f);
    const float mix = exciterIntensity_ * 0.35f;
    l += exL * mix;
    r += exR * mix;
  }
}

}  // namespace desibeats
