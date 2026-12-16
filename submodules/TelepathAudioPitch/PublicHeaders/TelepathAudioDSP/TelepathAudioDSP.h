#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// One processor per recording/call. All access must occur on its audio queue.
typedef struct BGAutoTuneProcessor BGAutoTuneProcessor;
BGAutoTuneProcessor *BGAutoTuneCreate(void);
void BGAutoTuneDestroy(BGAutoTuneProcessor *processor);
/// Clears stream history; repeated resets while bypassed are inexpensive.
void BGAutoTuneReset(BGAutoTuneProcessor *processor);

/// In-place packed interleaved signed PCM16. Supports 8–192 kHz, 1–8 channels.
/// key: 0=C ... 11=B; scale: 0=major, 1=natural minor, 2=chromatic.
/// strength: 0–100; pitch: -10–10, using the existing +/- one-octave curve.
/// Corrects the manually transposed voice to the nearest note in the scale.
/// Full strength locks quickly to notes; lower strengths are partial and smoother.
/// Unvoiced audio is not tuned. Disabled effects are sample-exact passthrough.
/// Storage is allocated only on format changes, never in the per-sample loop.
void BGAutoTuneProcess(BGAutoTuneProcessor *processor, int16_t *samples,
    size_t frameCount, size_t channels, int sampleRate,
    int key, int scale, int strength, int pitch);

#ifdef __cplusplus
}
#endif
