#include "dsp_modules.h"

#include <algorithm>
#include <cmath>

namespace desibeats {

void BassAndHarmonicEngine::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  // Sample-rate calibrated envelopes prevent low-frequency waveform ripple distortion
  punchAttackCoeff_ = static_cast<float>(std::exp(-1.0 / (0.005 * sampleRate_)));
  punchFastDecayCoeff_ = static_cast<float>(std::exp(-1.0 / (0.045 * sampleRate_)));
  punchSlowDecayCoeff_ = static_cast<float>(std::exp(-1.0 / (0.200 * sampleRate_)));
  adaptiveAttackCoeff_ = static_cast<float>(std::exp(-1.0 / (0.160 * sampleRate_)));
  adaptiveReleaseCoeff_ = static_cast<float>(std::exp(-1.0 / (0.700 * sampleRate_)));
  bassCompAttackCoeff_ = static_cast<float>(std::exp(-1.0 / (0.002 * sampleRate_)));
  bassCompReleaseCoeff_ = static_cast<float>(std::exp(-1.0 / (0.045 * sampleRate_)));
  reset();
}

void BassAndHarmonicEngine::reset() noexcept {
  crossover_.reset();
  subsonicHpf_.reset();
  subShelf_.reset();
  ultraPeak_.reset();
  extraPeak_.reset();
  clarityCut_.reset();
  subBandLp_.reset();
  harmonicBandBp_.reset();
  dcBlocker_.reset();
  subOctaveLp_.reset();
  punchEnvFast_ = 0.0f;
  punchEnvSlow_ = 0.0f;
  punchGainSmooth_ = 1.0f;
  adaptiveLowEnv_ = 0.0f;
  adaptiveFullEnv_ = 0.0f;
  adaptiveBassGain_ = 1.0f;
  subBandEnv_ = 0.0f;
  midBandEnv_ = 0.0f;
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
  adaptiveBassEnabled_ = params.adaptiveBassEnabled != 0;
  bassDynamicsEnabled_ = params.bassDynamicsEnabled != 0;
  bassTightness_ = std::clamp(params.bassTightness, 0.0f, 1.0f);

  const double crossoverHz = std::clamp(
      static_cast<double>(params.bassCrossoverHz), 55.0, 250.0);
  const double rangeMaxHz = std::clamp(
      static_cast<double>(params.bassRangeMaxHz), 75.0, 320.0);

  crossover_.configure(sampleRate_, crossoverHz);

  // Clean 24Hz subsonic rumble filter keeps earbud diaphragms clean & stops 20Hz junk from wasting headroom
  subsonicHpf_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_HIGH_PASS, sampleRate_, 24.0, 0.707, 0.0),
      true);
  subBandLp_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_LOW_PASS, sampleRate_, 62.0, 0.707, 0.0),
      true);

  // Balanced BassWave curve: deep 44Hz sub weight + tight 72Hz chest punch + 115-160Hz warmth + 220Hz mud cleanup
  const double rawSumDb = std::max(0.0f, params.subBassDb) +
                          std::max(0.0f, params.ultraBassDb) +
                          std::max(0.0f, params.extraBassDb);
  const double stackScale = rawSumDb > 13.0 ? (13.0 + (rawSumDb - 13.0) * 0.42) / rawSumDb : 1.0;

  // Higher bassTightness slightly tightens Q on resonant mid-bass and deepens mud cleanup
  const double tightQ = 1.05 + bassTightness_ * 0.35;

  subShelf_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_LOW_SHELF, sampleRate_, 44.0, 0.707, params.subBassDb * stackScale),
      immediate);
  ultraPeak_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 72.0, tightQ, params.ultraBassDb * stackScale),
      immediate);
  extraPeak_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK,
          sampleRate_,
          std::clamp(rangeMaxHz * 0.86, 100.0, 210.0),
          tightQ,
          params.extraBassDb * stackScale),
      immediate);
  const double clarityCutDb =
      -(std::clamp(params.bassClarity, 0.0f, 1.0f) * 1.8 + bassTightness_ * 0.8);
  clarityCut_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK,
          sampleRate_,
          215.0,
          1.35,
          std::clamp(clarityCutDb, -2.6, 0.0)),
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
  hasBassBoost_ = (params.subBassDb > 0.1f || params.ultraBassDb > 0.1f ||
                   params.extraBassDb > 0.1f || punchAmount_ > 0.01f);
}

void BassAndHarmonicEngine::processSample(float& l, float& r) noexcept {
  if (!bassEnabled_ && !harmonicEnabled_) return;
  if (!std::isfinite(l) || !std::isfinite(r)) {
    l = 0.0f;
    r = 0.0f;
    return;
  }

  float lowL = 0.0f, lowR = 0.0f;
  float highL = 0.0f, highR = 0.0f;
  crossover_.split(l, r, lowL, lowR, highL, highR);

  // Bass Mono collapsing below crossover keeps sub phase-locked & earbud/speaker safe
  if (bassMono_) {
    const float monoLow = 0.5f * (lowL + lowR);
    lowL = monoLow;
    lowR = monoLow;
  }

  const float rawLowPeak = std::max(std::abs(lowL), std::abs(lowR));
  const float highPeak = std::max(std::abs(highL), std::abs(highR));

  // Adaptive Bass Response: tracks incoming bass-to-mix ratio with slow hysteresis so
  // bass-heavy EDM/Hip-Hop dials back excess boost, while thin/acoustic songs stay full & warm.
  float adaptGain = 1.0f;
  if (bassEnabled_ && adaptiveBassEnabled_ && hasBassBoost_) {
    const float rawFull = std::max(rawLowPeak, highPeak);
    const float cLow = rawLowPeak > adaptiveLowEnv_ ? adaptiveAttackCoeff_ : adaptiveReleaseCoeff_;
    adaptiveLowEnv_ = flushDenormal(cLow * adaptiveLowEnv_ + (1.0f - cLow) * rawLowPeak);
    const float cFull = rawFull > adaptiveFullEnv_ ? adaptiveAttackCoeff_ : adaptiveReleaseCoeff_;
    adaptiveFullEnv_ = flushDenormal(cFull * adaptiveFullEnv_ + (1.0f - cFull) * rawFull);

    float targetAdapt = 1.0f;
    if (adaptiveFullEnv_ > 0.015f) {
      const float bassRatio = adaptiveLowEnv_ / (adaptiveFullEnv_ + 1.0e-4f);
      // Deadband [0.44..0.64]: keeps DJ/EDM bass bold while lifting thin acoustic mixes warmly
      if (bassRatio > 0.64f) {
        const float excess = std::clamp((bassRatio - 0.64f) / 0.36f, 0.0f, 1.0f);
        targetAdapt = 1.0f - excess * 0.08f;
      } else if (bassRatio < 0.44f) {
        const float deficit = std::clamp((0.44f - bassRatio) / 0.35f, 0.0f, 1.0f);
        targetAdapt = 1.0f + deficit * 0.20f;
      }
    }
    adaptiveBassGain_ = flushDenormal(0.9995f * adaptiveBassGain_ + 0.0005f * targetAdapt);
    adaptGain = adaptiveBassGain_;
  } else {
    adaptiveBassGain_ = 1.0f;
  }

  if (bassEnabled_) {
    subsonicHpf_.processSample(lowL, lowR, 1.0f);
    subShelf_.processSample(lowL, lowR, 0.02f);
    ultraPeak_.processSample(lowL, lowR, 0.02f);
    extraPeak_.processSample(lowL, lowR, 0.02f);

    // Intelligent Kick Punch + Tightness decay control:
    // Distinguishes transient kick attack from sustained rumble so drums punch without booming.
    if (punchAmount_ > 0.001f || bassTightness_ > 0.001f) {
      const float envIn = 0.5f * (std::abs(lowL) + std::abs(lowR));
      const float fastC = envIn > punchEnvFast_ ? punchAttackCoeff_ : punchFastDecayCoeff_;
      punchEnvFast_ = flushDenormal(fastC * punchEnvFast_ + (1.0f - fastC) * envIn);
      const float slowC = envIn > punchEnvSlow_ ? punchFastDecayCoeff_ : punchSlowDecayCoeff_;
      punchEnvSlow_ = flushDenormal(slowC * punchEnvSlow_ + (1.0f - slowC) * envIn);
      const float transient = std::max(0.0f, punchEnvFast_ - punchEnvSlow_);
      const float sustainFloor = std::max(0.0f, punchEnvSlow_ - transient * 0.6f);
      const float punchScale = 1.0f + std::min(0.58f, transient * 2.4f * punchAmount_);
      // High bassTightness trims sluggish sustained boom slightly after the kick transient passes
      const float tightDamping =
          1.0f - std::min(0.22f, sustainFloor * 0.55f * bassTightness_);
      const float targetPunch = std::clamp(punchScale * tightDamping, 0.78f, 1.58f);
      punchGainSmooth_ = flushDenormal(0.992f * punchGainSmooth_ + 0.008f * targetPunch);
      lowL *= punchGainSmooth_;
      lowR *= punchGainSmooth_;
    } else {
      punchGainSmooth_ = 1.0f;
    }

    lowL *= adaptGain;
    lowR *= adaptGain;

    // Frequency-Dependent Bass Dynamics + Headroom Protection:
    // Tracks sub (<62 Hz), mid-bass (62-125 Hz), and high (vocals/instruments) independently.
    // Smoothly scales ONLY lowL/lowR so vocals & instruments NEVER duck and earbuds stay clip-free.
    float subProbeL = lowL;
    float subProbeR = lowR;
    subBandLp_.processSample(subProbeL, subProbeR, 1.0f);
    const float subPeak = std::max(std::abs(subProbeL), std::abs(subProbeR));
    const float lowPeak = std::max(std::abs(lowL), std::abs(lowR));
    const float midLowPeak = std::max(0.0f, lowPeak - subPeak * 0.45f);

    const float cSub = subPeak > subBandEnv_ ? bassCompAttackCoeff_ : bassCompReleaseCoeff_;
    subBandEnv_ = flushDenormal(cSub * subBandEnv_ + (1.0f - cSub) * subPeak);
    const float cMid = midLowPeak > midBandEnv_ ? bassCompAttackCoeff_ : bassCompReleaseCoeff_;
    midBandEnv_ = flushDenormal(cMid * midBandEnv_ + (1.0f - cMid) * midLowPeak);
    const float cLow = lowPeak > bassCompEnv_ ? bassCompAttackCoeff_ : bassCompReleaseCoeff_;
    bassCompEnv_ = flushDenormal(cLow * bassCompEnv_ + (1.0f - cLow) * lowPeak);
    const float cHigh = highPeak > bassHighEnv_ ? bassCompAttackCoeff_ : bassCompReleaseCoeff_;
    bassHighEnv_ = flushDenormal(cHigh * bassHighEnv_ + (1.0f - cHigh) * highPeak);

    if (bassDynamicsEnabled_) {
      const float effectiveComp = std::max(bassCompAmount_, 0.15f + bassTightness_ * 0.18f);
      const float mixCeiling = 0.88f - effectiveComp * 0.06f;  // 0.82..0.88 (-1.7 to -1.1 dBFS)
      const float availLow = std::max(0.32f, mixCeiling - bassHighEnv_ * 0.60f);
      const float freqLoad = std::max(bassCompEnv_, subBandEnv_ * 0.75f + midBandEnv_ * 0.30f);
      const float targetBassGain = freqLoad > availLow
          ? std::max(0.45f, availLow / freqLoad)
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

    // Split-band anti-ducking guard: trims ONLY low-end instantaneous excess (including
    // headroom reserve for post-stage Vocal/Treble boost) so (low + high) stays below
    // master limiter threshold and vocals/instruments NEVER duck!
    auto shapeLowForVocals = [](float low, float high) noexcept -> float {
      constexpr float kSplitCeil = 0.86f;
      const float reservedHigh = std::abs(high) * 1.25f;
      if (std::abs(low) + reservedHigh <= kSplitCeil) return low;
      const float maxLowMag = std::max(0.15f, kSplitCeil - reservedHigh);
      const float ax = std::abs(low);
      if (ax <= maxLowMag) return low;
      const float knee = maxLowMag * 0.86f;
      if (ax <= knee) return low;
      const float span = maxLowMag - knee;
      const float over = ax - knee;
      const float outMag = knee + span * (over / (over + span));
      return low >= 0.0f ? outMag : -outMag;
    };
    lowL = shapeLowForVocals(lowL, highL);
    lowR = shapeLowForVocals(lowR, highR);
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
          DSP_FILTER_PEAK, sampleRate_, 265.0, 1.25, -vocalClarity * 2.0),
      immediate);
  vocalPresence_.setTargetCoefficients(
      BiquadFilter::design(
          DSP_FILTER_PEAK, sampleRate_, 2700.0, 0.80, vocalEnhance * 5.6),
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
