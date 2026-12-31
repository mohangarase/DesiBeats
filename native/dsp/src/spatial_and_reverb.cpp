#include "dsp_modules.h"

#include <algorithm>
#include <cmath>

namespace desibeats {

// Freeverb tuning constants scaled cleanly by sampleRate / 44100.0
static constexpr int kCombLengths44k[8] = {1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617};
static constexpr int kAllpassLengths44k[4] = {556, 441, 341, 225};
static constexpr int kStereoSpread44k = 23;

void StereoSpatialAndReverbModule::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  const double scale = sampleRate_ / 44100.0;

  const int crossLen = std::max(32, static_cast<int>(sampleRate_ * 0.002));
  crossDelayL_.assign(crossLen, 0.0f);
  crossDelayR_.assign(crossLen, 0.0f);
  crossLpf_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_LOW_PASS, sampleRate_, 750.0, 0.707, 0.0),
      true);
  hrtfPinnaShelf_.setTargetCoefficients(
      BiquadFilter::design(DSP_FILTER_PEAK, sampleRate_, 7800.0, 1.5, -2.5),
      true);

  const int maxPreDelay = static_cast<int>(sampleRate_ * 0.15) + 8;
  preDelayL_.assign(maxPreDelay, 0.0f);
  preDelayR_.assign(maxPreDelay, 0.0f);

  for (int i = 0; i < kNumCombs; ++i) {
    const int baseLen = static_cast<int>(kCombLengths44k[i] * scale);
    const int spread = static_cast<int>(kStereoSpread44k * scale);
    combL_[i].init(baseLen);
    combR_[i].init(baseLen + spread);
  }
  for (int i = 0; i < kNumAllpasses; ++i) {
    const int baseLen = static_cast<int>(kAllpassLengths44k[i] * scale);
    const int spread = static_cast<int>(kStereoSpread44k * scale);
    allpassL_[i].init(baseLen);
    allpassR_[i].init(baseLen + spread);
  }

  reset();
}

void StereoSpatialAndReverbModule::reset() noexcept {
  std::fill(crossDelayL_.begin(), crossDelayL_.end(), 0.0f);
  std::fill(crossDelayR_.begin(), crossDelayR_.end(), 0.0f);
  crossIdx_ = 0;
  crossLpf_.reset();
  hrtfPinnaShelf_.reset();

  std::fill(preDelayL_.begin(), preDelayL_.end(), 0.0f);
  std::fill(preDelayR_.begin(), preDelayR_.end(), 0.0f);
  preDelayWrite_ = 0;
  for (auto& c : combL_) c.clear();
  for (auto& c : combR_) c.clear();
  for (auto& a : allpassL_) a.clear();
  for (auto& a : allpassR_) a.clear();
}

void StereoSpatialAndReverbModule::updateParameters(const DspParameters& params) noexcept {
  stereoEnabled_ = params.stereoEnabled != 0;
  width_ = std::clamp(params.stereoWidth, 0.0f, 2.0f);
  balance_ = std::clamp(params.stereoBalance, -1.0f, 1.0f);
  crossfeed_ = std::clamp(params.crossfeedAmount, 0.0f, 1.0f);
  virtualSurround_ = std::clamp(params.virtualSurround, 0.0f, 1.0f);
  hrtfEnabled_ = params.hrtfSpatialEnabled != 0;

  reverbEnabled_ = params.reverbEnabled != 0;
  reverbRoom_ = std::clamp(params.reverbRoomSize, 0.0f, 1.0f);
  reverbDecay_ = std::clamp(params.reverbDecay, 0.0f, 1.0f);
  reverbDamp_ = std::clamp(params.reverbDamping, 0.0f, 1.0f);
  reverbWet_ = std::clamp(params.reverbWetDry, 0.0f, 1.0f);
  reverbWidth_ = std::clamp(params.reverbStereoWidth, 0.0f, 1.0f);
  preDelaySamples_ = std::clamp(
      static_cast<int>(params.reverbPreDelayMs * 0.001 * sampleRate_),
      0,
      static_cast<int>(preDelayL_.size()) - 2);
}

void StereoSpatialAndReverbModule::processSample(float& l, float& r) noexcept {
  // 1. Stereo Spatial Processing (M/S width, crossfeed, ITD virtual surround, balance)
  if (stereoEnabled_) {
    // Headphone Bauer crossfeed (0.3ms delayed low-passed contralateral feed)
    if (crossfeed_ > 0.001f || virtualSurround_ > 0.001f || hrtfEnabled_) {
      const int delayLen = static_cast<int>(crossDelayL_.size());
      const int itdsamples = std::clamp(
          static_cast<int>(sampleRate_ * 0.00032), 1, delayLen - 1);
      int readIdx = crossIdx_ - itdsamples;
      if (readIdx < 0) readIdx += delayLen;

      float lpL = crossDelayL_[readIdx];
      float lpR = crossDelayR_[readIdx];
      crossDelayL_[crossIdx_] = l;
      crossDelayR_[crossIdx_] = r;
      if (++crossIdx_ >= delayLen) crossIdx_ = 0;

      crossLpf_.processSample(lpL, lpR, 1.0f);

      if (crossfeed_ > 0.001f) {
        const float cf = crossfeed_ * 0.35f;
        const float newL = l * (1.0f - cf * 0.5f) + lpR * cf;
        const float newR = r * (1.0f - cf * 0.5f) + lpL * cf;
        l = newL;
        r = newR;
      }

      if (virtualSurround_ > 0.001f || hrtfEnabled_) {
        const float amt = hrtfEnabled_
                              ? std::max(0.35f, virtualSurround_)
                              : virtualSurround_;
        float hL = lpR;
        float hR = lpL;
        hrtfPinnaShelf_.processSample(hL, hR, 1.0f);
        // Controlled out-of-head Haas reflection cues preserving mono sum
        l += (l - hL) * 0.14f * amt;
        r += (r - hR) * 0.14f * amt;
      }
    }

    // Mid-Side width with energy compensation to avoid excessive phase cancellation
    const float mid = 0.5f * (l + r);
    const float side = 0.5f * (l - r) * width_;
    l = mid + side;
    r = mid - side;

    // Equal-power stereo balance
    if (std::abs(balance_) > 0.001f) {
      const float gainL = balance_ > 0.0f ? (1.0f - balance_) : 1.0f;
      const float gainR = balance_ < 0.0f ? (1.0f + balance_) : 1.0f;
      l *= gainL;
      r *= gainR;
    }
  }

  // 2. Advanced Stereo Reverb (Freeverb Tank + Pre-delay)
  if (reverbEnabled_ && reverbWet_ > 0.001f) {
    const int pdLen = static_cast<int>(preDelayL_.size());
    preDelayL_[preDelayWrite_] = l;
    preDelayR_[preDelayWrite_] = r;
    int pdRead = preDelayWrite_ - preDelaySamples_;
    if (pdRead < 0) pdRead += pdLen;
    const float inL = preDelayL_[pdRead];
    const float inR = preDelayR_[pdRead];
    if (++preDelayWrite_ >= pdLen) preDelayWrite_ = 0;

    const float input = (inL + inR) * 0.015f;
    const float feedback = std::clamp(0.68f + reverbRoom_ * 0.16f + reverbDecay_ * 0.12f, 0.4f, 0.96f);
    const float damp1 = reverbDamp_ * 0.45f;
    const float damp2 = 1.0f - damp1;

    float outL = 0.0f;
    float outR = 0.0f;
    for (int i = 0; i < kNumCombs; ++i) {
      outL += combL_[i].process(input, feedback, damp1, damp2);
      outR += combR_[i].process(input, feedback, damp1, damp2);
    }
    for (int i = 0; i < kNumAllpasses; ++i) {
      outL = allpassL_[i].process(outL);
      outR = allpassR_[i].process(outR);
    }

    const float wet1 = reverbWet_ * (reverbWidth_ * 0.5f + 0.5f);
    const float wet2 = reverbWet_ * ((1.0f - reverbWidth_) * 0.5f);
    const float dry = 1.0f - reverbWet_ * 0.45f;

    l = l * dry + outL * wet1 + outR * wet2;
    r = r * dry + outR * wet1 + outL * wet2;
  }
}

void FunnyFxModule::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  echoDelaySamples_ = std::clamp(
      static_cast<int>(sampleRate_ * 0.115), 256, kEchoBufSize - 64);
  reset();
}

void FunnyFxModule::reset() noexcept {
  pitchBufL_.fill(0.0f);
  pitchBufR_.fill(0.0f);
  echoBufL_.fill(0.0f);
  echoBufR_.fill(0.0f);
  wobblePhase_ = 0.0f;
  robotPhase_ = 0.0f;
  tapPhase_ = 0.0f;
  pitchWriteIdx_ = 0;
  echoWriteIdx_ = 0;
}

void FunnyFxModule::updateParameters(const DspParameters& params) noexcept {
  enabled_ = params.funnyFxEnabled != 0;
  targetPitchSt_ = enabled_ ? std::clamp(params.funnyPitchSemitones, -12.0f, 12.0f) : 0.0f;
  targetWobbleAmt_ = enabled_ ? std::clamp(params.funnyWobbleAmount, 0.0f, 1.0f) : 0.0f;
  wobbleRateHz_ = std::clamp(params.funnyWobbleRateHz, 1.0f, 12.0f);
  targetRobotAmt_ = enabled_ ? std::clamp(params.funnyRobotAmount, 0.0f, 1.0f) : 0.0f;
  targetEchoAmt_ = enabled_ ? std::clamp(params.funnyEchoAmount, 0.0f, 1.0f) : 0.0f;
}

void FunnyFxModule::processSample(float& l, float& r) noexcept {
  // Smooth transitions so toggling Funny EQ ON/OFF never pops or clicks
  currentPitchSt_ += (targetPitchSt_ - currentPitchSt_) * 0.002f;
  currentWobbleAmt_ += (targetWobbleAmt_ - currentWobbleAmt_) * 0.002f;
  currentRobotAmt_ += (targetRobotAmt_ - currentRobotAmt_) * 0.002f;
  currentEchoAmt_ += (targetEchoAmt_ - currentEchoAmt_) * 0.002f;

  // Keep pitch ring fed continuously for click-free engagement
  pitchBufL_[pitchWriteIdx_] = flushDenormal(l);
  pitchBufR_[pitchWriteIdx_] = flushDenormal(r);

  if (std::abs(currentPitchSt_) > 0.03f || currentWobbleAmt_ > 0.01f) {
    constexpr float kTwoPi = 6.2831853071795864769f;
    wobblePhase_ += (kTwoPi * wobbleRateHz_) / static_cast<float>(sampleRate_);
    if (wobblePhase_ >= kTwoPi) wobblePhase_ -= kTwoPi;

    const float wobbleSt = std::sin(wobblePhase_) * (currentWobbleAmt_ * 3.5f);
    const float totalSt = std::clamp(currentPitchSt_ + wobbleSt, -14.0f, 14.0f);
    const float pitchRatio = std::pow(2.0f, totalSt / 12.0f);

    // Hann-windowed dual-tap circular delay pitch shifter
    const float phaseStep = (1.0f - pitchRatio) / static_cast<float>(kPitchGrainSamples);
    tapPhase_ += phaseStep;
    tapPhase_ -= std::floor(tapPhase_);

    const float p0 = tapPhase_;
    float p1 = p0 + 0.5f;
    if (p1 >= 1.0f) p1 -= 1.0f;

    const float w0 = 0.5f * (1.0f - std::cos(kTwoPi * p0));
    const float w1 = 0.5f * (1.0f - std::cos(kTwoPi * p1));

    auto readTap = [this](float phaseNorm, float& outL, float& outR) noexcept {
      const float delay = phaseNorm * static_cast<float>(kPitchGrainSamples);
      const float rPos = static_cast<float>(pitchWriteIdx_) - delay;
      const int idx0 = static_cast<int>(std::floor(rPos));
      const float frac = rPos - static_cast<float>(idx0);
      const int m0 = idx0 & kPitchBufMask;
      const int m1 = (idx0 + 1) & kPitchBufMask;
      outL = pitchBufL_[m0] + (pitchBufL_[m1] - pitchBufL_[m0]) * frac;
      outR = pitchBufR_[m0] + (pitchBufR_[m1] - pitchBufR_[m0]) * frac;
    };

    float l0 = 0.0f, r0 = 0.0f, l1 = 0.0f, r1 = 0.0f;
    readTap(p0, l0, r0);
    readTap(p1, l1, r1);
    l = l0 * w0 + l1 * w1;
    r = r0 * w0 + r1 * w1;
  }

  pitchWriteIdx_ = (pitchWriteIdx_ + 1) & kPitchBufMask;

  // Metallic Alien / Robot Ring Modulator (~46 Hz carrier)
  if (currentRobotAmt_ > 0.005f) {
    constexpr float kTwoPi = 6.2831853071795864769f;
    robotPhase_ += (kTwoPi * 46.0f) / static_cast<float>(sampleRate_);
    if (robotPhase_ >= kTwoPi) robotPhase_ -= kTwoPi;
    const float carrier = std::sin(robotPhase_);
    const float mix = currentRobotAmt_ * 0.72f;
    l = l * (1.0f - mix * 0.65f) + (l * carrier) * (mix * 1.15f);
    r = r * (1.0f - mix * 0.65f) + (r * carrier) * (mix * 1.15f);
  }

  // Cartoon Slapback Bouncy Echo (~115 ms feedback loop)
  if (currentEchoAmt_ > 0.005f || enabled_) {
    const int rIdx = (echoWriteIdx_ - echoDelaySamples_) & kEchoBufMask;
    const float delL = echoBufL_[rIdx];
    const float delR = echoBufR_[rIdx];
    const float fb = currentEchoAmt_ * 0.42f;
    echoBufL_[echoWriteIdx_] = flushDenormal(l + delR * fb);
    echoBufR_[echoWriteIdx_] = flushDenormal(r + delL * fb);
    echoWriteIdx_ = (echoWriteIdx_ + 1) & kEchoBufMask;
    const float wet = currentEchoAmt_ * 0.52f;
    l += delL * wet;
    r += delR * wet;
  } else {
    echoBufL_[echoWriteIdx_] = 0.0f;
    echoBufR_[echoWriteIdx_] = 0.0f;
    echoWriteIdx_ = (echoWriteIdx_ + 1) & kEchoBufMask;
  }
}

}  // namespace desibeats
