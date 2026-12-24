#ifndef TRACK_MIXER_H
#define TRACK_MIXER_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Mixes the tracks of a song for the audio thread, exactly in step.
///
/// Two tracks a few hundredths of a second apart sound like an echo. So the tracks don't play side by
/// side, each started on its own: there is one place in the song, and all of them are read from there.
///
/// Playing from some place in the song is a *run*. Another thread reads the files a little ahead and
/// writes every track into the run. The run starts at a moment on the host clock, and goes on until the
/// next one takes over at its own moment, without a gap. The audio thread never waits for anything.
///
/// A run keeps to the clock from start to end. The clock of the audio hardware is a little faster or slower
/// than the phone's, so now and then a run takes one sample more or less than it gives; and when a busy phone
/// leaves out a stretch of sound, the run leaves it out too, instead of being late from then on.
///
/// The sound leaves through one of a few outlets: straight to the loudspeaker, or by way of something that
/// changes its speed. A run can take over at one outlet at the moment that another ends at the other.
///
/// What changes the speed looks ahead, and takes more frames than the speed calls for when it wants to look
/// further. From then on everything is heard that much later. The mixer notices, and keeps that much ahead.
///
/// Everything but `track_mixer_render` belongs to one other thread at a time. Setting a gain and stopping
/// may come from any thread.
typedef struct TrackMixer TrackMixer;

enum { kTrackMixerOutlets = 3 };

/// Null when there is no memory for it.
TrackMixer *track_mixer_create(double sample_rate);
void track_mixer_destroy(TrackMixer *mixer);

/// Makes room for this many tracks, all at full level, and forgets every run. False without the memory.
bool track_mixer_set_tracks(TrackMixer *mixer, int count);

/// Forgets every run, whether it is sounding or waiting.
void track_mixer_reset(TrackMixer *mixer);

/// How loud a track is, 0...1. It gets there within a hundredth of a second, so it doesn't click.
void track_mixer_set_gain(TrackMixer *mixer, int track, float gain);

/// An empty run, or -1 when all are in use (the audio thread frees them as it gets to newer ones).
int track_mixer_new_run(TrackMixer *mixer);

/// Whether the audio thread still needs a run.
bool track_mixer_is_in_use(TrackMixer *mixer, int run);

/// How many frames there is room for in a run. `from` gets the frame to go on with, counted from the start
/// of the run. When the audio thread has overtaken the writer that is further on than what was written.
int track_mixer_room(TrackMixer *mixer, int run, int64_t *from);

/// Writes frames `from` and on of one track. They are heard once `track_mixer_commit` says that every
/// track is written up to `end`.
void track_mixer_write(TrackMixer *mixer, int run, int track, int64_t from, const float *left, const float *right,
                       int frames);
void track_mixer_commit(TrackMixer *mixer, int run, int64_t end);

/// How many seconds of the song go into one second at an outlet (1 to begin with). What changes the speed
/// there must have been emptied just now. It may come to take up to `store` frames more than that calls for.
void track_mixer_set_speed(TrackMixer *mixer, int outlet, double speed, int store);

/// Lets a run take over an outlet at `host_time` (in seconds). If that has passed when the audio thread
/// hears of it, it leaves out what is late.
void track_mixer_start(TrackMixer *mixer, int outlet, int run, double host_time);

/// Ends what leaves through an outlet at `host_time`, and drops what is waiting there.
void track_mixer_end(TrackMixer *mixer, int outlet, double host_time);

/// Fades out what is heard and drops what is waiting, everywhere and now.
void track_mixer_stop(TrackMixer *mixer);

/// Audio thread: the next `frames` frames of an outlet. `host_time` is when the first of them is due, in
/// seconds. When that isn't known for once (0 or not a number), a run that waits goes on waiting. False when
/// all is silent.
bool track_mixer_render(TrackMixer *mixer, int outlet, float *left, float *right, int frames, double host_time);

#ifdef __cplusplus
}
#endif

#endif
