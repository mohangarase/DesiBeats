# DesiBeats DSP Audio Engine — Build, Integration & Test Report

## 1. Build & Integration Instructions

### Prerequisites
- Flutter SDK (`3.44.0`, Dart `^3.12.0`)
- Android NDK (`28.2.13676358` or compatible with C++17 & CMake `3.22.1`)
- Visual Studio / Windows host for Android builds, or macOS + Xcode for iOS builds

### Android Build
CMake compiles `native/dsp/CMakeLists.txt` automatically into `libdesibeats_dsp.so` via `android/app/build.gradle.kts` (`externalNativeBuild`):
```powershell
flutter pub get
flutter build apk --debug
```

### Standalone C++ Signal Processing Test Suite (ARM64 Device)
```powershell
$clang = "$env:LOCALAPPDATA\Android\Sdk\ndk\28.2.13676358\toolchains\llvm\prebuilt\windows-x86_64\bin\aarch64-linux-android26-clang++.cmd"
& $clang -std=c++17 -O3 -Wall -Wextra -fno-math-errno -static-libstdc++ -Inative/dsp/include native/dsp/src/dsp_engine.cpp native/dsp/src/equalizer_modules.cpp native/dsp/src/bass_and_harmonics.cpp native/dsp/src/dynamics_and_limiter.cpp native/dsp/src/spatial_and_reverb.cpp native/dsp/src/audio_analyzer.cpp native/dsp/tests/dsp_unit_tests.cpp -lm -o dsp_unit_tests
adb push dsp_unit_tests /data/local/tmp/dsp_unit_tests
adb shell "chmod +x /data/local/tmp/dsp_unit_tests && /data/local/tmp/dsp_unit_tests"
```

### Flutter Static Analysis & Unit/Widget Tests
```powershell
flutter analyze
flutter test
```

### iOS Integration Setup (Xcode on macOS Required)
1. Ensure `native/dsp/include` and `native/dsp/src` (excluding `android_audio_pipeline.cpp`) are compiled into the `Runner` target or an Xcode C++ static library linked with `Runner`.
2. Bridging header `ios/Runner/Runner-Bridging-Header.h` imports `native/dsp/include/dsp_c_api.h`.
3. `ios/Runner/DesiBeatsAudioEngine.swift` configures `AVAudioSession` (`playback` + `allowBluetoothA2DP` + `UIBackgroundModes: audio` in `Info.plist`) and processes audio in `AVAudioSourceNode` via `desibeats_dsp_process_interleaved`.

---

## 2. Verified Test & Measurement Results (Observed)

### 2.1 C++17 DSP Signal Processing & Quality Tests
Executed on physical ARM64 Android hardware: **`moto g32` (`ZD222CMWMS`)**, `48000 Hz` stereo float32 PCM:
- **Global Bypass (Dry Path):** Verified bit-exact pass-through (`|in - out| < 1e-6f`).
- **31-Band Graphic EQ (`+9 dB @ 1 kHz`):** Measured `+9.00 dB` at `1 kHz`, flat off-band at `100 Hz`, verified analytical frequency response (`desibeats_dsp_compute_frequency_response`).
- **Parametric Notch Filter (`2 kHz, Q = 4.0`):** Measured **`153.56 dB`** attenuation with 64-bit `double` TDF-II biquad arithmetic.
- **Psychoacoustic Harmonic Bass (`55 Hz` sine):** Measured 2nd harmonic (`110 Hz`) synthesized at `-17.8 dB` (vs `-180.0 dB` clean input) and 3rd harmonic (`165 Hz`) at `-35.9 dB`.
- **Dynamic EQ (`1 kHz` band):** Measured `-9.00 dB` active gain reduction above threshold.
- **Harmonic Exciter (`4 kHz` sine):** Measured 2nd harmonic (`8 kHz`) generated at `-28.4 dB`.
- **Multiband Compressor + True-Peak Limiter:** Measured `-17.24 dB` low-band compression on `+6 dBFS` input with `-1.0 dBFS` look-ahead limiter ceiling strictly enforced.
- **Stereo M/S & Algorithmic Reverb:** Verified mono collapse (`stereoCorrelation = 1.000`) and Freeverb decay tail (`-23.7 dB`).
- **Clean Passband Audio Quality (`1 kHz`):** Measured **SNR = `130.97 dB`**, **THD+N = `0.00003%`**.
- **Full-Chain CPU Benchmark (60 s @ 48 kHz Stereo, 512-frame blocks, ALL DSP modules + FFT Analyzer active):** **`11.73%`** single-core CPU (`7038.1 ms` wall time for `60,000 ms` of audio).

### 2.2 Live Android Device Pipeline Verification (`moto g32` / `ZD222CMWMS`)
- Built `build/app/outputs/flutter-apk/app-debug.apk`, installed via `adb install -r`, and launched `com.velour.music.velour_music`.
- Verified Android `AAudio` native initialization in `logcat`:
  `DesiBeatsNative: AAudio started: sr=48000 Hz, burst=240, buf=480`
- Corresponding AAudio burst latency budget: `240` frames/burst (`5.0 ms`), `480`-frame double-burst output buffer (`10.0 ms`).

### 2.3 Flutter Static Analysis & Unit/Widget Tests
- `flutter analyze`: **`No issues found!`**
- `flutter test`: **`9/9` tests passed**, covering:
  - Preset completeness (`17` built-in presets), v1 JSON export/import, and legacy 10-band backward-compatible migration
  - Headphone calibration JSON serialization round-trip
  - `DspProvider` preset application, A/B dry compare, custom preset CRUD, and per-device route profile switching
  - `DspStudioScreen` rendering and navigation across all `13` equalizer/analyzer panels with zero layout exceptions
  - Preserved local music player flows (`All Songs`, `Folders`, `Queue`, `Favourites`, `Library`, direct launch without login)

---

## 3. Known Limitations & Compatibility Documentation
1. **iOS Verification Pending:** This implementation was developed and tested on Windows (`moto g32` Android hardware). Xcode compilation of `DesiBeatsAudioEngine.swift` / `native/dsp` and real iOS device audio/battery testing have **not** yet been run and require macOS + Xcode.
2. **Android API Level Differences:** Android `8.0+` (API 26+) uses `AAudio` 32-bit float low-latency callbacks (`dlopen("libaaudio.so")`). Android `7.0–7.1` (API 24–25) automatically falls back to `OpenSL ES` (`SL_PCMSAMPLEFORMAT_FIXED_16` after running the 32-bit float C++ DSP engine). Hardware-level OpenSL ES playback on API 24–25 was not tested physically here (test device runs Android 13).
3. **Device Telemetry Not Measured Long-Term:** Full battery-drain profiling over multi-hour sessions and Bluetooth A2DP end-to-end acoustic loopback measurements remain for extended QA on target devices.
4. **External / Unsupported Audio Sources:** `PlayerProvider` routes local device files (`content://` / `file://`) through `NativeAudioEngine` (`AMediaExtractor` + `AMediaCodec` -> C++ DSP). Any fallback stream (`just_audio`) or unsupported remote source is explicitly surfaced via `PlayerProvider.dspRoutingStatus` as bypassing the custom C++ DSP pipeline.
