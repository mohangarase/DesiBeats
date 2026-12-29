#include "dsp_modules.h"

#include <algorithm>
#include <cmath>
#include <complex>

namespace desibeats {

void AudioAnalyzerModule::prepare(double sampleRate) noexcept {
  sampleRate_ = std::max(8000.0, sampleRate);
  for (int i = 0; i < kFftSize; ++i) {
    hannWindow_[i] =
        0.5f * (1.0f - std::cos(kTwoPi * static_cast<float>(i) / (kFftSize - 1)));
  }
  reset();
}

void AudioAnalyzerModule::reset() noexcept {
  inMonoRing_.fill(0.0f);
  outMonoRing_.fill(0.0f);
  ringWrite_ = 0;
  hopCounter_ = 0;
  inPeakL_ = inPeakR_ = outPeakL_ = outPeakR_ = 0.0f;
  inSqL_ = inSqR_ = outSqL_ = outSqR_ = outProdLR_ = 0.0;
  accumSamples_ = 0;
  cachedInSpec_.fill(-90.0f);
  cachedOutSpec_.fill(-90.0f);
  cachedCorrelation_ = 1.0f;
}

void AudioAnalyzerModule::pushSample(
    float inL,
    float inR,
    float outL,
    float outR) noexcept {
  inPeakL_ = std::max(inPeakL_, std::abs(inL));
  inPeakR_ = std::max(inPeakR_, std::abs(inR));
  outPeakL_ = std::max(outPeakL_, std::abs(outL));
  outPeakR_ = std::max(outPeakR_, std::abs(outR));

  inSqL_ += static_cast<double>(inL) * inL;
  inSqR_ += static_cast<double>(inR) * inR;
  outSqL_ += static_cast<double>(outL) * outL;
  outSqR_ += static_cast<double>(outR) * outR;
  outProdLR_ += static_cast<double>(outL) * outR;
  ++accumSamples_;

  inMonoRing_[ringWrite_] = 0.5f * (inL + inR);
  outMonoRing_[ringWrite_] = 0.5f * (outL + outR);
  if (++ringWrite_ >= kFftSize) ringWrite_ = 0;

  if (++hopCounter_ >= kFftSize / 2) {
    hopCounter_ = 0;
    if (inPeakL_ < 1.0e-7f && inPeakR_ < 1.0e-7f &&
        outPeakL_ < 1.0e-7f && outPeakR_ < 1.0e-7f) {
      cachedInSpec_.fill(-90.0f);
      cachedOutSpec_.fill(-90.0f);
      cachedCorrelation_ = 1.0f;
      return;
    }
    computeLogSpectrum(inMonoRing_.data(), ringWrite_, cachedInSpec_.data());
    computeLogSpectrum(outMonoRing_.data(), ringWrite_, cachedOutSpec_.data());

    const double denom = std::sqrt(outSqL_ * outSqR_);
    cachedCorrelation_ = denom > 1.0e-12
                             ? static_cast<float>(std::clamp(outProdLR_ / denom, -1.0, 1.0))
                             : 1.0f;
  }
}

void AudioAnalyzerModule::computeLogSpectrum(
    const float* timeRing,
    int writePos,
    float* outBins) const noexcept {
  // In-place radix-2 Cooley-Tukey FFT on pre-allocated stack array (no heap alloc)
  std::complex<float> buf[kFftSize];
  for (int i = 0; i < kFftSize; ++i) {
    const int idx = (writePos + i) & (kFftSize - 1);
    buf[i] = std::complex<float>(timeRing[idx] * hannWindow_[i], 0.0f);
  }

  // Bit-reversal permutation
  for (int i = 1, j = 0; i < kFftSize; ++i) {
    int bit = kFftSize >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) std::swap(buf[i], buf[j]);
  }

  // Butterfly stages
  for (int len = 2; len <= kFftSize; len <<= 1) {
    const float ang = -kTwoPi / static_cast<float>(len);
    const std::complex<float> wlen(std::cos(ang), std::sin(ang));
    for (int i = 0; i < kFftSize; i += len) {
      std::complex<float> w(1.0f, 0.0f);
      const int half = len >> 1;
      for (int j = 0; j < half; ++j) {
        const auto u = buf[i + j];
        const auto v = buf[i + j + half] * w;
        buf[i + j] = u + v;
        buf[i + j + half] = u - v;
        w *= wlen;
      }
    }
  }

  const float norm = 2.0f / (static_cast<float>(kFftSize) * 0.5f);
  const float minF = 20.0f;
  const float maxF = static_cast<float>(std::min(20000.0, sampleRate_ * 0.48));
  const float logRatio = std::log(maxF / minF);

  for (int b = 0; b < DESIBEATS_FFT_BINS; ++b) {
    const float f0 = minF * std::exp(logRatio * static_cast<float>(b) / DESIBEATS_FFT_BINS);
    const float f1 = minF * std::exp(logRatio * static_cast<float>(b + 1) / DESIBEATS_FFT_BINS);
    const int k0 = std::clamp(static_cast<int>(f0 * kFftSize / sampleRate_), 1, kFftSize / 2 - 1);
    const int k1 = std::clamp(static_cast<int>(f1 * kFftSize / sampleRate_), k0, kFftSize / 2 - 1);

    float maxMag = 0.0f;
    for (int k = k0; k <= k1; ++k) {
      maxMag = std::max(maxMag, std::abs(buf[k]) * norm);
    }
    outBins[b] = std::clamp(linearToDb(maxMag), -90.0f, 6.0f);
  }
}

void AudioAnalyzerModule::fillTelemetry(DspTelemetry& telemetry) noexcept {
  telemetry.inputPeakL = inPeakL_;
  telemetry.inputPeakR = inPeakR_;
  telemetry.outputPeakL = outPeakL_;
  telemetry.outputPeakR = outPeakR_;

  const double n = std::max(1, accumSamples_);
  telemetry.inputRmsDbL = linearToDb(static_cast<float>(std::sqrt(inSqL_ / n)));
  telemetry.inputRmsDbR = linearToDb(static_cast<float>(std::sqrt(inSqR_ / n)));
  telemetry.outputRmsDbL = linearToDb(static_cast<float>(std::sqrt(outSqL_ / n)));
  telemetry.outputRmsDbR = linearToDb(static_cast<float>(std::sqrt(outSqR_ / n)));
  telemetry.stereoCorrelation = cachedCorrelation_;

  for (int i = 0; i < DESIBEATS_FFT_BINS; ++i) {
    telemetry.inputSpectrum[i] = cachedInSpec_[i];
    telemetry.outputSpectrum[i] = cachedOutSpec_[i];
  }

  // Decay peaks smoothly while resetting block RMS accumulators
  inPeakL_ *= 0.85f;
  inPeakR_ *= 0.85f;
  outPeakL_ *= 0.85f;
  outPeakR_ *= 0.85f;
  inSqL_ = inSqR_ = outSqL_ = outSqR_ = outProdLR_ = 0.0;
  accumSamples_ = 0;
}

}  // namespace desibeats
