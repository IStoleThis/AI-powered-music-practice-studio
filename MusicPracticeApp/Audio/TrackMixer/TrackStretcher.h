#ifndef TRACK_STRETCHER_H
#define TRACK_STRETCHER_H

#include "TrackMixer.h"

#ifdef __cplusplus
extern "C" {
#endif

/// Plays what leaves the mixer through one outlet at another speed, at the same pitch, and exactly in time.
///
/// Apple's time-pitch unit does the work. An audio engine that has one asks it for as many samples as the audio
/// hardware wants at a time, and then it slips: it takes a little more of the song than its speed calls for, and
/// keeps the rest in store, so everything is heard later and later. A stretcher asks for the same round number
/// every time, and tells the mixer exactly when each sample of the song is due.
typedef struct TrackStretcher TrackStretcher;

/// Null without the memory, or without the unit (it comes with iOS).
TrackStretcher *track_stretcher_create(TrackMixer *mixer, int outlet, double sample_rate);

/// Only when the audio thread has stopped using it.
void track_stretcher_destroy(TrackStretcher *stretcher);

/// Begins anew at a speed: whatever is still in the stretcher is dropped. It keeps speeds of whole 128ths below
/// 1, and of whole 512ths above it.
void track_stretcher_set_speed(TrackStretcher *stretcher, double speed);

/// Seconds from when sound is due at the outlet of the mixer until it is heard.
double track_stretcher_delay(double speed, double sample_rate);

/// Seconds by which the audio thread may ask the mixer for sound earlier than that.
double track_stretcher_most_ahead(double speed, double sample_rate);

/// Audio thread: the next `frames` frames. `host_time` is when the first of them is heard, in seconds, or 0 when
/// that isn't known. False when all is silent.
bool track_stretcher_render(TrackStretcher *stretcher, float *left, float *right, int frames, double host_time);

#ifdef __cplusplus
}
#endif

#endif
