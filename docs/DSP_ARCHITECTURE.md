# DesiBeats DSP Audio Engine — Architecture & Phase Plan

## 1. Phase 1 Inspection Findings (Existing DesiVibe / Nocturne Player)
- **Flutter State & Playback**: `lib/state/player_provider.dart` currently drives `just_audio` (`AudioPlayer`) + `audio_session` for local audio files (`content://` / `file://`), syncing playback metadata & lock-screen controls (`play`, `pause`, `next`, `previous`) through `lib/data/services/background_playback_bridge.dart` to `MusicForegroundService.kt`.
- **Local Music & Folders**: `android/.../LocalAudioScanner.kt` queries `MediaStore.Audio.Media`, caches album artwork in `cacheDir/album_art`, and `lib/state/library_provider.dart` groups songs into `MusicFolder` lists, playlists, favourites, and recently played history.
- **Android Build**: `android/app/build.gradle.kts` (`minSdk >= 24`, Java 17, Kotlin), Android NDK `25.1`–`29.0` and CMake `3.22.1` / `4.1.2` installed locally.
- **iOS Build**: `ios/Runner/AppDelegate.swift` uses standard Flutter embedding (`FlutterImplicitEngineDelegate`). No custom `AVAudioEngine` DSP graph exists yet.
- **Why Custom Native Pipeline Is Required**: `just_audio` routes audio internally inside ExoPlayer (Android) / AVPlayer (iOS) without exposing raw 32-bit float PCM buffers to a custom C++ audio callback. To guarantee **genuine real-time C++ DSP sample processing**, local audio files must be decoded to PCM and rendered through our C++ DSP audio callback (`AAudio` + `AMediaExtractor`/`AMediaCodec` on Android, `AVAudioEngine` + `AVAudioSourceNode` / `AVAudioFile` on iOS), while preserving `PlayerProvider`, queues, playlists, favourites, and `MusicForegroundService` controls.

## 2. Signal Processing Chain (32-bit Floating-Point Stereo)
```
Audio Input (32-bit float L/R)
  -> Input Gain & Preamp (smoothed dB + input spectrum/meter tap)
  -> 31-Band Graphic Equalizer (ISO 20Hz..20kHz, 10/15/31-band modes, selectable biquad types)
  -> Parametric Equalizer (up to 16 independent nodes: Peak, Low/High Shelf, HPF, LPF, Notch, BandPass)
  -> Dynamic Equalizer (up to 4 frequency-selective dynamic bands with threshold/attack/release/ratio)
  -> Ultra Deep Bass & Harmonic Bass Engine (crossover split, sub/punch/clarity, psychoacoustic 2nd/3rd harmonic synthesis + bass compressor + optional bass mono)
  -> Harmonic Exciter (HPF-isolated high-frequency even/odd harmonic saturation, warmth & presence)
  -> 3-Band Multiband Compressor (Linkwitz-Riley 4th-order phase-coherent crossover: Low / Mid / High)
  -> Vocal Enhancement & Treble Clarity (presence band shaping, sibilance-safe air shelf)
  -> Stereo Spatial Processing (M/S width, balance, crossfeed, virtual surround/HRTF delays, bass mono)
  -> Advanced Reverb & Ambience (Schroeder/Freeverb stereo tank with pre-delay, room size, decay, damping, width, wet/dry)
  -> Loudness Management (EBU R128 / ITU-R BS.1770 K-weighted LUFS gated measurement + AGC target trim)
  -> True-Peak Limiter (4x oversampled true-peak detector + look-ahead delay line + brickwall ceiling)
  -> Output Metering & FFT Telemetry Tap
Audio Output
```

## 3. Real-Time Audio Thread Safety Rules
- **Zero Heap Allocations** in `process()`: all delay lines, look-ahead buffers, Linkwitz-Riley crossovers, reverb combs/allpasses, and FFT scratch buffers are pre-allocated in `prepare(sampleRate, maxBlockSize)`.
- **Lock-Free Parameter Updates**: Flutter FFI writes to the back slot of a double-buffered `DspParameters` mailbox and atomically flips the generation counter. The audio thread copies changed parameters lock-free at block boundaries and applies 1-pole exponential parameter smoothing to prevent clicks/pops.
- **Lock-Free Telemetry**: Audio thread computes RMS, Peak, True-Peak, K-weighted LUFS, stereo correlation, compressor/limiter gain reduction, and a 256/512-point Hann-windowed real FFT into an atomic telemetry struct polled by Dart via FFI (`~30 Hz`), never sending raw audio samples through Dart.
- **Denormal Protection**: Explicit denormal clamping (`+-1e-20f`) in all recursive filters and feedback loops.

## 4. Platform Audio Routing
- **Android**: Kotlin opens `ParcelFileDescriptor` for `content://` or file path -> native C++ `AMediaExtractor` + `AMediaCodec` decodes to stereo float PCM -> wait-free SPSC `LockFreeRingBuffer` -> `AAudio` low-latency callback runs `DspEngine::processInterleaved()` -> `MusicForegroundService` maintains lock-screen `MediaSession` + `WakeLock`.
- **iOS**: Swift `AVAudioEngine` + `AVAudioFile` / `AVAudioPCMBuffer` reader -> `AVAudioSourceNode` render callback invokes the identical C++ `desibeats_dsp` static/shared library via C bridging header (`dsp_c_api.h`), handling `AVAudioSession` routes (headphones, Bluetooth, speaker) and interruptions.
- **Unsupported Sources**: Any external DRM/embedded stream (if ever added) cannot be routed through custom PCM DSP and would remain clearly marked as bypassed.
