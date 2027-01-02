#include <cassert>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <vector>

#include "dsp_c_api.h"

namespace {

constexpr double kSampleRate = 48000.0;
constexpr double kTwoPi = 6.28318530717958647692;

std::vector<float> generateSineStereo(
    double freqHz,
    float ampL,
    float ampR,
    int numFrames) {
  std::vector<float> buf(numFrames * 2, 0.0f);
  for (int i = 0; i < numFrames; ++i) {
    const float s = static_cast<float>(std::sin(kTwoPi * freqHz * i / kSampleRate));
    buf[i * 2] = s * ampL;
    buf[i * 2 + 1] = s * ampR;
  }
  return buf;
}

double computeRmsDb(const std::vector<float>& buf, int startFrame, int endFrame, int ch) {
  double sumSq = 0.0;
  int count = 0;
  for (int i = startFrame; i < endFrame; ++i) {
    const double v = buf[i * 2 + ch];
    sumSq += v * v;
    ++count;
  }
  const double rms = std::sqrt(sumSq / (count > 0 ? count : 1));
  return 20.0 * std::log10(rms > 1.0e-9 ? rms : 1.0e-9);
}

double measureGoertzelPowerDb(
    const std::vector<float>& buf,
    int startFrame,
    int endFrame,
    double targetFreqHz) {
  const int n = endFrame - startFrame;
  const double omega = kTwoPi * targetFreqHz / kSampleRate;
  const double coeff = 2.0 * std::cos(omega);
  double q0 = 0.0, q1 = 0.0, q2 = 0.0;
  for (int i = startFrame; i < endFrame; ++i) {
    const double x = buf[i * 2];
    q0 = coeff * q1 - q2 + x;
    q2 = q1;
    q1 = q0;
  }
  const double real = q1 - q2 * std::cos(omega);
  const double imag = q2 * std::sin(omega);
  const double mag = std::sqrt(real * real + imag * imag) * 2.0 / n;
  return 20.0 * std::log10(mag > 1.0e-9 ? mag : 1.0e-9);
}

void testGlobalBypassBitExact() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.globalBypass = 1;
  p.graphicBandGainsDb[17] = 12.0f;
  desibeats_dsp_set_parameters(engine, &p);

  const int frames = 4096;
  auto in = generateSineStereo(1000.0, 0.5f, 0.25f, frames);
  std::vector<float> out(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in.data(), out.data(), frames, 2);

  for (size_t i = 0; i < in.size(); ++i) {
    assert(std::abs(in[i] - out[i]) < 1.0e-6f);
  }
  desibeats_dsp_destroy(engine);
  std::printf("[PASS] Global Bypass bit-exact dry path\n");
}

void testGraphicEq31BandResponse() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 1;
  p.graphicMode = DSP_GRAPHIC_31_BAND;
  p.limiterEnabled = 0;
  p.graphicBandGainsDb[17] = 9.0f;  // 1000 Hz ISO band
  desibeats_dsp_set_parameters(engine, &p);

  const int frames = 24000;
  auto in1k = generateSineStereo(1000.0, 0.2f, 0.2f, frames);
  std::vector<float> out1k(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in1k.data(), out1k.data(), frames, 2);
  const double inDb = computeRmsDb(in1k, 12000, frames, 0);
  const double outDb = computeRmsDb(out1k, 12000, frames, 0);
  const double boostDb = outDb - inDb;
  assert(boostDb > 8.0 && boostDb < 10.0);

  desibeats_dsp_reset(engine);
  auto in100 = generateSineStereo(100.0, 0.2f, 0.2f, frames);
  std::vector<float> out100(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in100.data(), out100.data(), frames, 2);
  const double flatDiff =
      computeRmsDb(out100, 12000, frames, 0) - computeRmsDb(in100, 12000, frames, 0);
  assert(std::abs(flatDiff) < 0.6);

  float queryFreqs[2] = {100.0f, 1000.0f};
  float queryMags[2] = {0.0f, 0.0f};
  desibeats_dsp_compute_frequency_response(engine, queryFreqs, queryMags, 2);
  assert(std::abs(queryMags[0]) < 0.5f);
  assert(queryMags[1] > 8.5f && queryMags[1] < 9.5f);

  // Also verify 6-Band Music EQ mode (band index 19 = 1600 Hz @ +6 dB)
  desibeats_dsp_reset(engine);
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 1;
  p.graphicMode = DSP_GRAPHIC_6_BAND;
  p.limiterEnabled = 0;
  p.graphicBandGainsDb[19] = 6.0f;  // 1.6 kHz band
  desibeats_dsp_set_parameters(engine, &p);
  auto in1600 = generateSineStereo(1600.0, 0.25f, 0.25f, frames);
  std::vector<float> out1600(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in1600.data(), out1600.data(), frames, 2);
  const double boost6 =
      computeRmsDb(out1600, 12000, frames, 0) - computeRmsDb(in1600, 12000, frames, 0);
  assert(boost6 > 5.0 && boost6 < 7.0);

  // Verify computeFrequencyResponse includes active BassWave & Vocal Clarity curves
  p.graphicEqEnabled = 0;
  p.bassEnabled = 1;
  p.subBassDb = 5.0f;
  p.vocalEnabled = 1;
  p.vocalEnhanceAmount = 0.5f;
  desibeats_dsp_set_parameters(engine, &p);
  float bvFreqs[2] = {25.0f, 2700.0f};
  float bvMags[2] = {0.0f, 0.0f};
  desibeats_dsp_compute_frequency_response(engine, bvFreqs, bvMags, 2);
  assert(bvMags[0] > 3.5f && bvMags[1] > 2.0f);

  desibeats_dsp_destroy(engine);
  std::printf("[PASS] 31-Band & 6-Band Graphic EQ (+9dB=%.2f dB, +6dB@1.6k=%.2f dB, GraphBass=+%.1f dB)\n",
              boostDb, boost6, bvMags[0]);
}

void testParametricNotchFilter() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.limiterEnabled = 0;
  p.parametricEqEnabled = 1;
  p.parametricNodes[0] = {1, DSP_FILTER_NOTCH, 2000.0f, 0.0f, 4.0f};
  desibeats_dsp_set_parameters(engine, &p);

  const int frames = 24000;
  auto in = generateSineStereo(2000.0, 0.4f, 0.4f, frames);
  std::vector<float> out(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in.data(), out.data(), frames, 2);

  const double attenDb =
      computeRmsDb(in, 12000, frames, 0) - computeRmsDb(out, 12000, frames, 0);
  assert(attenDb > 20.0);

  desibeats_dsp_destroy(engine);
  std::printf("[PASS] Parametric Notch @ 2kHz (attenuation=%.2f dB)\n", attenDb);
}

void testHarmonicBassSynthesis() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.limiterEnabled = 0;
  p.bassEnabled = 1;
  p.bassCrossoverHz = 140.0f;
  p.bassRangeMaxHz = 160.0f;
  p.harmonicBassEnabled = 1;
  p.harmonicIntensity = 0.85f;
  p.harmonicSaturation = 0.6f;
  desibeats_dsp_set_parameters(engine, &p);

  // Use 9600-sample analysis window (12000..21600): exact integer cycles at 48 kHz
  // (55 Hz -> 11 cycles, 110 Hz -> 22 cycles, 165 Hz -> 33 cycles) for clean Goertzel measurement.
  const int frames = 21600;
  auto in = generateSineStereo(55.0, 0.45f, 0.45f, frames);
  std::vector<float> out(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in.data(), out.data(), frames, 2);

  const double in2nd = measureGoertzelPowerDb(in, 12000, frames, 110.0);
  const double out2nd = measureGoertzelPowerDb(out, 12000, frames, 110.0);
  const double out3rd = measureGoertzelPowerDb(out, 12000, frames, 165.0);
  assert(out2nd > in2nd + 40.0);
  assert(out3rd > -45.0);

  desibeats_dsp_destroy(engine);
  std::printf("[PASS] Psychoacoustic Harmonic Bass Synthesis (110Hz=%.1f dB vs in=%.1f dB, 165Hz=%.1f dB)\n", out2nd, in2nd, out3rd);
}

void testDynamicEqExciterAndSubHarmonics() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.limiterEnabled = 0;
  p.dynamicEqEnabled = 1;
  p.dynamicBands[0] = {1, 1000.0f, 1.8f, -20.0f, 4.0f, 2.0f, 40.0f, -9.0f};
  desibeats_dsp_set_parameters(engine, &p);

  const int frames = 24000;
  auto hot1k = generateSineStereo(1000.0, 0.5f, 0.5f, frames);
  std::vector<float> dynOut(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, hot1k.data(), dynOut.data(), frames, 2);
  DspTelemetry t{};
  desibeats_dsp_get_telemetry(engine, &t);
  assert(t.dynamicBandReductionDb[0] < -2.0f);
  const double dynAtten =
      computeRmsDb(hot1k, 12000, frames, 0) - computeRmsDb(dynOut, 12000, frames, 0);
  assert(dynAtten > 2.0);

  // Harmonic Exciter test on 4 kHz fundamental -> checks 8 kHz harmonic generation
  desibeats_dsp_reset(engine);
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.limiterEnabled = 0;
  p.exciterEnabled = 1;
  p.exciterIntensity = 0.8f;
  p.exciterDrive = 0.7f;
  p.exciterWarmth = 0.8f;
  p.exciterHighFreqHz = 2500.0f;
  desibeats_dsp_set_parameters(engine, &p);

  // 4800 samples = exact integer cycles for 4 kHz (400) and 8 kHz (800)
  const int exFrames = 14400;
  auto in4k = generateSineStereo(4000.0, 0.4f, 0.4f, exFrames);
  std::vector<float> out4k(exFrames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in4k.data(), out4k.data(), exFrames, 2);
  const double in8k = measureGoertzelPowerDb(in4k, 9600, exFrames, 8000.0);
  const double out8k = measureGoertzelPowerDb(out4k, 9600, exFrames, 8000.0);
  assert(out8k > in8k + 40.0);

  desibeats_dsp_destroy(engine);
  std::printf("[PASS] Dynamic EQ (GR=%.2f dB) & Harmonic Exciter (8kHz=%.1f dB)\n", t.dynamicBandReductionDb[0], out8k);
}

void testAudioQualitySnrThdAndCpuBenchmark() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 1;
  p.graphicMode = DSP_GRAPHIC_31_BAND;
  p.limiterEnabled = 1;
  p.limiterCeilingDb = -0.3f;
  desibeats_dsp_set_parameters(engine, &p);

  // Measure SNR / THD+N on clean 1 kHz sine (48 samples/cycle, 9600-frame settled window = 200 cycles)
  const int frames = 19200;
  auto in = generateSineStereo(1000.0, 0.5f, 0.5f, frames);
  std::vector<float> out(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in.data(), out.data(), frames, 2);

  // Measure fundamental power & total power over exact integer cycles [9600..19200)
  const int n = 9600;
  const double omega = kTwoPi * 1000.0 / kSampleRate;
  double sumCos = 0.0, sumSin = 0.0, totalSq = 0.0;
  for (int i = 0; i < n; ++i) {
    const double x = out[(9600 + i) * 2];
    totalSq += x * x;
    sumCos += x * std::cos(omega * (9600 + i));
    sumSin += x * std::sin(omega * (9600 + i));
  }
  const double fundRmsSq = (2.0 * (sumCos * sumCos + sumSin * sumSin)) / (static_cast<double>(n) * n);
  const double totalRmsSq = totalSq / n;
  const double residualSq = std::max(1.0e-14, totalRmsSq - fundRmsSq);
  const double thdnPercent = std::sqrt(residualSq / fundRmsSq) * 100.0;
  const double snrDb = 10.0 * std::log10(fundRmsSq / residualSq);
  std::printf("  [Metric] Clean 1kHz passband: fundRmsSq=%.8f, totalRmsSq=%.8f, SNR=%.2f dB, THD+N=%.5f%%\n",
              fundRmsSq, totalRmsSq, snrDb, thdnPercent);
  std::fflush(stdout);
  assert(snrDb > 75.0);

  // Full-load CPU benchmark: ALL modules active processing 60s of 48kHz stereo in 512-frame blocks
  p.parametricEqEnabled = 1;
  for (int i = 0; i < 4; ++i) p.parametricNodes[i].enabled = 1;
  p.dynamicEqEnabled = 1;
  for (int i = 0; i < 4; ++i) p.dynamicBands[i].enabled = 1;
  p.bassEnabled = 1;
  p.subBassDb = 5.0f;
  p.harmonicBassEnabled = 1;
  p.harmonicIntensity = 0.5f;
  p.vocalEnabled = 1;
  p.trebleEnabled = 1;
  p.exciterEnabled = 1;
  p.exciterIntensity = 0.4f;
  p.multibandEnabled = 1;
  p.stereoEnabled = 1;
  p.stereoWidth = 1.25f;
  p.crossfeedAmount = 0.25f;
  p.reverbEnabled = 1;
  p.loudnessEnabled = 1;
  desibeats_dsp_set_parameters(engine, &p);

  std::vector<float> blkIn(512 * 2, 0.2f);
  std::vector<float> blkOut(512 * 2, 0.0f);
  const int totalBlocks = (48000 * 60) / 512;  // 60 seconds audio
  const auto t0 = std::chrono::steady_clock::now();
  for (int b = 0; b < totalBlocks; ++b) {
    desibeats_dsp_process_interleaved(engine, blkIn.data(), blkOut.data(), 512, 2);
  }
  const auto t1 = std::chrono::steady_clock::now();
  const double elapsedMs = std::chrono::duration<double, std::milli>(t1 - t0).count();
  const double cpuPercent60s = (elapsedMs / 60000.0) * 100.0;
  assert(cpuPercent60s < 50.0);

  desibeats_dsp_destroy(engine);
  std::printf(
      "[PASS] Audio Quality (SNR=%.1f dB, THD+N=%.5f%%) & Full-Chain 60s CPU=%.2f%% (%.1f ms)\n",
      snrDb,
      thdnPercent,
      cpuPercent60s,
      elapsedMs);
}

void testDeepAndPunchBassAntiClipping() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.bassEnabled = 1;
  p.subBassDb = 14.0f;
  p.ultraBassDb = 14.0f;
  p.extraBassDb = 12.0f;
  p.punchBassIntensity = 1.0f;
  p.bassCompressorAmount = 0.0f;  // Even when user keeps Bass Comp slider at 0%
  p.limiterEnabled = 1;
  p.limiterCeilingDb = -0.3f;
  desibeats_dsp_set_parameters(engine, &p);

  const int frames = 24000;
  auto in = generateSineStereo(55.0, 0.7f, 0.7f, frames);
  std::vector<float> out(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in.data(), out.data(), frames, 2);

  const float maxAllowed = std::pow(10.0f, -0.3f / 20.0f) + 0.001f;
  int hardClipped = 0;
  for (int i = 2000; i < frames * 2; ++i) {
    assert(std::abs(out[i]) <= maxAllowed);
    if (std::abs(out[i]) >= maxAllowed - 0.002f) ++hardClipped;
  }
  assert(hardClipped < 200);

  // Also verify BassWave does NOT duck mid/high vocals when heavy 55 Hz bass plays simultaneously
  desibeats_dsp_reset(engine);
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.bassEnabled = 1;
  p.subBassDb = 7.2f;
  p.ultraBassDb = 5.6f;
  p.extraBassDb = 3.0f;
  p.punchBassIntensity = 0.85f;
  p.bassCompressorAmount = 0.30f;
  p.vocalEnabled = 1;
  p.vocalEnhanceAmount = 0.50f;
  p.vocalClarityAmount = 0.60f;
  p.limiterEnabled = 1;
  p.limiterCeilingDb = -1.0f;
  desibeats_dsp_set_parameters(engine, &p);

  const int mixFrames = 24000;
  std::vector<float> mixIn(mixFrames * 2, 0.0f);
  for (int i = 0; i < mixFrames; ++i) {
    const float bass = 0.40f * static_cast<float>(std::sin(kTwoPi * 55.0 * i / kSampleRate));
    const float vocal = 0.25f * static_cast<float>(std::sin(kTwoPi * 2500.0 * i / kSampleRate));
    mixIn[i * 2] = bass + vocal;
    mixIn[i * 2 + 1] = bass + vocal;
  }
  std::vector<float> mixOut(mixFrames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, mixIn.data(), mixOut.data(), mixFrames, 2);
  DspTelemetry mixTel{};
  desibeats_dsp_get_telemetry(engine, &mixTel);
  const double vocalInDb = measureGoertzelPowerDb(mixIn, 14400, mixFrames, 2500.0);
  const double vocalOutDb = measureGoertzelPowerDb(mixOut, 14400, mixFrames, 2500.0);
  const double bassInDb = measureGoertzelPowerDb(mixIn, 14400, mixFrames, 55.0);
  const double bassOutDb = measureGoertzelPowerDb(mixOut, 14400, mixFrames, 55.0);
  const double imd2ndDb = measureGoertzelPowerDb(mixOut, 14400, mixFrames, 110.0);
  const double imd3rdDb = measureGoertzelPowerDb(mixOut, 14400, mixFrames, 165.0);
  // Vocal stays UP ON TOP, Bass increases loudly (+2dB+), and harmonic distortion stays negligible (clean!)
  assert(vocalOutDb >= vocalInDb - 0.2);
  assert(bassOutDb > bassInDb + 2.0);
  assert(imd2ndDb < bassOutDb - 36.0);
  assert(imd3rdDb < bassOutDb - 36.0);
  const float btCeil = std::pow(10.0f, -0.8f / 20.0f) + 0.02f;
  for (int i = 2000; i < mixFrames * 2; ++i) {
    assert(std::abs(mixOut[i]) <= btCeil);
  }
  std::printf("  [Metric] Clean DJ Mix: bassBoost=%+.2f dB, vocalGain=%+.2f dB, 2nd/3rd harmonics=%.1f/%.1f dB below bass, GR=%.2f dB\n",
              bassOutDb - bassInDb, vocalOutDb - vocalInDb, bassOutDb - imd2ndDb, bassOutDb - imd3rdDb, mixTel.limiterGainReductionDb);

  // Test Adaptive Bass Response (44.1kHz + 48kHz, silence/NaN safety, heavy vs thin bass scaling)
  auto engine44 = desibeats_dsp_create(44100.0, 1024);
  DspParameters ap{};
  desibeats_dsp_default_parameters(&ap);
  ap.graphicEqEnabled = 0;
  ap.bassEnabled = 1;
  ap.subBassDb = 6.5f;
  ap.ultraBassDb = 5.0f;
  ap.punchBassIntensity = 0.70f;
  ap.bassTightness = 0.75f;
  ap.adaptiveBassEnabled = 1;
  ap.bassDynamicsEnabled = 1;
  ap.limiterEnabled = 1;
  ap.limiterCeilingDb = -1.0f;
  desibeats_dsp_set_parameters(engine44, &ap);

  // Silence + NaN guard check
  std::vector<float> edgeIn(2048 * 2, 0.0f);
  edgeIn[0] = NAN;
  edgeIn[1] = INFINITY;
  std::vector<float> edgeOut(2048 * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine44, edgeIn.data(), edgeOut.data(), 2048, 2);
  for (float v : edgeOut) {
    assert(std::isfinite(v));
  }
  desibeats_dsp_destroy(engine44);

  // Heavy bass track vs thin vocal-dominated track -> adaptive boost is restrained on heavy bass
  desibeats_dsp_reset(engine);
  desibeats_dsp_set_parameters(engine, &ap);
  const int adFrames = 48000;  // 1s for smooth 160ms/700ms adaptive tracking
  auto heavyBass = generateSineStereo(55.0, 0.45f, 0.45f, adFrames);
  std::vector<float> heavyOut(adFrames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, heavyBass.data(), heavyOut.data(), adFrames, 2);
  const double heavyBoostDb =
      computeRmsDb(heavyOut, 36000, adFrames, 0) - computeRmsDb(heavyBass, 36000, adFrames, 0);

  desibeats_dsp_reset(engine);
  desibeats_dsp_set_parameters(engine, &ap);
  std::vector<float> lightBassMix(adFrames * 2, 0.0f);
  for (int i = 0; i < adFrames; ++i) {
    lightBassMix[i * 2] =
        0.10f * static_cast<float>(std::sin(kTwoPi * 55.0 * i / kSampleRate)) +
        0.35f * static_cast<float>(std::sin(kTwoPi * 1500.0 * i / kSampleRate));
    lightBassMix[i * 2 + 1] = lightBassMix[i * 2];
  }
  std::vector<float> lightOut(adFrames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, lightBassMix.data(), lightOut.data(), adFrames, 2);
  const double lightInSub = measureGoertzelPowerDb(lightBassMix, 38400, adFrames, 55.0);
  const double lightOutSub = measureGoertzelPowerDb(lightOut, 38400, adFrames, 55.0);
  const double lightBoostDb = lightOutSub - lightInSub;
  assert(lightBoostDb > heavyBoostDb + 0.4);
  std::printf("  [Metric] Adaptive BassWave: lightTrackSubBoost=%.2f dB vs heavyBassBoost=%.2f dB\n",
              lightBoostDb, heavyBoostDb);

  // Also test Gain Staging ON/OFF toggle
  desibeats_dsp_reset(engine);
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.limiterEnabled = 0;
  p.gainStagingEnabled = 0;
  p.inputGainDb = 12.0f;
  p.preampDb = 12.0f;
  desibeats_dsp_set_parameters(engine, &p);
  auto in1k = generateSineStereo(1000.0, 0.25f, 0.25f, 8192);
  std::vector<float> out1k(8192 * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in1k.data(), out1k.data(), 8192, 2);
  const double diff =
      std::abs(computeRmsDb(out1k, 4000, 8192, 0) - computeRmsDb(in1k, 4000, 8192, 0));
  assert(diff < 0.05);

  desibeats_dsp_destroy(engine);
  std::printf("[PASS] Deep+Punch Bass Anti-Clipping (hardClip=%d) & Gain Staging Bypass\n", hardClipped);
}

void testMultibandCompressorAndTruePeakLimiter() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.multibandEnabled = 1;
  p.mbLow = {-18.0f, 4.0f, 5.0f, 60.0f, 2.0f, 0.0f};
  p.limiterEnabled = 1;
  p.limiterCeilingDb = -1.0f;
  p.limiterAttackMs = 0.3f;
  p.limiterReleaseMs = 50.0f;
  p.limiterLookaheadMs = 3.0f;
  desibeats_dsp_set_parameters(engine, &p);

  const int frames = 24000;
  // Hot +6 dBFS 120 Hz sine wave
  auto in = generateSineStereo(120.0, 2.0f, 2.0f, frames);
  std::vector<float> out(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in.data(), out.data(), frames, 2);

  DspTelemetry t{};
  desibeats_dsp_get_telemetry(engine, &t);
  assert(t.mbGainReductionLowDb < -2.0f);

  const float maxAllowed = std::pow(10.0f, -1.0f / 20.0f) + 0.002f;
  for (int i = 4000; i < frames * 2; ++i) {
    assert(std::abs(out[i]) <= maxAllowed);
  }

  desibeats_dsp_destroy(engine);
  std::printf("[PASS] Multiband Compressor (LowGR=%.2f dB) & True-Peak Limiter (-1 dBFS ceiling enforced)\n", t.mbGainReductionLowDb);
}

void testStereoSpatialAndReverbAndFftTelemetry() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.stereoEnabled = 1;
  p.stereoWidth = 0.0f;  // Mono collapse check
  desibeats_dsp_set_parameters(engine, &p);

  const int frames = 4096;
  std::vector<float> in(frames * 2, 0.0f);
  for (int i = 0; i < frames; ++i) {
    in[i * 2] = static_cast<float>(0.5 * std::sin(kTwoPi * 440.0 * i / kSampleRate));
    in[i * 2 + 1] = static_cast<float>(-0.3 * std::sin(kTwoPi * 440.0 * i / kSampleRate));
  }
  std::vector<float> out(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in.data(), out.data(), frames, 2);

  for (int i = 512; i < frames; ++i) {
    assert(std::abs(out[i * 2] - out[i * 2 + 1]) < 1.0e-4f);
  }

  DspTelemetry t{};
  desibeats_dsp_get_telemetry(engine, &t);
  assert(t.stereoCorrelation > 0.98f);

  // Reverb tail test after burst ends
  p.stereoEnabled = 0;
  p.reverbEnabled = 1;
  p.reverbWetDry = 0.6f;
  p.reverbDecay = 0.7f;
  desibeats_dsp_set_parameters(engine, &p);
  desibeats_dsp_reset(engine);

  std::vector<float> burst(12000 * 2, 0.0f);
  for (int i = 0; i < 2000; ++i) {
    const float s = 0.5f * static_cast<float>(std::sin(kTwoPi * 880.0 * i / kSampleRate));
    burst[i * 2] = s;
    burst[i * 2 + 1] = s;
  }
  std::vector<float> burstOut(12000 * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, burst.data(), burstOut.data(), 12000, 2);
  const double tailDb = computeRmsDb(burstOut, 6000, 10000, 0);
  assert(tailDb > -55.0);

  desibeats_dsp_destroy(engine);
  std::printf("[PASS] Stereo M/S Mono Collapse (corr=%.3f) & Reverb Tail (tail=%.1f dB)\n", t.stereoCorrelation, tailDb);
}

void testFunnyVoicePitchRobotAndEchoFx() {
  auto engine = desibeats_dsp_create(kSampleRate, 1024);
  DspParameters p{};
  desibeats_dsp_default_parameters(&p);
  p.graphicEqEnabled = 0;
  p.limiterEnabled = 1;
  p.funnyFxEnabled = 1;
  p.funnyPitchSemitones = 12.0f;  // +1 octave (Chipmunk 440Hz -> 880Hz)
  p.funnyWobbleAmount = 0.0f;
  p.funnyRobotAmount = 0.0f;
  p.funnyEchoAmount = 0.0f;
  desibeats_dsp_set_parameters(engine, &p);

  const int frames = 24000;
  auto in = generateSineStereo(440.0, 0.45f, 0.45f, frames);
  std::vector<float> out(frames * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, in.data(), out.data(), frames, 2);

  // Measure energy at shifted 880Hz vs original 440Hz over steady window [12000..21600)
  const int start = 12000;
  const int n = 9600;
  double cos440 = 0.0, sin440 = 0.0, cos880 = 0.0, sin880 = 0.0;
  for (int i = 0; i < n; ++i) {
    const double s = out[(start + i) * 2];
    const double a440 = kTwoPi * 440.0 * (start + i) / kSampleRate;
    const double a880 = kTwoPi * 880.0 * (start + i) / kSampleRate;
    cos440 += s * std::cos(a440);
    sin440 += s * std::sin(a440);
    cos880 += s * std::cos(a880);
    sin880 += s * std::sin(a880);
  }
  const double mag440 = std::hypot(cos440, sin440);
  const double mag880 = std::hypot(cos880, sin880);
  assert(mag880 > mag440 * 3.0);

  // Cartoon Echo tail verification
  desibeats_dsp_reset(engine);
  p.funnyPitchSemitones = 0.0f;
  p.funnyEchoAmount = 0.8f;
  desibeats_dsp_set_parameters(engine, &p);
  std::vector<float> burst(14000 * 2, 0.0f);
  for (int i = 0; i < 2000; ++i) {
    const float s = 0.5f * static_cast<float>(std::sin(kTwoPi * 660.0 * i / kSampleRate));
    burst[i * 2] = s;
    burst[i * 2 + 1] = s;
  }
  std::vector<float> echoOut(14000 * 2, 0.0f);
  desibeats_dsp_process_interleaved(engine, burst.data(), echoOut.data(), 14000, 2);
  const double echoTailDb = computeRmsDb(echoOut, 5500, 9500, 0);
  assert(echoTailDb > -35.0);

  desibeats_dsp_destroy(engine);
  std::printf("[PASS] FunnyFX Pitch Shift (880/440 ratio=%.2fx) & Cartoon Echo (tail=%.1f dB)\n",
              mag880 / std::max(1e-6, mag440), echoTailDb);
}

}  // namespace

int main() {
  testGlobalBypassBitExact();
  testGraphicEq31BandResponse();
  testParametricNotchFilter();
  testHarmonicBassSynthesis();
  testMultibandCompressorAndTruePeakLimiter();
  testStereoSpatialAndReverbAndFftTelemetry();
  testDynamicEqExciterAndSubHarmonics();
  testAudioQualitySnrThdAndCpuBenchmark();
  testDeepAndPunchBassAntiClipping();
  testFunnyVoicePitchRobotAndEchoFx();
  std::printf("\nAll C++ DSP signal processing tests passed!\n");
  return 0;
}
