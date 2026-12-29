# DesiBeats DSP Algorithm & Engineering Reference

## 1. Signal Flow & Threading Model

Audio processing runs in C++17 (`32-bit float` interleaved PCM) inside the native audio callback:

1. `Input Gain * EQ Preamp` (smoothed linear gain interpolation to prevent zipper noise)
2. Configurable Stage Pipeline (`moduleOrder[7]`, default order):
   - Stage 0: **Graphic Equalizer** (`10` / `15` / `31` ISO 1/3-octave centers, `20 Hz .. 20 kHz`)
   - Stage 1: **Parametric Equalizer** (`12` independent nodes) + **Headphone Calibration EQ** (`8` nodes)
   - Stage 2: **Dynamic Equalizer** (`4` bandpass-triggered dynamic biquad bands)
   - Stage 3: **Ultra Deep Bass & Harmonic Bass Engine**
   - Stage 4: **Vocal Enhancement, Treble Air & Harmonic Exciter**
   - Stage 5: **3-Band Multiband Compressor**
   - Stage 6: **Stereo Spatial Processing & Algorithmic Reverb**
3. **LUFS Loudness Management & 4x Oversampled Look-Ahead True-Peak Limiter** (always last before DAC output)
4. **Dual-Path FFT & Metering Analyzer** (samples dry input vs processed output cleanly)

Global Bypass copies `inputInterleaved -> outputInterleaved` directly with zero filter coloring, while updating the dry analyzer path.

---

## 2. Filter Topology & Stability

All EQ, shelf, pass, notch, bandpass, K-weighting, and crossover stages use **Robert Bristow-Johnson (RBJ) Audio EQ Cookbook** coefficients in **Transposed Direct Form II (TDF-II)**:

$$y[n] = b_0 x[n] + z_1[n-1]$$
$$z_1[n] = b_1 x[n] - a_1 y[n] + z_2[n-1]$$
$$z_2[n] = b_2 x[n] - a_2 y[n]$$

- **Why TDF-II:** Lower internal accumulator dynamic range at low frequencies (20–60 Hz) and high Q compared to Direct Form I in 32-bit float.
- **Coefficient Smoothing:** Target coefficients interpolate smoothly per sample (`coeffSmooth`) to prevent clicks/zipper noise during live slider movement.
- **Denormal Guard:** Feedback state registers pass through `flushDenormal()` (`|x| < 1e-20f -> 0.0f`) to avoid ARM/x86 denormal CPU stalls on silence tails.

### Frequency Response Graph Calculation
Analytical transfer function magnitude is evaluated on the C++ side via:

$$|H(e^{j\omega})| = \frac{|b_0 + b_1 z^{-1} + b_2 z^{-2}|}{|1 + a_1 z^{-1} + a_2 z^{-2}|}, \quad z = e^{j 2\pi f / f_s}$$

over 64 log-spaced points from `20 Hz` to `20 kHz` (`desibeats_dsp_compute_frequency_response`).

---

## 3. Ultra Deep Bass & Psychoacoustic Harmonic Engine

1. **LR4 Crossover Split:** Two cascaded 2nd-order Butterworth LPF/HPF stages (`Q = 0.7071`) form a 4th-order Linkwitz-Riley crossover (`-24 dB/oct` slope) summing flat at `crossoverHz` without phase notch.
2. **Bass Mono:** Below `crossoverHz`, `L_low = R_low = 0.5 * (L_low + R_low)` aligns sub energy.
3. **Dynamic Bass Punch:** Fast vs slow rectified envelope detector (`env_fast - env_slow`) modulates kick attack transients cleanly.
4. **Controlled Bass Compressor:** Soft knee gain reduction prevents low-frequency excursion overload.
5. **Psychoacoustic Harmonic Synthesis (`2f` & `3f`) + Sub-Harmonic (`f/2`):**
   - `h2 = d^2`, `h3 = d^3` after soft saturation `tanh(drive * low)`, followed by a `28 Hz` DC blocker HPF and bandpass limiter around `bassRangeMaxHz`.
   - Sub-harmonic generator toggles polarity on positive fundamental zero-crossings smoothed by an `85 Hz` low-pass filter and fundamental envelope follower.
6. **Soft Headroom Protection:** Soft-knee limiter above `-1.5 dBFS` (`|x| > 0.84`) preserves low distortion at nominal levels while guarding clipping.

---

## 4. Multiband Compressor, K-Weighted LUFS & 4x True-Peak Limiter

- **Multiband Compressor:** Splits spectrum via two Linkwitz-Riley LR4 crossovers (`Low-Mid`, `Mid-High`) with optional stereo link or dual-mono independent envelope detectors, soft knee gain law, and per-band makeup gain.
- **Loudness Metering:** ITU-R BS.1770 K-weighting cascade (`1681.97 Hz` `+4 dB` high shelf + `38.13 Hz` HPF) integrated over a 400 ms sliding short-term energy window (`shortTermLufs = -0.691 + 10 * log10(meanSquare)`).
- **4x Oversampled Look-Ahead True-Peak Limiter:** Evaluates 4-point Catmull-Rom cubic interpolation at sub-sample offsets `t = 0.25, 0.50, 0.75` while delaying audio through a pre-allocated ring buffer (`lookaheadSamples`) so fast attack gain reduction engages before transient peaks arrive.

---

## 5. Stereo Spatial Processing, HRTF Cues & Algorithmic Reverb

- **Bauer Crossfeed & HRTF Cues:** Contralateral signals are delayed by `~0.32 ms` (ITD approximation), low-pass filtered at `750 Hz` (head shadow), and shaped with a `7.8 kHz` pinna shelf.
- **Mid-Side Matrix:** `M = 0.5 * (L + R)`, `S = 0.5 * (L - R) * width`, enabling smooth `0%` mono collapse (`+1.0` phase correlation) through `200%` stereo widening.
- **Stereo Reverb:** 8 parallel damped comb filters + 4 series all-pass diffusers per channel (`23-sample` scaled stereo decorrelation spread) + adjustable pre-delay ring buffer.

---

## 6. Real-Time Audio Analyzer

- Pre-allocated `512`-point Hann-windowed Radix-2 Cooley-Tukey in-place FFT computed every 256-sample hop across dry input and wet DSP output, mapped onto 64 logarithmic frequency bins (`20 Hz .. 20 kHz`) alongside peak, RMS, true-peak, LUFS, stereo correlation, and per-module gain reduction.
