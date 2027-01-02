#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define DESIBEATS_GRAPHIC_BANDS 31
#define DESIBEATS_PARAMETRIC_NODES 12
#define DESIBEATS_DYNAMIC_BANDS 4
#define DESIBEATS_FFT_BINS 64
#define DESIBEATS_PIPELINE_SLOTS 7

typedef enum DspPipelineStage {
  DSP_STAGE_GRAPHIC_EQ = 0,
  DSP_STAGE_PARAMETRIC_EQ = 1,
  DSP_STAGE_DYNAMIC_EQ = 2,
  DSP_STAGE_BASS_HARMONIC = 3,
  DSP_STAGE_VOCAL_TREBLE_EXCITER = 4,
  DSP_STAGE_MULTIBAND_COMP = 5,
  DSP_STAGE_SPATIAL_REVERB = 6
} DspPipelineStage;

typedef enum DspFilterType {
  DSP_FILTER_PEAK = 0,
  DSP_FILTER_LOW_SHELF = 1,
  DSP_FILTER_HIGH_SHELF = 2,
  DSP_FILTER_HIGH_PASS = 3,
  DSP_FILTER_LOW_PASS = 4,
  DSP_FILTER_NOTCH = 5,
  DSP_FILTER_BAND_PASS = 6
} DspFilterType;

typedef enum DspGraphicMode {
  DSP_GRAPHIC_10_BAND = 0,
  DSP_GRAPHIC_15_BAND = 1,
  DSP_GRAPHIC_31_BAND = 2,
  DSP_GRAPHIC_6_BAND = 3
} DspGraphicMode;

typedef struct DspParametricNodeConfig {
  int32_t enabled;
  int32_t filterType;
  float frequencyHz;
  float gainDb;
  float qFactor;
} DspParametricNodeConfig;

typedef struct DspDynamicBandConfig {
  int32_t enabled;
  float frequencyHz;
  float qFactor;
  float thresholdDb;
  float ratio;
  float attackMs;
  float releaseMs;
  float maxGainDb;
} DspDynamicBandConfig;

typedef struct DspCompressorBandConfig {
  float thresholdDb;
  float ratio;
  float attackMs;
  float releaseMs;
  float kneeDb;
  float makeupGainDb;
} DspCompressorBandConfig;

typedef struct DspParameters {
  int32_t globalBypass;
  int32_t gainStagingEnabled;
  float inputGainDb;
  float preampDb;

  // 2.1 Graphic Equalizer
  int32_t graphicEqEnabled;
  int32_t graphicMode;
  float graphicBandGainsDb[DESIBEATS_GRAPHIC_BANDS];
  int32_t graphicBandFilterTypes[DESIBEATS_GRAPHIC_BANDS];

  // 2.2 Parametric Equalizer
  int32_t parametricEqEnabled;
  DspParametricNodeConfig parametricNodes[DESIBEATS_PARAMETRIC_NODES];

  // 2.3 & 2.4 Ultra Deep Bass + Harmonic Bass Engine
  int32_t bassEnabled;
  float subBassDb;
  float ultraBassDb;
  float extraBassDb;
  float punchBassIntensity;
  float bassClarity;
  float bassCrossoverHz;
  float bassRangeMaxHz;
  int32_t bassMonoEnabled;
  float bassCompressorAmount;
  int32_t harmonicBassEnabled;
  float harmonicIntensity;
  float subHarmonicAmount;
  float harmonicSaturation;
  int32_t adaptiveBassEnabled;
  float bassTightness;
  int32_t bassDynamicsEnabled;

  // 2.5 Vocal, Treble, Exciter & Loudness
  int32_t vocalEnabled;
  float vocalEnhanceAmount;
  float vocalClarityAmount;
  int32_t trebleEnabled;
  float trebleEnhanceDb;
  float highFreqDetail;

  int32_t exciterEnabled;
  float exciterIntensity;
  float exciterDrive;
  float exciterWarmth;
  float exciterPresence;
  float exciterHighFreqHz;

  int32_t loudnessEnabled;
  float targetLufs;
  float autoGainMaxDb;

  // 2.6 3-Band Multiband Compressor
  int32_t multibandEnabled;
  float mbLowMidCrossoverHz;
  float mbMidHighCrossoverHz;
  int32_t mbStereoLinked;
  DspCompressorBandConfig mbLow;
  DspCompressorBandConfig mbMid;
  DspCompressorBandConfig mbHigh;

  // 2.7 True-Peak Limiter
  int32_t limiterEnabled;
  float limiterCeilingDb;
  float limiterAttackMs;
  float limiterReleaseMs;
  float limiterLookaheadMs;

  // 2.8 Stereo Spatial Processing
  int32_t stereoEnabled;
  float stereoWidth;         // 0.0 (mono) .. 1.0 (normal) .. 2.0 (wide)
  float stereoBalance;       // -1.0 (left) .. +1.0 (right)
  float crossfeedAmount;     // 0.0 .. 1.0
  float virtualSurround;     // 0.0 .. 1.0
  int32_t hrtfSpatialEnabled;

  // 3. Dynamic EQ & Advanced Reverb
  int32_t dynamicEqEnabled;
  DspDynamicBandConfig dynamicBands[DESIBEATS_DYNAMIC_BANDS];

  int32_t reverbEnabled;
  float reverbRoomSize;
  float reverbDecay;
  float reverbDamping;
  float reverbWetDry;
  float reverbPreDelayMs;
  float reverbStereoWidth;

  // Headphone Calibration (optional overlay parametric nodes)
  int32_t headphoneCalibrationEnabled;
  DspParametricNodeConfig calibrationNodes[8];

  // Configurable signal chain order for modular stages (Input/Preamp always first, Loudness/Limiter always last)
  int32_t moduleOrder[DESIBEATS_PIPELINE_SLOTS];

  // 3.5 Funny & Cartoon Audio FX (Pitch Shift, Wobble LFO, Robot RingMod, Slapback Echo)
  int32_t funnyFxEnabled;
  float funnyPitchSemitones; // -12.0 .. +12.0
  float funnyWobbleAmount;   // 0.0 .. 1.0
  float funnyWobbleRateHz;   // 1.5 .. 10.0 Hz
  float funnyRobotAmount;    // 0.0 .. 1.0
  float funnyEchoAmount;     // 0.0 .. 1.0
} DspParameters;

typedef struct DspTelemetry {
  float inputPeakL;
  float inputPeakR;
  float outputPeakL;
  float outputPeakR;
  float inputRmsDbL;
  float inputRmsDbR;
  float outputRmsDbL;
  float outputRmsDbR;
  float truePeakDb;
  float shortTermLufs;
  float stereoCorrelation; // -1.0 .. +1.0
  float mbGainReductionLowDb;
  float mbGainReductionMidDb;
  float mbGainReductionHighDb;
  float limiterGainReductionDb;
  float dynamicBandReductionDb[DESIBEATS_DYNAMIC_BANDS];
  float inputSpectrum[DESIBEATS_FFT_BINS];
  float outputSpectrum[DESIBEATS_FFT_BINS];
  uint64_t processedFrames;
  float cpuLoadPercent;
} DspTelemetry;

#ifdef __cplusplus
}
#endif
