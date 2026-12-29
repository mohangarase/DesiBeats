#pragma once

#include "dsp_types.h"

#ifdef _WIN32
#define DESIBEATS_EXPORT __declspec(dllexport)
#else
#define DESIBEATS_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef void* DspEngineHandle;

DESIBEATS_EXPORT DspEngineHandle desibeats_dsp_create(
    double sampleRate,
    int32_t maxBlockFrames);

DESIBEATS_EXPORT void desibeats_dsp_destroy(DspEngineHandle handle);

DESIBEATS_EXPORT void desibeats_dsp_prepare(
    DspEngineHandle handle,
    double sampleRate,
    int32_t maxBlockFrames);

DESIBEATS_EXPORT void desibeats_dsp_reset(DspEngineHandle handle);

DESIBEATS_EXPORT void desibeats_dsp_default_parameters(DspParameters* outParams);

DESIBEATS_EXPORT void desibeats_dsp_set_parameters(
    DspEngineHandle handle,
    const DspParameters* params);

DESIBEATS_EXPORT void desibeats_dsp_process_interleaved(
    DspEngineHandle handle,
    const float* inputInterleaved,
    float* outputInterleaved,
    int32_t numFrames,
    int32_t numChannels);

DESIBEATS_EXPORT void desibeats_dsp_get_telemetry(
    DspEngineHandle handle,
    DspTelemetry* outTelemetry);

DESIBEATS_EXPORT void desibeats_dsp_compute_frequency_response(
    DspEngineHandle handle,
    const float* frequenciesHz,
    float* outMagnitudeDb,
    int32_t numPoints);

// Standard ISO 31-band center frequencies (Hz)
DESIBEATS_EXPORT const float* desibeats_dsp_iso31_frequencies(void);

#ifdef __cplusplus
}
#endif
