#include "TrackMixer.h"

#include <math.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

enum {
    // One run is heard, one waits for its moment, one is in the mail and one is being written.
    RUNS = 4,
    MAX_TRACKS = 16,
    // Frames a run holds ahead of the audio thread: three quarters of a second.
    CAPACITY = 1 << 15,
    // Frames to fade in when a run starts, short enough for the attack of a note, and to fade out.
    FADE_IN = 64,
    FADE_OUT = 256,
    // Frames for a gain to go all the way from 0 to 1.
    GLIDE = 441
};

// What can be in the mail besides the number of a run.
enum { NOTHING = -1, STOP = -2 };

typedef struct {
    // For each track CAPACITY samples of the left channel, then of the right.
    float *samples;
    // Frames written, and frames the audio thread is done with.
    atomic_llong written, played;
    double start, speed;
    // Audio thread: frames since this run took over.
    int64_t age;
    atomic_bool in_use;
} Run;

struct TrackMixer {
    double sample_rate;
    int tracks;
    Run runs[RUNS];
    // From the other thread to the audio thread: the next run, or STOP.
    atomic_int mail;
    _Atomic float gain[MAX_TRACKS];
    // While `closed`, the audio thread keeps its hands off; while `busy`, it is still at it.
    atomic_bool closed, busy;

    // The audio thread's own: the run that is heard, the one that waits, and the gains as they are now.
    int current, next;
    bool is_ending;
    int ending;     // frames left of the fade-out
    float heard[MAX_TRACKS];
};

static int smaller(int a, int b) { return a < b ? a : b; }

static void let_go(TrackMixer *mixer, int run) {
    if (run >= 0) atomic_store_explicit(&mixer->runs[run].in_use, false, memory_order_release);
}

// MARK: - The other thread

static void forget_runs(TrackMixer *mixer) {
    atomic_store(&mixer->mail, NOTHING);
    mixer->current = NOTHING;
    mixer->next = NOTHING;
    mixer->is_ending = false;
    for (int i = 0; i < RUNS; i++) atomic_store(&mixer->runs[i].in_use, false);
}

// Waits until the audio thread is out of `track_mixer_render`, and keeps it from doing anything there.
static void close_mixer(TrackMixer *mixer) {
    atomic_store(&mixer->closed, true);
    while (atomic_load(&mixer->busy)) sched_yield();
}

TrackMixer *track_mixer_create(double sample_rate) {
    TrackMixer *mixer = calloc(1, sizeof(TrackMixer));
    if (!mixer) return NULL;
    mixer->sample_rate = sample_rate;
    for (int i = 0; i < RUNS; i++) {
        atomic_init(&mixer->runs[i].written, 0);
        atomic_init(&mixer->runs[i].played, 0);
        atomic_init(&mixer->runs[i].in_use, false);
    }
    for (int t = 0; t < MAX_TRACKS; t++) atomic_init(&mixer->gain[t], 1);
    atomic_init(&mixer->mail, NOTHING);
    atomic_init(&mixer->closed, false);
    atomic_init(&mixer->busy, false);
    forget_runs(mixer);
    return mixer;
}

void track_mixer_destroy(TrackMixer *mixer) {
    if (!mixer) return;
    close_mixer(mixer);
    for (int i = 0; i < RUNS; i++) free(mixer->runs[i].samples);
    free(mixer);
}

bool track_mixer_set_tracks(TrackMixer *mixer, int count) {
    if (count < 0 || count > MAX_TRACKS) return false;
    close_mixer(mixer);
    forget_runs(mixer);
    mixer->tracks = 0;
    bool has_room = true;
    for (int i = 0; i < RUNS; i++) {
        free(mixer->runs[i].samples);
        mixer->runs[i].samples = count > 0 ? calloc((size_t)count * 2 * CAPACITY, sizeof(float)) : NULL;
        if (count > 0 && !mixer->runs[i].samples) has_room = false;
    }
    if (has_room) mixer->tracks = count;
    for (int t = 0; t < MAX_TRACKS; t++) {
        atomic_store(&mixer->gain[t], 1);
        mixer->heard[t] = 1;
    }
    atomic_store(&mixer->closed, false);
    return has_room;
}

void track_mixer_reset(TrackMixer *mixer) {
    close_mixer(mixer);
    forget_runs(mixer);
    atomic_store(&mixer->closed, false);
}

void track_mixer_set_gain(TrackMixer *mixer, int track, float gain) {
    if (track < 0 || track >= MAX_TRACKS || !(gain >= 0)) return;
    atomic_store_explicit(&mixer->gain[track], gain > 1 ? 1 : gain, memory_order_relaxed);
}

int track_mixer_new_run(TrackMixer *mixer) {
    if (mixer->tracks == 0) return -1;
    for (int i = 0; i < RUNS; i++) {
        Run *run = &mixer->runs[i];
        if (atomic_load_explicit(&run->in_use, memory_order_acquire)) continue;
        atomic_store_explicit(&run->written, 0, memory_order_relaxed);
        atomic_store_explicit(&run->played, 0, memory_order_relaxed);
        run->age = 0;
        atomic_store_explicit(&run->in_use, true, memory_order_relaxed);
        return i;
    }
    return -1;
}

int track_mixer_room(TrackMixer *mixer, int run, int64_t *from) {
    long long played = atomic_load_explicit(&mixer->runs[run].played, memory_order_acquire);
    long long written = atomic_load_explicit(&mixer->runs[run].written, memory_order_relaxed);
    if (written < played) written = played;
    *from = written;
    return (int)(CAPACITY - (written - played));
}

void track_mixer_write(TrackMixer *mixer, int run, int track, int64_t from, const float *left, const float *right,
                       int frames) {
    if (track < 0 || track >= mixer->tracks) return;
    float *lane = mixer->runs[run].samples + (size_t)track * 2 * CAPACITY;
    for (int done = 0; done < frames;) {
        int at = (int)((from + done) & (CAPACITY - 1)), count = smaller(frames - done, CAPACITY - at);
        memcpy(lane + at, left + done, (size_t)count * sizeof(float));
        memcpy(lane + CAPACITY + at, right + done, (size_t)count * sizeof(float));
        done += count;
    }
}

void track_mixer_commit(TrackMixer *mixer, int run, int64_t end) {
    atomic_store_explicit(&mixer->runs[run].written, end, memory_order_release);
}

void track_mixer_start(TrackMixer *mixer, int run, double host_time, double speed) {
    mixer->runs[run].start = host_time;
    mixer->runs[run].speed = speed;
    // What was in the mail and hasn't been read is out of date.
    let_go(mixer, atomic_exchange_explicit(&mixer->mail, run, memory_order_acq_rel));
}

void track_mixer_stop(TrackMixer *mixer) {
    let_go(mixer, atomic_exchange_explicit(&mixer->mail, STOP, memory_order_acq_rel));
}

// MARK: - The audio thread

// Adds frames `from` ..< `to` of the block, out of `frames` over which the gains go from `heard` to `goal`.
// What isn't written yet stays silent, but its time passes, so the run is in time when it goes on.
static void play(TrackMixer *mixer, Run *run, float *left, float *right, int from, int to, int frames,
                 const float *goal) {
    long long played = atomic_load_explicit(&run->played, memory_order_relaxed);
    long long ready = atomic_load_explicit(&run->written, memory_order_acquire) - played;
    int count = ready <= 0 ? 0 : ready < to - from ? (int)ready : to - from;
    for (int t = 0; t < mixer->tracks; t++) {
        float start = mixer->heard[t], step = (goal[t] - start) / (float)frames;
        if (start == 0 && step == 0) continue;
        const float *lane = run->samples + (size_t)t * 2 * CAPACITY;
        for (int done = 0; done < count;) {
            int at = (int)((played + done) & (CAPACITY - 1)), n = smaller(count - done, CAPACITY - at);
            const float *in_left = lane + at, *in_right = lane + CAPACITY + at;
            float *out_left = left + from + done, *out_right = right + from + done;
            float gain = start + step * (float)(from + done);
            for (int i = 0; i < n; i++) {
                float g = gain + step * (float)i;
                out_left[i] += g * in_left[i];
                out_right[i] += g * in_right[i];
            }
            done += n;
        }
    }
    // The first moment of a run fades in.
    for (int i = from; i < to && run->age + (i - from) < FADE_IN; i++) {
        float g = (float)(run->age + (i - from) + 1) / FADE_IN;
        left[i] *= g;
        right[i] *= g;
    }
    run->age += to - from;
    atomic_store_explicit(&run->played, played + (to - from), memory_order_release);
}

// Fades frames 0 ..< `count` out, to be silent `left_over` frames after the first.
static void fade_out(float *left, float *right, int count, double left_over) {
    for (int i = 0; i < count; i++) {
        double g = (left_over - i) / FADE_OUT;
        if (g >= 1) continue;
        if (g < 0) g = 0;
        left[i] *= (float)g;
        right[i] *= (float)g;
    }
}

bool track_mixer_render(TrackMixer *mixer, float *left, float *right, int frames, double host_time) {
    memset(left, 0, (size_t)frames * sizeof(float));
    memset(right, 0, (size_t)frames * sizeof(float));
    atomic_store(&mixer->busy, true);
    if (atomic_load(&mixer->closed) || frames <= 0) {
        atomic_store(&mixer->busy, false);
        return false;
    }

    int news = atomic_exchange_explicit(&mixer->mail, NOTHING, memory_order_acq_rel);
    if (news != NOTHING) {
        let_go(mixer, mixer->next);
        mixer->next = news >= 0 ? news : NOTHING;
        if (news == STOP && !mixer->is_ending) {
            mixer->is_ending = true;
            mixer->ending = FADE_OUT;
        }
    }

    float goal[MAX_TRACKS];
    for (int t = 0; t < mixer->tracks; t++) {
        float wanted = atomic_load_explicit(&mixer->gain[t], memory_order_relaxed);
        float most = (float)frames / GLIDE, change = wanted - mixer->heard[t];
        if (mixer->current == NOTHING) mixer->heard[t] = wanted;   // nothing to hear: be there already
        goal[t] = mixer->current == NOTHING || fabsf(change) <= most ? wanted : mixer->heard[t] + copysignf(most, change);
    }

    // When the next run takes over, in frames from here.
    double until = INFINITY;
    if (mixer->next != NOTHING) {
        const Run *next = &mixer->runs[mixer->next];
        until = isfinite(host_time) ? round((next->start - host_time) * mixer->sample_rate * next->speed) : 0;
    }
    int turn = until >= frames ? frames : until > 0 ? (int)until : 0;
    bool sounds = mixer->current != NOTHING;

    if (mixer->current != NOTHING) {
        play(mixer, &mixer->runs[mixer->current], left, right, 0, turn, frames, goal);
        if (mixer->is_ending) {
            fade_out(left, right, turn, mixer->ending);
            mixer->ending -= turn;
        } else if (until < (double)frames + FADE_OUT) {
            fade_out(left, right, turn, until);
        }
    }
    if (mixer->is_ending && (mixer->ending <= 0 || mixer->current == NOTHING)) {
        let_go(mixer, mixer->current);
        mixer->current = NOTHING;
        mixer->is_ending = false;
    }
    if (until < frames) {
        let_go(mixer, mixer->current);
        mixer->current = mixer->next;
        mixer->next = NOTHING;
        mixer->is_ending = false;
        Run *run = &mixer->runs[mixer->current];
        if (until < 0) atomic_store_explicit(&run->played, (long long)-until, memory_order_release);
        play(mixer, run, left, right, turn, frames, frames, goal);
        sounds = true;
    }

    for (int t = 0; t < mixer->tracks; t++) mixer->heard[t] = goal[t];
    atomic_store(&mixer->busy, false);
    return sounds;
}
