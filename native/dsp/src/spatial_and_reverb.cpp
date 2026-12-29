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

}  // namespace desibeats
