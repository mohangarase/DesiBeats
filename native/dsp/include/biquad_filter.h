#pragma once

#include <algorithm>
#include <cmath>
#include <complex>
#include "dsp_types.h"

namespace desibeats {

constexpr float kPi = 3.14159265358979323846f;
constexpr float kTwoPi = 6.28318530717958647692f;
constexpr float kDenormalGuard = 1.0e-20f;

inline double flushDenormal(double x) noexcept {
  return (x > -1.0e-30 && x < 1.0e-30) ? 0.0 : x;
}

inline float flushDenormal(float x) noexcept {
  return (x > -kDenormalGuard && x < kDenormalGuard) ? 0.0f : x;
}

inline float dbToLinear(float db) noexcept {
  return std::pow(10.0f, db * 0.05f);
}

inline float linearToDb(float lin) noexcept {
  const float safe = lin > 1.0e-7f ? lin : 1.0e-7f;
  return 20.0f * std::log10(safe);
}

struct BiquadCoeffs {
  double b0{1.0};
  double b1{0.0};
  double b2{0.0};
  double a1{0.0};
  double a2{0.0};
};

/// Digital RBJ Audio EQ Cookbook biquad filter using Transposed Direct Form II
/// (superior floating-point numerical stability at low frequencies and high Q).
class BiquadFilter {
 public:
  void reset() noexcept {
    z1L_ = z2L_ = z1R_ = z2R_ = 0.0f;
  }

  static BiquadCoeffs design(
      DspFilterType type,
      double sampleRate,
      double frequencyHz,
      double qFactor,
      double gainDb) noexcept {
    const double fs = std::max(8000.0, sampleRate);
    const double fc = std::clamp(frequencyHz, 10.0, fs * 0.48);
    const double q = std::clamp(qFactor, 0.1, 24.0);
    const double A = std::pow(10.0, std::clamp(gainDb, -36.0, 36.0) / 40.0);
    const double w0 = 2.0 * 3.14159265358979323846 * fc / fs;
    const double cosW0 = std::cos(w0);
    const double sinW0 = std::sin(w0);
    const double alpha = sinW0 / (2.0 * q);

    double b0 = 1.0, b1 = 0.0, b2 = 0.0;
    double a0 = 1.0, a1 = 0.0, a2 = 0.0;

    switch (type) {
      case DSP_FILTER_PEAK: {
        b0 = 1.0 + alpha * A;
        b1 = -2.0 * cosW0;
        b2 = 1.0 - alpha * A;
        a0 = 1.0 + alpha / A;
        a1 = -2.0 * cosW0;
        a2 = 1.0 - alpha / A;
        break;
      }
      case DSP_FILTER_LOW_SHELF: {
        const double twoSqrtAAlpha =
            2.0 * std::sqrt(A) * sinW0 / 2.0 *
            std::sqrt((A + 1.0 / A) * (1.0 / std::clamp(q, 0.25, 4.0) - 1.0) +
                      2.0);
        // Standard RBJ shelf slope S derived smoothly from Q
        const double shelfAlpha =
            sinW0 / 2.0 * std::sqrt(std::max(0.01, (A + 1.0 / A) * (1.0 / std::clamp(q, 0.3, 2.0) - 1.0) + 2.0));
        const double sq = 2.0 * std::sqrt(A) * shelfAlpha;
        (void)twoSqrtAAlpha;
        b0 = A * ((A + 1.0) - (A - 1.0) * cosW0 + sq);
        b1 = 2.0 * A * ((A - 1.0) - (A + 1.0) * cosW0);
        b2 = A * ((A + 1.0) - (A - 1.0) * cosW0 - sq);
        a0 = (A + 1.0) + (A - 1.0) * cosW0 + sq;
        a1 = -2.0 * ((A - 1.0) + (A + 1.0) * cosW0);
        a2 = (A + 1.0) + (A - 1.0) * cosW0 - sq;
        break;
      }
      case DSP_FILTER_HIGH_SHELF: {
        const double shelfAlpha =
            sinW0 / 2.0 * std::sqrt(std::max(0.01, (A + 1.0 / A) * (1.0 / std::clamp(q, 0.3, 2.0) - 1.0) + 2.0));
        const double sq = 2.0 * std::sqrt(A) * shelfAlpha;
        b0 = A * ((A + 1.0) + (A - 1.0) * cosW0 + sq);
        b1 = -2.0 * A * ((A - 1.0) + (A + 1.0) * cosW0);
        b2 = A * ((A + 1.0) + (A - 1.0) * cosW0 - sq);
        a0 = (A + 1.0) - (A - 1.0) * cosW0 + sq;
        a1 = 2.0 * ((A - 1.0) - (A + 1.0) * cosW0);
        a2 = (A + 1.0) - (A - 1.0) * cosW0 - sq;
        break;
      }
      case DSP_FILTER_HIGH_PASS: {
        b0 = (1.0 + cosW0) * 0.5;
        b1 = -(1.0 + cosW0);
        b2 = (1.0 + cosW0) * 0.5;
        a0 = 1.0 + alpha;
        a1 = -2.0 * cosW0;
        a2 = 1.0 - alpha;
        break;
      }
      case DSP_FILTER_LOW_PASS: {
        b0 = (1.0 - cosW0) * 0.5;
        b1 = 1.0 - cosW0;
        b2 = (1.0 - cosW0) * 0.5;
        a0 = 1.0 + alpha;
        a1 = -2.0 * cosW0;
        a2 = 1.0 - alpha;
        break;
      }
      case DSP_FILTER_NOTCH: {
        b0 = 1.0;
        b1 = -2.0 * cosW0;
        b2 = 1.0;
        a0 = 1.0 + alpha;
        a1 = -2.0 * cosW0;
        a2 = 1.0 - alpha;
        break;
      }
      case DSP_FILTER_BAND_PASS: {
        b0 = alpha;
        b1 = 0.0;
        b2 = -alpha;
        a0 = 1.0 + alpha;
        a1 = -2.0 * cosW0;
        a2 = 1.0 - alpha;
        break;
      }
    }

    const double invA0 = 1.0 / a0;
    BiquadCoeffs out;
    out.b0 = b0 * invA0;
    out.b1 = b1 * invA0;
    out.b2 = b2 * invA0;
    out.a1 = a1 * invA0;
    out.a2 = a2 * invA0;
    return out;
  }

  void setTargetCoefficients(const BiquadCoeffs& c, bool immediate = false) noexcept {
    target_ = c;
    if (immediate) {
      current_ = c;
    }
  }

  inline void processSample(float& l, float& r, float coeffSmooth = 0.02f) noexcept {
    const double s = static_cast<double>(coeffSmooth);
    current_.b0 += (target_.b0 - current_.b0) * s;
    current_.b1 += (target_.b1 - current_.b1) * s;
    current_.b2 += (target_.b2 - current_.b2) * s;
    current_.a1 += (target_.a1 - current_.a1) * s;
    current_.a2 += (target_.a2 - current_.a2) * s;

    const double inL = static_cast<double>(l);
    const double outL = current_.b0 * inL + z1L_;
    z1L_ = flushDenormal(current_.b1 * inL - current_.a1 * outL + z2L_);
    z2L_ = flushDenormal(current_.b2 * inL - current_.a2 * outL);
    l = static_cast<float>(outL);

    const double inR = static_cast<double>(r);
    const double outR = current_.b0 * inR + z1R_;
    z1R_ = flushDenormal(current_.b1 * inR - current_.a1 * outR + z2R_);
    z2R_ = flushDenormal(current_.b2 * inR - current_.a2 * outR);
    r = static_cast<float>(outR);
  }

  /// Analytical magnitude response |H(e^{j w})| in linear scale for interactive EQ graphs.
  static float magnitudeResponse(
      const BiquadCoeffs& c,
      double sampleRate,
      double freqHz) noexcept {
    const double w = 2.0 * 3.14159265358979323846 * freqHz / std::max(8000.0, sampleRate);
    const std::complex<double> z1 = std::polar(1.0, -w);
    const std::complex<double> z2 = std::polar(1.0, -2.0 * w);
    const std::complex<double> num =
        static_cast<double>(c.b0) +
        static_cast<double>(c.b1) * z1 +
        static_cast<double>(c.b2) * z2;
    const std::complex<double> den =
        1.0 +
        static_cast<double>(c.a1) * z1 +
        static_cast<double>(c.a2) * z2;
    const double mag = std::abs(num) / std::max(1.0e-12, std::abs(den));
    return static_cast<float>(mag);
  }

  const BiquadCoeffs& target() const noexcept { return target_; }

  bool isFlatBypassReady() const noexcept {
    return std::abs(target_.b0 - 1.0) < 1.0e-4 &&
           std::abs(target_.a1 - target_.b1) < 1.0e-4 &&
           std::abs(target_.a2 - target_.b2) < 1.0e-4 &&
           std::abs(current_.b0 - 1.0) < 1.0e-4 &&
           std::abs(current_.a1 - current_.b1) < 1.0e-4 &&
           std::abs(current_.a2 - current_.b2) < 1.0e-4;
  }

 private:
  BiquadCoeffs current_{};
  BiquadCoeffs target_{};
  double z1L_{0.0}, z2L_{0.0};
  double z1R_{0.0}, z2R_{0.0};
};

/// 4th-order Linkwitz-Riley (LR4) phase-coherent stereo crossover (cascaded 2nd-order
/// Butterworth HPF/LPF pairs so Low + High sum to unity magnitude with zero phase notch).
class LinkwitzRiley4Crossover {
 public:
  void reset() noexcept {
    lp1_.reset();
    lp2_.reset();
    hp1_.reset();
    hp2_.reset();
  }

  void configure(double sampleRate, double crossoverHz) noexcept {
    const double fc = std::clamp(crossoverHz, 40.0, sampleRate * 0.45);
    constexpr double kButterworthQ = 0.7071067811865475;
    const auto lp = BiquadFilter::design(DSP_FILTER_LOW_PASS, sampleRate, fc, kButterworthQ, 0.0);
    const auto hp = BiquadFilter::design(DSP_FILTER_HIGH_PASS, sampleRate, fc, kButterworthQ, 0.0);
    lp1_.setTargetCoefficients(lp, true);
    lp2_.setTargetCoefficients(lp, true);
    hp1_.setTargetCoefficients(hp, true);
    hp2_.setTargetCoefficients(hp, true);
  }

  inline void split(float inL, float inR, float& lowL, float& lowR, float& highL, float& highR) noexcept {
    lowL = inL;
    lowR = inR;
    lp1_.processSample(lowL, lowR, 1.0f);
    lp2_.processSample(lowL, lowR, 1.0f);

    highL = inL;
    highR = inR;
    hp1_.processSample(highL, highR, 1.0f);
    hp2_.processSample(highL, highR, 1.0f);
  }

 private:
  BiquadFilter lp1_;
  BiquadFilter lp2_;
  BiquadFilter hp1_;
  BiquadFilter hp2_;
};

}  // namespace desibeats
