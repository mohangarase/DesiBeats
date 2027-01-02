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
  bassCompAttackCoeff_ = static_cast<float>(std::exp(-1.0 / (0.004 * sampleRate_)));
  bassCompReleaseCoeff_ = static_cast<float>(std::exp(-1.0 / (0.130 * sampleRate_)));
  reset();
}

void BassAndHarmonicEngine::reset() noexcept {
  crossover_.reset();
  subsonicHpf_.reset();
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
  bassHighEnv_ = 0.0f;
  bassDynGainSmooth_ = 1.0f;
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

  // Clean 24Hz subsonic rumble filter keeps earbud diaphragms clean & stops 20Hz junk from wasting headroom
  subsonicHpf_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_HIGH_PASS, sampleRate_, 24.0, 0.707, 0.0),
      true);

  // Balanced BassWave curve: deep 44Hz sub weight + tight 72Hz chest punch + 220Hz mud cleanup
  const double rawSumDb = std::max(0.0f, params.subBassDb) +
                          std::max(0.0f, params.ultraBassDb) +
                          std::max(0.0f, params.extraBassDb);
  const double stackScale = rawSumDb > 12.0 ? (12.0 + (rawSumDb - 12.0) * 0.45) / rawSumDb : 1.0;

  subShelf_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_LOW_SHELF, sampleRate_, 44.0, 0.707, params.subBassDb * stackScale),
      immediate);
  ultraPeak_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 72.0, 1.10, params.ultraBassDb * stackScale),
      immediate);
  extraPeak_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, std::min(104.0, rangeMaxHz * 0.76), 1.05, params.extraBassDb * stackScale),
      immediate);
  clarityCut_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK,
          sampleRate_,
          220.0,
          1.25,
          -std::clamp(params.bassClarity, 0.0f, 1.0f) * 4.0),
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
      BiquadFilter::design(DSP_FILTER_LOW_PASS, sampleRate_, 72.0, 0.707, 0.0),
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

  // Bass Mono collapsing below crossover keeps sub phase-locked & earbud/speaker safe
  if (bassMono_) {
    const float monoLow = 0.5f * (lowL + lowR);
    lowL = monoLow;
    lowR = monoLow;
  }

  if (bassEnabled_) {
    subsonicHpf_.processSample(lowL, lowR, 1.0f);
    subShelf_.processSample(lowL, lowR, 0.02f);
    ultraPeak_.processSample(lowL, lowR, 0.02f);
    extraPeak_.processSample(lowL, lowR, 0.02f);

    // Tight transient kick punch (enhances attack snap cleanly without mushy sustain)
    if (punchAmount_ > 0.001f) {
      const float envIn = 0.5f * (std::abs(lowL) + std::abs(lowR));
      const float fastC = envIn > punchEnvFast_ ? punchAttackCoeff_ : punchFastDecayCoeff_;
      punchEnvFast_ = flushDenormal(fastC * punchEnvFast_ + (1.0f - fastC) * envIn);
      const float slowC = envIn > punchEnvSlow_ ? punchFastDecayCoeff_ : punchSlowDecayCoeff_;
      punchEnvSlow_ = flushDenormal(slowC * punchEnvSlow_ + (1.0f - slowC) * envIn);
      const float transient = std::max(0.0f, punchEnvFast_ - punchEnvSlow_);
      const float targetPunch = 1.0f + std::min(0.55f, transient * 2.2f * punchAmount_);
      punchGainSmooth_ = flushDenormal(0.992f * punchGainSmooth_ + 0.008f * targetPunch);
      lowL *= punchGainSmooth_;
      lowR *= punchGainSmooth_;
    } else {
      punchGainSmooth_ = 1.0f;
    }

    // True BassWave™ Independent Low-End Headroom Controller:
    // Smoothly rides ONLY lowL/lowR gain so (low + high) stays under Bluetooth-safe
    // headroom (-1.3 dBFS) WITHOUT phase cancellation, waveshaping fuzz, or ducking vocals!
    const float lowPeak = std::max(std::abs(lowL), std::abs(lowR));
    const float highPeak = std::max(std::abs(highL), std::abs(highR));
    const float cLow = lowPeak > bassCompEnv_ ? bassCompAttackCoeff_ : bassCompReleaseCoeff_;
    bassCompEnv_ = flushDenormal(cLow * bassCompEnv_ + (1.0f - cLow) * lowPeak);
    const float cHigh = highPeak > bassHighEnv_ ? bassCompAttackCoeff_ : bassCompReleaseCoeff_;
    bassHighEnv_ = flushDenormal(cHigh * bassHighEnv_ + (1.0f - cHigh) * highPeak);

    const float mixCeiling = 0.86f - bassCompAmount_ * 0.12f;  // 0.74..0.86 (-2.6 to -1.3 dBFS)
    const float availLow = std::max(0.22f, mixCeiling - bassHighEnv_ * 0.65f);
    const float targetBassGain = bassCompEnv_ > availLow
        ? std::max(0.28f, availLow / bassCompEnv_)
        : 1.0f;
    const float cGain = targetBassGain < bassDynGainSmooth_
        ? bassCompAttackCoeff_
        : bassCompReleaseCoeff_;
    bassDynGainSmooth_ = flushDenormal(
        cGain * bassDynGainSmooth_ + (1.0f - cGain) * targetBassGain);

    lowL *= bassDynGainSmooth_;
    lowR *= bassDynGainSmooth_;
  } else {
    bassDynGainSmooth_ = 1.0f;
  }

  // Musical psychoacoustic harmonic warmth (active only when explicitly enabled)
  float harmonicL = 0.0f;
  float harmonicR = 0.0f;
  if (harmonicEnabled_ && (harmonicIntensity_ > 0.001f || subHarmonicAmount_ > 0.001f)) {
    const float drive = 1.0f + harmonicSaturation_ * 2.4f;
    const float dL = std::tanh(lowL * drive);
    const float dR = std::tanh(lowR * drive);

    const float h2L = dL * dL;
    const float h2R = dR * dR;
    const float h3L = dL * dL * dL;
    const float h3R = dR * dR * dR;

    float synthL = (h2L * 0.70f + h3L * 0.30f) * harmonicIntensity_ * 0.46f;
    float synthR = (h2R * 0.70f + h3R * 0.30f) * harmonicIntensity_ * 0.46f;

    dcBlocker_.processSample(synthL, synthR, 1.0f);
    harmonicBandBp_.processSample(synthL, synthR, 1.0f);

    if (subHarmonicAmount_ > 0.001f) {
      const float monoLow = 0.5f * (lowL + lowR);
      if (prevMonoLow_ <= 0.0f && monoLow > 0.0f) {
        subFlipSignL_ = -subFlipSignL_;
        subFlipSignR_ = subFlipSignL_;
      }
      prevMonoLow_ = monoLow;
      subEnv_ = flushDenormal(0.994f * subEnv_ + 0.006f * std::abs(monoLow));
      float subL = subFlipSignL_ * subEnv_ * subHarmonicAmount_ * 0.26f;
      float subR = subFlipSignR_ * subEnv_ * subHarmonicAmount_ * 0.26f;
      subOctaveLp_.processSample(subL, subR, 1.0f);
      synthL += subL;
      synthR += subR;
    }

    harmonicL = synthL;
    harmonicR = synthR;
  }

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
          DSP_FILTER_PEAK, sampleRate_, 275.0, 1.15, -vocalClarity * 3.8),
      immediate);
  vocalPresence_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 2750.0, 0.85, vocalEnhance * 4.8),
      immediate);

  const double trebleDb = std::clamp(params.trebleEnhanceDb, -12.0f, 14.0f);
  const double detail = std::clamp(params.highFreqDetail, 0.0f, 1.0f);
  trebleAir_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_HIGH_SHELF, sampleRate_, 9000.0, 0.707, trebleDb),
      immediate);
  trebleDetail_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 12500.0, 1.15, detail * 4.2),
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

    const float drive = 1.0f + exciterDrive_ * 3.2f;
    const float satL = std::tanh(hiL * drive);
    const float satR = std::tanh(hiR * drive);

    // Warmth = 2nd harmonic asymmetry; Presence = 3rd harmonic sparkle
    float exL = (satL * satL * 0.40f * exciterWarmth_) +
                ((satL - hiL * 0.5f) * exciterPresence_);
    float exR = (satR * satR * 0.40f * exciterWarmth_) +
                ((satR - hiR * 0.5f) * exciterPresence_);

    exciterDcBlock_.processSample(exL, exR, 1.0f);
    const float mix = exciterIntensity_ * 0.28f;
    l += exL * mix;
    r += exR * mix;
  }
}

}  // namespace desibeats
