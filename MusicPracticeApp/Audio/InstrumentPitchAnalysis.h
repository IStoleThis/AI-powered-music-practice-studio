#ifndef INSTRUMENT_PITCH_ANALYSIS_H
#define INSTRUMENT_PITCH_ANALYSIS_H

#include <stddef.h>

#define MP_AUDIO_MAX_PITCH_COUNT 69
#define MP_AUDIO_HOP_SIZE 512

/// Writes frame-major, pitch-minor activation values in the range 0...1.
/// Returns the number of frames written, or a negative value on failure.
int mp_analyze_audio_pitches(const float *samples,
                             int sample_count,
                             float sample_rate,
                             int minimum_midi,
                             int maximum_midi,
                             float *activations,
                             int activation_capacity);

#endif
