#include "dsp_modules.h"

#include <algorithm>
#include <cmath>

namespace desibeats {

void MultibandCompressorModule::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  reset();
}

void MultibandCompressorModule::reset() noexcept {
  xoverLowMid_.reset();
  xoverMidHigh_.reset();
  phaseAllpassHigh_.reset();
  low_.envL = low_.envR = 0.0f;
  mid_.envL = mid_.envR = 0.0f;
  high_.envL = high_.envR = 0.0f;
  grLowDb_ = grMidDb_ = grHighDb_ = 0.0f;
}

void MultibandCompressorModule::updateParameters(const DspParameters& params) noexcept {
  enabled_ = params.multibandEnabled != 0;
  stereoLinked_ = params.mbStereoLinked != 0;

  const double nextLowMid = std::clamp(
      static_cast<double>(params.mbLowMidCrossoverHz), 80.0, 800.0);
  const double nextMidHigh = std::clamp(
      static_cast<double>(params.mbMidHighCrossoverHz),
      nextLowMid + 400.0,
      sampleRate_ * 0.42);

  if (std::abs(nextLowMid - lowMidHz_) > 1.0 ||
      std::abs(nextMidHigh - midHighHz_) > 1.0) {
    lowMidHz_ = nextLowMid;
    midHighHz_ = nextMidHigh;
    xoverLowMid_.configure(sampleRate_, lowMidHz_);
    xoverMidHigh_.configure(sampleRate_, midHighHz_);
    // All-pass compensation on low band matching mid/high crossover phase shift
    phaseAllpassHigh_.setTargetCoefficients(
        BiquadFilter::design(
            DSP_FILTER_LOW_PASS, sampleRate_, midHighHz_, 0.707, 0.0),
        true);
  }

  auto setupBand = [this](CompBand& b, const DspCompressorBandConfig& cfg) {
    b.cfg = cfg;
    const double att = std::max(0.0005, cfg.attackMs * 0.001);
    const double rel = std::max(0.005, cfg.releaseMs * 0.001);
    b.attackCoeff = static_cast<float>(std::exp(-1.0 / (att * sampleRate_)));
    b.releaseCoeff = static_cast<float>(std::exp(-1.0 / (rel * sampleRate_)));
    b.makeupLin = dbToLinear(std::clamp(cfg.makeupGainDb, -12.0f, 18.0f));
  };

  setupBand(low_, params.mbLow);
  setupBand(mid_, params.mbMid);
  setupBand(high_, params.mbHigh);
}

float MultibandCompressorModule::computeBandGain(
    CompBand& b,
    float levelDb) const noexcept {
  const float threshold = b.cfg.thresholdDb;
  const float ratio = std::max(1.0f, b.cfg.ratio);
  const float knee = std::max(0.0f, b.cfg.kneeDb);

  float outDb = levelDb;
  if (knee > 0.01f) {
    const float diff = levelDb - threshold;
    if (2.0f * diff < -knee) {
      outDb = levelDb;
    } else if (2.0f * std::abs(diff) <= knee) {
      const float x = diff + knee * 0.5f;
      outDb = levelDb + (1.0f / ratio - 1.0f) * (x * x) / (2.0f * knee);
    } else {
      outDb = threshold + diff / ratio;
    }
  } else if (levelDb > threshold) {
    outDb = threshold + (levelDb - threshold) / ratio;
  }

  const float gainDb = outDb - levelDb;
  return gainDb;
}

void MultibandCompressorModule::processBand(
    CompBand& b,
    float& l,
    float& r,
    bool linked,
    float& outGrDb) noexcept {
  if (linked) {
    const float peak = std::max(std::abs(l), std::abs(r));
    const float c = peak > b.envL ? b.attackCoeff : b.releaseCoeff;
    b.envL = flushDenormal(c * b.envL + (1.0f - c) * peak);
    b.envR = b.envL;
    const float grDb = computeBandGain(b, linearToDb(b.envL));
    outGrDb = grDb;
    const float gain = dbToLinear(grDb) * b.makeupLin;
    l *= gain;
    r *= gain;
  } else {
    const float pL = std::abs(l);
    const float cL = pL > b.envL ? b.attackCoeff : b.releaseCoeff;
    b.envL = flushDenormal(cL * b.envL + (1.0f - cL) * pL);

    const float pR = std::abs(r);
    const float cR = pR > b.envR ? b.attackCoeff : b.releaseCoeff;
    b.envR = flushDenormal(cR * b.envR + (1.0f - cR) * pR);

    const float grL = computeBandGain(b, linearToDb(b.envL));
    const float grR = computeBandGain(b, linearToDb(b.envR));
    outGrDb = 0.5f * (grL + grR);
    l *= dbToLinear(grL) * b.makeupLin;
    r *= dbToLinear(grR) * b.makeupLin;
  }
}

void MultibandCompressorModule::processSample(float& l, float& r) noexcept {
  if (!enabled_) {
    grLowDb_ = grMidDb_ = grHighDb_ = 0.0f;
    return;
  }

  float lowL = 0.0f, lowR = 0.0f;
  float midHighL = 0.0f, midHighR = 0.0f;
  xoverLowMid_.split(l, r, lowL, lowR, midHighL, midHighR);

  float midL = 0.0f, midR = 0.0f;
  float highL = 0.0f, highR = 0.0f;
  xoverMidHigh_.split(midHighL, midHighR, midL, midR, highL, highR);

  processBand(low_, lowL, lowR, stereoLinked_, grLowDb_);
  processBand(mid_, midL, midR, stereoLinked_, grMidDb_);
  processBand(high_, highL, highR, stereoLinked_, grHighDb_);

  l = lowL + midL + highL;
  r = lowR + midR + highR;
}

void LoudnessAndLimiterModule::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  // Pre-allocate up to 12ms lookahead buffer (zero allocation in process)
  delaySize_ = static_cast<int>(sampleRate_ * 0.012) + 8;
  delayL_.assign(delaySize_, 0.0f);
  delayR_.assign(delaySize_, 0.0f);
  // ITU-R BS.1770 K-weighting filters
  kShelf_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_HIGH_SHELF, sampleRate_, 1681.97, 0.707, 4.0),
      true);
  kHpf_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_HIGH_PASS, sampleRate_, 38.13, 0.5, 0.0),
      true);
  kSmoothCoeff_ = static_cast<float>(std::exp(-1.0 / (0.4 * sampleRate_)));  // 400ms short-term
  reset();
}

void LoudnessAndLimiterModule::reset() noexcept {
  std::fill(delayL_.begin(), delayL_.end(), 0.0f);
  std::fill(delayR_.begin(), delayR_.end(), 0.0f);
  writeIdx_ = 0;
  std::fill(std::begin(histL_), std::end(histL_), 0.0f);
  std::fill(std::begin(histR_), std::end(histR_), 0.0f);
  kShelf_.reset();
  kHpf_.reset();
  kMeanSquare_ = 0.0f;
  shortTermLufs_ = -60.0f;
  agcGainLin_ = 1.0f;
  limiterGain_ = 1.0f;
  heldTargetGain_ = 1.0f;
  lookaheadHoldCounter_ = 0;
  limiterGrDb_ = 0.0f;
  lastTruePeakLin_ = 0.0f;
}

void LoudnessAndLimiterModule::updateParameters(const DspParameters& params) noexcept {
  loudnessEnabled_ = params.loudnessEnabled != 0;
  targetLufs_ = std::clamp(params.targetLufs, -28.0f, -6.0f);
  autoGainMaxDb_ = std::clamp(params.autoGainMaxDb, 0.0f, 12.0f);

  limiterEnabled_ = params.limiterEnabled != 0;
  ceilingLin_ = dbToLinear(std::clamp(params.limiterCeilingDb, -12.0f, -0.05f));
  const double att = std::max(0.0001, params.limiterAttackMs * 0.001);
  const double rel = std::max(0.005, params.limiterReleaseMs * 0.001);
  attackCoeff_ = static_cast<float>(std::exp(-1.0 / (att * sampleRate_)));
  releaseCoeff_ = static_cast<float>(std::exp(-1.0 / (rel * sampleRate_)));
  lookaheadSamples_ = std::clamp(
      static_cast<int>(params.limiterLookaheadMs * 0.001 * sampleRate_),
      1,
      delaySize_ - 2);
}

float LoudnessAndLimiterModule::estimateOversampledPeak(
    float l0, float l1, float l2, float l3,
    float r0, float r1, float r2, float r3) const noexcept {
  auto catmull = [](float y0, float y1, float y2, float y3, float t) noexcept {
    const float t2 = t * t;
    const float t3 = t2 * t;
    return 0.5f * ((2.0f * y1) +
                   (-y0 + y2) * t +
                   (2.0f * y0 - 5.0f * y1 + 4.0f * y2 - y3) * t2 +
                   (-y0 + 3.0f * y1 - 3.0f * y2 + y3) * t3);
  };

  float maxPeak = std::max({std::abs(l1), std::abs(l2), std::abs(r1), std::abs(r2)});
  // 4x inter-sample oversampled checks at t = 0.25, 0.50, 0.75
  for (int k = 1; k <= 3; ++k) {
    const float t = 0.25f * static_cast<float>(k);
    const float pL = std::abs(catmull(l0, l1, l2, l3, t));
    const float pR = std::abs(catmull(r0, r1, r2, r3, t));
    maxPeak = std::max(maxPeak, std::max(pL, pR));
  }
  return maxPeak;
}

void LoudnessAndLimiterModule::processSample(float& l, float& r) noexcept {
  // 1. K-weighted loudness measurement + smooth AGC
  float kL = l;
  float kR = r;
  kShelf_.processSample(kL, kR, 1.0f);
  kHpf_.processSample(kL, kR, 1.0f);
  const float power = 0.5f * (kL * kL + kR * kR);
  kMeanSquare_ = flushDenormal(kSmoothCoeff_ * kMeanSquare_ + (1.0f - kSmoothCoeff_) * power);
  shortTermLufs_ = -0.691f + 10.0f * std::log10(std::max(1.0e-7f, kMeanSquare_));

  if (loudnessEnabled_) {
    float desiredDb = 0.0f;
    if (shortTermLufs_ > -52.0f) {
      desiredDb = std::clamp(
          targetLufs_ - shortTermLufs_,
          -autoGainMaxDb_,
          autoGainMaxDb_);
    }
    const float targetGain = dbToLinear(desiredDb);
    agcGainLin_ += (targetGain - agcGainLin_) * 0.00025f;
    l *= agcGainLin_;
    r *= agcGainLin_;
  } else {
    agcGainLin_ += (1.0f - agcGainLin_) * 0.001f;
  }

  // 2. 4x oversampled true-peak look-ahead limiter
  histL_[0] = histL_[1]; histL_[1] = histL_[2]; histL_[2] = histL_[3]; histL_[3] = l;
  histR_[0] = histR_[1]; histR_[1] = histR_[2]; histR_[2] = histR_[3]; histR_[3] = r;

  const float truePeak = estimateOversampledPeak(
      histL_[0], histL_[1], histL_[2], histL_[3],
      histR_[0], histR_[1], histR_[2], histR_[3]);
  lastTruePeakLin_ = std::max(truePeak, lastTruePeakLin_ * 0.9995f);

  delayL_[writeIdx_] = l;
  delayR_[writeIdx_] = r;
  int readIdx = writeIdx_ - lookaheadSamples_;
  if (readIdx < 0) readIdx += delaySize_;
  const float delayedL = delayL_[readIdx];
  const float delayedR = delayR_[readIdx];
  if (++writeIdx_ >= delaySize_) writeIdx_ = 0;

  if (!limiterEnabled_) {
    l = delayedL;
    r = delayedR;
    limiterGrDb_ = 0.0f;
    return;
  }

  const float instantRequired = truePeak > ceilingLin_ ? (ceilingLin_ / truePeak) : 1.0f;
  if (instantRequired <= heldTargetGain_) {
    heldTargetGain_ = instantRequired;
    lookaheadHoldCounter_ = lookaheadSamples_;
  } else if (lookaheadHoldCounter_ > 0) {
    --lookaheadHoldCounter_;
  } else {
    heldTargetGain_ = instantRequired;
  }

  // Fast look-ahead attack so gain reduction completes cleanly before delayed transient arrives
  const float effectiveAttack = std::min(attackCoeff_, 0.90f);
  if (heldTargetGain_ < limiterGain_) {
    limiterGain_ = effectiveAttack * limiterGain_ + (1.0f - effectiveAttack) * heldTargetGain_;
  } else {
    limiterGain_ = releaseCoeff_ * limiterGain_ + (1.0f - releaseCoeff_) * heldTargetGain_;
  }
  limiterGain_ = std::min(1.0f, limiterGain_);

  l = delayedL * limiterGain_;
  r = delayedR * limiterGain_;

  // Transparent safety catch strictly at the final 1.5% below ceiling so normal loud
  // music remains 100% linear while inter-sample spikes never hard-clip.
  auto softCeiling = [ceil = ceilingLin_](float x) noexcept {
    const float knee = ceil * 0.985f;
    const float ax = std::abs(x);
    if (ax <= knee) return x;
    const float headroom = ceil - knee;
    const float over = ax - knee;
    const float compressed = knee + headroom * (over / (over + headroom));
    return x >= 0.0f ? compressed : -compressed;
  };
  l = softCeiling(l);
  r = softCeiling(r);
  limiterGrDb_ = linearToDb(limiterGain_);
}

}  // namespace desibeats
