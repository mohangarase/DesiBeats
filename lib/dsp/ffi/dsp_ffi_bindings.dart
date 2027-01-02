import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

import '../models/dsp_models.dart';

// ---------------------------------------------------------------------------
// Native C Struct Mirrors (must stay aligned with native/dsp/include/dsp_types.h)
// ---------------------------------------------------------------------------

final class NativeParametricNodeConfig extends Struct {
  @Int32()
  external int enabled;
  @Int32()
  external int filterType;
  @Float()
  external double frequencyHz;
  @Float()
  external double gainDb;
  @Float()
  external double qFactor;
}

final class NativeDynamicBandConfig extends Struct {
  @Int32()
  external int enabled;
  @Float()
  external double frequencyHz;
  @Float()
  external double qFactor;
  @Float()
  external double thresholdDb;
  @Float()
  external double ratio;
  @Float()
  external double attackMs;
  @Float()
  external double releaseMs;
  @Float()
  external double maxGainDb;
}

final class NativeCompressorBandConfig extends Struct {
  @Float()
  external double thresholdDb;
  @Float()
  external double ratio;
  @Float()
  external double attackMs;
  @Float()
  external double releaseMs;
  @Float()
  external double kneeDb;
  @Float()
  external double makeupGainDb;
}

final class NativeDspParameters extends Struct {
  @Int32()
  external int globalBypass;
  @Int32()
  external int gainStagingEnabled;
  @Float()
  external double inputGainDb;
  @Float()
  external double preampDb;

  @Int32()
  external int graphicEqEnabled;
  @Int32()
  external int graphicMode;
  @Array(31)
  external Array<Float> graphicBandGainsDb;
  @Array(31)
  external Array<Int32> graphicBandFilterTypes;

  @Int32()
  external int parametricEqEnabled;
  @Array(12)
  external Array<NativeParametricNodeConfig> parametricNodes;

  @Int32()
  external int bassEnabled;
  @Float()
  external double subBassDb;
  @Float()
  external double ultraBassDb;
  @Float()
  external double extraBassDb;
  @Float()
  external double punchBassIntensity;
  @Float()
  external double bassClarity;
  @Float()
  external double bassCrossoverHz;
  @Float()
  external double bassRangeMaxHz;
  @Int32()
  external int bassMonoEnabled;
  @Float()
  external double bassCompressorAmount;
  @Int32()
  external int harmonicBassEnabled;
  @Float()
  external double harmonicIntensity;
  @Float()
  external double subHarmonicAmount;
  @Float()
  external double harmonicSaturation;
  @Int32()
  external int adaptiveBassEnabled;
  @Float()
  external double bassTightness;
  @Int32()
  external int bassDynamicsEnabled;

  @Int32()
  external int vocalEnabled;
  @Float()
  external double vocalEnhanceAmount;
  @Float()
  external double vocalClarityAmount;
  @Int32()
  external int trebleEnabled;
  @Float()
  external double trebleEnhanceDb;
  @Float()
  external double highFreqDetail;

  @Int32()
  external int exciterEnabled;
  @Float()
  external double exciterIntensity;
  @Float()
  external double exciterDrive;
  @Float()
  external double exciterWarmth;
  @Float()
  external double exciterPresence;
  @Float()
  external double exciterHighFreqHz;

  @Int32()
  external int loudnessEnabled;
  @Float()
  external double targetLufs;
  @Float()
  external double autoGainMaxDb;

  @Int32()
  external int multibandEnabled;
  @Float()
  external double mbLowMidCrossoverHz;
  @Float()
  external double mbMidHighCrossoverHz;
  @Int32()
  external int mbStereoLinked;
  external NativeCompressorBandConfig mbLow;
  external NativeCompressorBandConfig mbMid;
  external NativeCompressorBandConfig mbHigh;

  @Int32()
  external int limiterEnabled;
  @Float()
  external double limiterCeilingDb;
  @Float()
  external double limiterAttackMs;
  @Float()
  external double limiterReleaseMs;
  @Float()
  external double limiterLookaheadMs;

  @Int32()
  external int stereoEnabled;
  @Float()
  external double stereoWidth;
  @Float()
  external double stereoBalance;
  @Float()
  external double crossfeedAmount;
  @Float()
  external double virtualSurround;
  @Int32()
  external int hrtfSpatialEnabled;

  @Int32()
  external int dynamicEqEnabled;
  @Array(4)
  external Array<NativeDynamicBandConfig> dynamicBands;

  @Int32()
  external int reverbEnabled;
  @Float()
  external double reverbRoomSize;
  @Float()
  external double reverbDecay;
  @Float()
  external double reverbDamping;
  @Float()
  external double reverbWetDry;
  @Float()
  external double reverbPreDelayMs;
  @Float()
  external double reverbStereoWidth;

  @Int32()
  external int headphoneCalibrationEnabled;
  @Array(8)
  external Array<NativeParametricNodeConfig> calibrationNodes;

  @Array(7)
  external Array<Int32> moduleOrder;

  @Int32()
  external int funnyFxEnabled;
  @Float()
  external double funnyPitchSemitones;
  @Float()
  external double funnyWobbleAmount;
  @Float()
  external double funnyWobbleRateHz;
  @Float()
  external double funnyRobotAmount;
  @Float()
  external double funnyEchoAmount;
}

final class NativeDspTelemetry extends Struct {
  @Float()
  external double inputPeakL;
  @Float()
  external double inputPeakR;
  @Float()
  external double outputPeakL;
  @Float()
  external double outputPeakR;
  @Float()
  external double inputRmsDbL;
  @Float()
  external double inputRmsDbR;
  @Float()
  external double outputRmsDbL;
  @Float()
  external double outputRmsDbR;
  @Float()
  external double truePeakDb;
  @Float()
  external double shortTermLufs;
  @Float()
  external double stereoCorrelation;
  @Float()
  external double mbGainReductionLowDb;
  @Float()
  external double mbGainReductionMidDb;
  @Float()
  external double mbGainReductionHighDb;
  @Float()
  external double limiterGainReductionDb;
  @Array(4)
  external Array<Float> dynamicBandReductionDb;
  @Array(64)
  external Array<Float> inputSpectrum;
  @Array(64)
  external Array<Float> outputSpectrum;
  @Uint64()
  external int processedFrames;
  @Float()
  external double cpuLoadPercent;
}

typedef _NativeDspCreate = Pointer<Void> Function(Double sampleRate, Int32 maxBlockFrames);
typedef _DartDspCreate = Pointer<Void> Function(double sampleRate, int maxBlockFrames);
typedef _NativeDspDestroy = Void Function(Pointer<Void> handle);
typedef _DartDspDestroy = void Function(Pointer<Void> handle);
typedef _NativeDspSetParams = Void Function(Pointer<Void> handle, Pointer<NativeDspParameters> params);
typedef _DartDspSetParams = void Function(Pointer<Void> handle, Pointer<NativeDspParameters> params);
typedef _NativeDspGetTelemetry = Void Function(Pointer<Void> handle, Pointer<NativeDspTelemetry> telemetry);
typedef _DartDspGetTelemetry = void Function(Pointer<Void> handle, Pointer<NativeDspTelemetry> telemetry);
typedef _NativeDspComputeFreqResponse = Void Function(
    Pointer<Void> handle, Pointer<Float> freqs, Pointer<Float> mags, Int32 numPoints);
typedef _DartDspComputeFreqResponse = void Function(
    Pointer<Void> handle, Pointer<Float> freqs, Pointer<Float> mags, int numPoints);

/// High-frequency, zero-sample-passing Dart FFI client to the native C++17 DspEngine.
class DspFfiBindings {
  DspFfiBindings._internal(DynamicLibrary lib) {
    _create = lib.lookupFunction<_NativeDspCreate, _DartDspCreate>('desibeats_dsp_create');
    _destroy = lib.lookupFunction<_NativeDspDestroy, _DartDspDestroy>('desibeats_dsp_destroy');
    _setParams = lib.lookupFunction<_NativeDspSetParams, _DartDspSetParams>('desibeats_dsp_set_parameters');
    _getTelemetry = lib.lookupFunction<_NativeDspGetTelemetry, _DartDspGetTelemetry>('desibeats_dsp_get_telemetry');
    _computeFreqResponse = lib.lookupFunction<_NativeDspComputeFreqResponse, _DartDspComputeFreqResponse>(
      'desibeats_dsp_compute_frequency_response',
    );
    _paramBuf = calloc<NativeDspParameters>();
    _telemetryBuf = calloc<NativeDspTelemetry>();
    _freqInBuf = calloc<Float>(_freqPointsCount);
    _freqOutBuf = calloc<Float>(_freqPointsCount);
    _iso31FreqBuf = calloc<Float>(31);
    _iso31OutBuf = calloc<Float>(31);
    _initLogQueryFrequencies();
    for (int i = 0; i < 31; i++) {
      _iso31FreqBuf[i] = kIso31CenterFrequencies[i];
    }
  }

  static const int _freqPointsCount = 64;

  static DspFfiBindings? tryLoad() {
    if (kIsWeb) return null;
    try {
      final lib = Platform.isAndroid
          ? DynamicLibrary.open('libdesibeats_dsp.so')
          : (Platform.isIOS ? DynamicLibrary.process() : null);
      if (lib == null) return null;
      return DspFfiBindings._internal(lib);
    } catch (_) {
      return null;
    }
  }

  late final _DartDspCreate _create;
  late final _DartDspDestroy _destroy;
  late final _DartDspSetParams _setParams;
  late final _DartDspGetTelemetry _getTelemetry;
  late final _DartDspComputeFreqResponse _computeFreqResponse;

  late final Pointer<NativeDspParameters> _paramBuf;
  late final Pointer<NativeDspTelemetry> _telemetryBuf;
  late final Pointer<Float> _freqInBuf;
  late final Pointer<Float> _freqOutBuf;
  late final Pointer<Float> _iso31FreqBuf;
  late final Pointer<Float> _iso31OutBuf;

  Pointer<Void>? _handle;
  bool _ownsHandle = false;

  bool get isAttached => _handle != null && _handle!.address != 0;

  void attachExternalHandle(int address) {
    if (address == 0) return;
    if (_ownsHandle && _handle != null && _handle!.address != 0) {
      _destroy(_handle!);
    }
    _handle = Pointer<Void>.fromAddress(address);
    _ownsHandle = false;
  }

  void createStandalone({double sampleRate = 48000.0, int maxFrames = 2048}) {
    if (_ownsHandle && _handle != null && _handle!.address != 0) {
      _destroy(_handle!);
    }
    _handle = _create(sampleRate, maxFrames);
    _ownsHandle = true;
  }

  void _initLogQueryFrequencies() {
    const minF = 20.0;
    const maxF = 20000.0;
    final ratio = maxF / minF;
    for (int i = 0; i < _freqPointsCount; i++) {
      final t = i / (_freqPointsCount - 1);
      final freq = minF * _pow(ratio, t);
      _freqInBuf[i] = freq;
    }
  }

  static double _pow(double base, double exp) {
    // Fast natural log + exp avoids dart:math import churn or keeps explicit
    return _exp(_log(base) * exp);
  }

  static double _exp(double x) {
    double sum = 1.0;
    double term = 1.0;
    for (int n = 1; n <= 24; n++) {
      term *= x / n;
      sum += term;
    }
    return sum;
  }

  static double _log(double x) {
    // Halley's / Taylor transform for positive x
    int k = 0;
    double m = x;
    while (m > 2.0) {
      m *= 0.5;
      k++;
    }
    while (m < 1.0) {
      m *= 2.0;
      k--;
    }
    final y = (m - 1.0) / (m + 1.0);
    final y2 = y * y;
    double sum = 0.0;
    double yp = y;
    for (int n = 1; n <= 19; n += 2) {
      sum += yp / n;
      yp *= y2;
    }
    return 2.0 * sum + k * 0.6931471805599453;
  }

  void setParameters(DspConfiguration config) {
    if (!isAttached) return;
    final p = _paramBuf.ref;
    p.globalBypass = config.globalBypass ? 1 : 0;
    p.gainStagingEnabled = config.gainStagingEnabled ? 1 : 0;
    p.inputGainDb = config.inputGainDb;
    p.preampDb = config.preampDb;

    p.graphicEqEnabled = config.graphicEqEnabled ? 1 : 0;
    p.graphicMode = config.graphicMode.nativeCode;
    for (int i = 0; i < 31; i++) {
      p.graphicBandGainsDb[i] = config.graphicBandGainsDb[i];
      p.graphicBandFilterTypes[i] = config.graphicBandFilterTypes[i];
    }

    p.parametricEqEnabled = config.parametricEqEnabled ? 1 : 0;
    for (int i = 0; i < 12; i++) {
      final n = config.parametricNodes[i];
      p.parametricNodes[i].enabled = n.enabled ? 1 : 0;
      p.parametricNodes[i].filterType = n.filterType.nativeCode;
      p.parametricNodes[i].frequencyHz = n.frequencyHz;
      p.parametricNodes[i].gainDb = n.gainDb;
      p.parametricNodes[i].qFactor = n.qFactor;
    }

    p.bassEnabled = config.bassEnabled ? 1 : 0;
    p.subBassDb = config.subBassDb;
    p.ultraBassDb = config.ultraBassDb;
    p.extraBassDb = config.extraBassDb;
    p.punchBassIntensity = config.punchBassIntensity;
    p.bassClarity = config.bassClarity;
    p.bassCrossoverHz = config.bassCrossoverHz;
    p.bassRangeMaxHz = config.bassRangeMaxHz;
    p.bassMonoEnabled = config.bassMonoEnabled ? 1 : 0;
    p.bassCompressorAmount = config.bassCompressorAmount;
    p.harmonicBassEnabled = config.harmonicBassEnabled ? 1 : 0;
    p.harmonicIntensity = config.harmonicIntensity;
    p.subHarmonicAmount = config.subHarmonicAmount;
    p.harmonicSaturation = config.harmonicSaturation;
    p.adaptiveBassEnabled = config.adaptiveBassEnabled ? 1 : 0;
    p.bassTightness = config.bassTightness;
    p.bassDynamicsEnabled = config.bassDynamicsEnabled ? 1 : 0;

    p.vocalEnabled = config.vocalEnabled ? 1 : 0;
    p.vocalEnhanceAmount = config.vocalEnhanceAmount;
    p.vocalClarityAmount = config.vocalClarityAmount;
    p.trebleEnabled = config.trebleEnabled ? 1 : 0;
    p.trebleEnhanceDb = config.trebleEnhanceDb;
    p.highFreqDetail = config.highFreqDetail;

    p.exciterEnabled = config.exciterEnabled ? 1 : 0;
    p.exciterIntensity = config.exciterIntensity;
    p.exciterDrive = config.exciterDrive;
    p.exciterWarmth = config.exciterWarmth;
    p.exciterPresence = config.exciterPresence;
    p.exciterHighFreqHz = config.exciterHighFreqHz;

    p.loudnessEnabled = config.loudnessEnabled ? 1 : 0;
    p.targetLufs = config.targetLufs;
    p.autoGainMaxDb = config.autoGainMaxDb;

    p.multibandEnabled = config.multibandEnabled ? 1 : 0;
    p.mbLowMidCrossoverHz = config.mbLowMidCrossoverHz;
    p.mbMidHighCrossoverHz = config.mbMidHighCrossoverHz;
    p.mbStereoLinked = config.mbStereoLinked ? 1 : 0;
    _writeCompBand(p.mbLow, config.mbLow);
    _writeCompBand(p.mbMid, config.mbMid);
    _writeCompBand(p.mbHigh, config.mbHigh);

    p.limiterEnabled = config.limiterEnabled ? 1 : 0;
    p.limiterCeilingDb = config.limiterCeilingDb;
    p.limiterAttackMs = config.limiterAttackMs;
    p.limiterReleaseMs = config.limiterReleaseMs;
    p.limiterLookaheadMs = config.limiterLookaheadMs;

    p.stereoEnabled = config.stereoEnabled ? 1 : 0;
    p.stereoWidth = config.stereoWidth;
    p.stereoBalance = config.stereoBalance;
    p.crossfeedAmount = config.crossfeedAmount;
    p.virtualSurround = config.virtualSurround;
    p.hrtfSpatialEnabled = config.hrtfSpatialEnabled ? 1 : 0;

    p.dynamicEqEnabled = config.dynamicEqEnabled ? 1 : 0;
    for (int i = 0; i < 4; i++) {
      final b = config.dynamicBands[i];
      p.dynamicBands[i].enabled = b.enabled ? 1 : 0;
      p.dynamicBands[i].frequencyHz = b.frequencyHz;
      p.dynamicBands[i].qFactor = b.qFactor;
      p.dynamicBands[i].thresholdDb = b.thresholdDb;
      p.dynamicBands[i].ratio = b.ratio;
      p.dynamicBands[i].attackMs = b.attackMs;
      p.dynamicBands[i].releaseMs = b.releaseMs;
      p.dynamicBands[i].maxGainDb = b.maxGainDb;
    }

    p.reverbEnabled = config.reverbEnabled ? 1 : 0;
    p.reverbRoomSize = config.reverbRoomSize;
    p.reverbDecay = config.reverbDecay;
    p.reverbDamping = config.reverbDamping;
    p.reverbWetDry = config.reverbWetDry;
    p.reverbPreDelayMs = config.reverbPreDelayMs;
    p.reverbStereoWidth = config.reverbStereoWidth;

    p.headphoneCalibrationEnabled = config.headphoneCalibrationEnabled ? 1 : 0;
    for (int i = 0; i < 8; i++) {
      final c = config.calibrationNodes[i];
      p.calibrationNodes[i].enabled = c.enabled ? 1 : 0;
      p.calibrationNodes[i].filterType = c.filterType.nativeCode;
      p.calibrationNodes[i].frequencyHz = c.frequencyHz;
      p.calibrationNodes[i].gainDb = c.gainDb;
      p.calibrationNodes[i].qFactor = c.qFactor;
    }

    for (int i = 0; i < 7; i++) {
      p.moduleOrder[i] = i < config.moduleOrder.length ? config.moduleOrder[i] : i;
    }

    p.funnyFxEnabled = config.funnyFxEnabled ? 1 : 0;
    p.funnyPitchSemitones = config.funnyPitchSemitones.clamp(-12.0, 12.0);
    p.funnyWobbleAmount = config.funnyWobbleAmount.clamp(0.0, 1.0);
    p.funnyWobbleRateHz = config.funnyWobbleRateHz.clamp(1.0, 12.0);
    p.funnyRobotAmount = config.funnyRobotAmount.clamp(0.0, 1.0);
    p.funnyEchoAmount = config.funnyEchoAmount.clamp(0.0, 1.0);

    _setParams(_handle!, _paramBuf);
  }

  static void _writeCompBand(
    NativeCompressorBandConfig dst,
    CompressorBandConfig src,
  ) {
    dst.thresholdDb = src.thresholdDb;
    dst.ratio = src.ratio;
    dst.attackMs = src.attackMs;
    dst.releaseMs = src.releaseMs;
    dst.kneeDb = src.kneeDb;
    dst.makeupGainDb = src.makeupGainDb;
  }

  DspTelemetrySnapshot readTelemetry() {
    if (!isAttached) return const DspTelemetrySnapshot();
    _getTelemetry(_handle!, _telemetryBuf);
    final t = _telemetryBuf.ref;
    return DspTelemetrySnapshot(
      inputPeakL: t.inputPeakL,
      inputPeakR: t.inputPeakR,
      outputPeakL: t.outputPeakL,
      outputPeakR: t.outputPeakR,
      inputRmsDbL: t.inputRmsDbL,
      inputRmsDbR: t.inputRmsDbR,
      outputRmsDbL: t.outputRmsDbL,
      outputRmsDbR: t.outputRmsDbR,
      truePeakDb: t.truePeakDb,
      shortTermLufs: t.shortTermLufs,
      stereoCorrelation: t.stereoCorrelation,
      mbGainReductionLowDb: t.mbGainReductionLowDb,
      mbGainReductionMidDb: t.mbGainReductionMidDb,
      mbGainReductionHighDb: t.mbGainReductionHighDb,
      limiterGainReductionDb: t.limiterGainReductionDb,
      dynamicBandReductionDb: [
        t.dynamicBandReductionDb[0],
        t.dynamicBandReductionDb[1],
        t.dynamicBandReductionDb[2],
        t.dynamicBandReductionDb[3],
      ],
      inputSpectrum: List<double>.generate(64, (i) => t.inputSpectrum[i]),
      outputSpectrum: List<double>.generate(64, (i) => t.outputSpectrum[i]),
      processedFrames: t.processedFrames,
      cpuLoadPercent: t.cpuLoadPercent,
    );
  }

  List<double> computeFrequencyResponse() {
    if (!isAttached) return List<double>.filled(_freqPointsCount, 0.0);
    _computeFreqResponse(_handle!, _freqInBuf, _freqOutBuf, _freqPointsCount);
    return List<double>.generate(_freqPointsCount, (i) => _freqOutBuf[i]);
  }

  /// Queries the existing C++ DSP engine for the combined 31-band ISO frequency
  /// response (Graphic + Parametric + Headphone Calibration) excluding global stage gain.
  List<double> computeIso31CompositeResponse(DspConfiguration config) {
    if (!isAttached) return List<double>.from(config.graphicBandGainsDb);
    _computeFreqResponse(_handle!, _iso31FreqBuf, _iso31OutBuf, 31);
    final stageDb = (config.globalBypass || !config.gainStagingEnabled)
        ? 0.0
        : (config.inputGainDb + config.preampDb);
    return List<double>.generate(
      31,
      (i) => (_iso31OutBuf[i] - stageDb).clamp(-24.0, 24.0),
    );
  }

  void dispose() {
    if (_ownsHandle && _handle != null && _handle!.address != 0) {
      _destroy(_handle!);
    }
    _handle = null;
    calloc.free(_paramBuf);
    calloc.free(_telemetryBuf);
    calloc.free(_freqInBuf);
    calloc.free(_freqOutBuf);
    calloc.free(_iso31FreqBuf);
    calloc.free(_iso31OutBuf);
  }
}
