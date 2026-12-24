#include "TrackMixer.h"

#include <math.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

enum {
    // Runs that are heard, wait for their moment, fade out or are being written.
    RUNS = 6,
    // Runs without any sound, for ending what plays.
    ENDS = 6,
    MAX_TRACKS = 16,
    // Frames a run holds ahead of the audio thread: three quarters of a second.
    CAPACITY = 1 << 15,
    // Frames to fade in when a run starts, short enough for the attack of a note, and to fade out.
    FADE_IN = 64,
    FADE_OUT = 256,
    // Frames for a gain to go all the way from 0 to 1.
    GLIDE = 441,
    // This many frames away from the clock a run starts to make up for it, one frame a block. When it is so
    // late that sound must have been left out, it skips that much at once.
    DRIFT = 4,
    HICCUP = 220,
    // From block to block an outlet takes a frame more or less, by rounding. More than this is for its store.
    ROUNDING = 8,
    // Longest block in which that can be done (longer ones wait for the next chance), and the frames around
    // it that are needed for it.
    LONGEST = 8192,
    BEFORE = 1,
    AFTER = 2
};

// What can be in the mail besides the number of a run.
enum { NOTHING = -1, STOP = -2 };

typedef struct {
    // For each track CAPACITY samples of the left channel, then of the right. Null for an end.
    float *samples;
    // Frames written, and frames the audio thread is done with.
    atomic_llong written, played;
    double start;
    atomic_bool in_use;
} Run;

typedef struct {
    // From the other thread to the audio thread: the next run, or STOP.
    atomic_int mail;
    _Atomic double speed;
    // The most that what changes the speed there takes in store, and whether it is still as empty as it began.
    atomic_int store;
    atomic_bool is_new;
    // The audio thread's own: the run that is heard, the one that waits and the one that fades out; frames
    // left of fading in and out; and the gains as they are now.
    int current, next, leaving;
    int rising, falling;
    float heard[MAX_TRACKS];
    // The time of the last block (0 when it wasn't known) and its frames, and how many frames are in store.
    double last_time;
    int last_frames;
    double ahead;
} Outlet;

struct TrackMixer {
    double sample_rate;
    int tracks;
    // The audio thread's scratch paper: the left channel, then the right.
    float scratch[2][LONGEST + 1 + BEFORE + AFTER];
    Run runs[RUNS + ENDS];
    Outlet outlets[kTrackMixerOutlets];
    _Atomic float gain[MAX_TRACKS];
    // While `closed`, the audio thread keeps its hands off; while `busy`, it is still at it.
    atomic_bool closed, busy;
};

static int smaller(int a, int b) { return a < b ? a : b; }

static void let_go(TrackMixer *mixer, int run) {
    if (run >= 0) atomic_store_explicit(&mixer->runs[run].in_use, false, memory_order_release);
}

// MARK: - The other thread

static void forget_runs(TrackMixer *mixer) {
    for (int o = 0; o < kTrackMixerOutlets; o++) {
        Outlet *outlet = &mixer->outlets[o];
        atomic_store(&outlet->mail, NOTHING);
        outlet->current = NOTHING;
        outlet->next = NOTHING;
        outlet->leaving = NOTHING;
        outlet->last_time = 0;
    }
    for (int i = 0; i < RUNS + ENDS; i++) atomic_store(&mixer->runs[i].in_use, false);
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
    for (int i = 0; i < RUNS + ENDS; i++) {
        atomic_init(&mixer->runs[i].written, 0);
        atomic_init(&mixer->runs[i].played, 0);
        atomic_init(&mixer->runs[i].in_use, false);
    }
    for (int t = 0; t < MAX_TRACKS; t++) atomic_init(&mixer->gain[t], 1);
    for (int o = 0; o < kTrackMixerOutlets; o++) {
        atomic_init(&mixer->outlets[o].mail, NOTHING);
        atomic_init(&mixer->outlets[o].speed, 1);
        atomic_init(&mixer->outlets[o].store, 0);
        atomic_init(&mixer->outlets[o].is_new, true);
    }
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
    for (int t = 0; t < MAX_TRACKS; t++) atomic_store(&mixer->gain[t], 1);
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

static int unused_run(TrackMixer *mixer, int first, int count) {
    for (int i = first; i < first + count; i++) {
        Run *run = &mixer->runs[i];
        if (atomic_load_explicit(&run->in_use, memory_order_acquire)) continue;
        atomic_store_explicit(&run->written, 0, memory_order_relaxed);
        atomic_store_explicit(&run->played, 0, memory_order_relaxed);
        atomic_store_explicit(&run->in_use, true, memory_order_relaxed);
        return i;
    }
    return -1;
}

int track_mixer_new_run(TrackMixer *mixer) { return mixer->tracks == 0 ? -1 : unused_run(mixer, 0, RUNS); }

bool track_mixer_is_in_use(TrackMixer *mixer, int run) {
    return atomic_load_explicit(&mixer->runs[run].in_use, memory_order_acquire);
}

int track_mixer_room(TrackMixer *mixer, int run, int64_t *from) {
    long long played = atomic_load_explicit(&mixer->runs[run].played, memory_order_acquire);
    long long written = atomic_load_explicit(&mixer->runs[run].written, memory_order_relaxed);
    if (written < played) written = played;
    *from = written;
    return (int)(CAPACITY - BEFORE - (written - played));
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

static void send(TrackMixer *mixer, int outlet, int news) {
    // What was in the mail and hasn't been read is out of date.
    let_go(mixer, atomic_exchange_explicit(&mixer->outlets[outlet].mail, news, memory_order_acq_rel));
}

void track_mixer_set_speed(TrackMixer *mixer, int outlet, double speed, int store) {
    atomic_store(&mixer->outlets[outlet].speed, speed);
    atomic_store(&mixer->outlets[outlet].store, store);
    atomic_store(&mixer->outlets[outlet].is_new, true);
}

void track_mixer_start(TrackMixer *mixer, int outlet, int run, double host_time) {
    mixer->runs[run].start = host_time;
    send(mixer, outlet, run);
}

void track_mixer_end(TrackMixer *mixer, int outlet, double host_time) {
    int end = unused_run(mixer, RUNS, ENDS);
    if (end >= 0) track_mixer_start(mixer, outlet, end, host_time); else send(mixer, outlet, STOP);
}

void track_mixer_stop(TrackMixer *mixer) {
    for (int o = 0; o < kTrackMixerOutlets; o++) send(mixer, o, STOP);
}

// MARK: - The audio thread

// One block of sound on its way out, with the level of each track at its start and at its end.
typedef struct {
    float *left, *right;
    int frames;
    const float *start, *end;
} Block;

// Adds `count` frames of a run, from its frame `first` on, to `left` and `right`. They belong to frame `at`
// of the block and on. What isn't written yet stays silent.
static void mix(TrackMixer *mixer, Run *run, long long first, float *left, float *right, int at, int count,
                const Block *block) {
    long long ready = atomic_load_explicit(&run->written, memory_order_acquire) - first;
    int heard = ready <= 0 ? 0 : ready < count ? (int)ready : count;
    int skipped = first < 0 ? smaller((int)-first, heard) : 0;   // before the run there is nothing
    for (int t = 0; t < mixer->tracks; t++) {
        float level = block->start[t], step = (block->end[t] - level) / (float)block->frames;
        if (level == 0 && step == 0) continue;
        const float *lane = run->samples + (size_t)t * 2 * CAPACITY;
        for (int done = skipped; done < heard;) {
            int from = (int)((first + done) & (CAPACITY - 1)), n = smaller(heard - done, CAPACITY - from);
            const float *in_left = lane + from, *in_right = lane + CAPACITY + from;
            float *out_left = left + done, *out_right = right + done;
            float start = level + step * (float)(at + done);
            for (int i = 0; i < n; i++) {
                float gain = start + step * (float)i;
                out_left[i] += gain * in_left[i];
                out_right[i] += gain * in_right[i];
            }
            done += n;
        }
    }
}

// Adds the next `count` frames of a run to the block, from frame `at` on. Their time passes even if they
// aren't written yet, so the run is in time when it goes on.
static void add(TrackMixer *mixer, Run *run, float *left, float *right, int at, int count, const Block *block) {
    long long played = atomic_load_explicit(&run->played, memory_order_relaxed);
    mix(mixer, run, played, left, right, at, count, block);
    atomic_store_explicit(&run->played, played + count, memory_order_release);
}

// The value `x` of the way from b to c, on a smooth curve through all four.
static float between(float a, float b, float c, float d, float x) {
    return b + 0.5f * x * (c - a + x * (2 * a - 5 * b + 4 * c - d + x * (3 * (b - c) + d - a)));
}

// Plays `count` frames in the time of `count + more`, from frame `at` of the block on. For one frame more or
// less nobody hears that it is a hair higher or lower.
static void add_bent(TrackMixer *mixer, Run *run, int at, int count, int more, const Block *block) {
    long long played = atomic_load_explicit(&run->played, memory_order_relaxed);
    int taken = count + more, length = BEFORE + taken + AFTER;
    float *left = mixer->scratch[0], *right = mixer->scratch[1];
    memset(left, 0, (size_t)length * sizeof(float));
    memset(right, 0, (size_t)length * sizeof(float));
    mix(mixer, run, played - BEFORE, left, right, at, length, block);
    double step = (double)taken / count;
    for (int i = 0; i < count; i++) {
        double place = i * step;
        int k = (int)place + BEFORE;
        float x = (float)(place - (int)place);
        block->left[at + i] += between(left[k - 1], left[k], left[k + 1], left[k + 2], x);
        block->right[at + i] += between(right[k - 1], right[k], right[k + 1], right[k + 2], x);
    }
    atomic_store_explicit(&run->played, played + taken, memory_order_release);
}

// The same for up to FADE_OUT frames, while the run gets louder or softer: from `level` by `step` a frame.
static void add_fading(TrackMixer *mixer, Run *run, int at, int count, float level, float step, const Block *block) {
    float left[FADE_OUT] = {0}, right[FADE_OUT] = {0};
    add(mixer, run, left, right, at, count, block);
    for (int i = 0; i < count; i++) {
        float gain = level + step * (float)i;
        block->left[at + i] += gain * left[i];
        block->right[at + i] += gain * right[i];
    }
}

// Plays the current run for `count` frames from frame `at` of the block on, taking `more` frames than that.
static void go_on(TrackMixer *mixer, Outlet *outlet, int at, int count, int more, const Block *block) {
    if (outlet->current == NOTHING || count <= 0) return;
    Run *run = &mixer->runs[outlet->current];
    int soft = smaller(outlet->rising, count);
    if (soft > 0) {
        add_fading(mixer, run, at, soft, (float)(FADE_IN - outlet->rising + 1) / FADE_IN, 1.f / FADE_IN, block);
        outlet->rising -= soft;
        at += soft;
        count -= soft;
    }
    if (count <= 0) return;
    if (more != 0 && count > FADE_IN && count <= LONGEST) add_bent(mixer, run, at, count, more, block);
    else add(mixer, run, block->left + at, block->right + at, at, count, block);
}

// How many frames of the song pass at an outlet from `from` to `to`.
static double frames_between(const TrackMixer *mixer, const Outlet *outlet, double from, double to) {
    return (to - from) * mixer->sample_rate * atomic_load_explicit(&outlet->speed, memory_order_relaxed);
}

// Finds out how many frames what comes after an outlet has in store, from what it took for the last block and
// the time that block lasted. Sound that was left out isn't in store: `keep_time` sees to that. Returns how
// many frames of this block it has taken already, because it can take one in parts.
static int take_stock(TrackMixer *mixer, Outlet *outlet, int frames, double host_time) {
    int before = host_time > 0 && host_time == outlet->last_time ? outlet->last_frames : 0;
    if (atomic_load(&outlet->is_new)) {
        outlet->ahead = 0;
    } else if (outlet->last_time > 0 && host_time > outlet->last_time) {
        double more = outlet->last_frames - frames_between(mixer, outlet, outlet->last_time, host_time);
        double store = atomic_load_explicit(&outlet->store, memory_order_relaxed);
        if (more > ROUNDING || (more < -ROUNDING && more > -HICCUP)) outlet->ahead = fmax(0, fmin(outlet->ahead + more, store));
    }
    outlet->last_time = host_time;
    outlet->last_frames = before + frames;
    return before;
}

// Compares the run that is heard with the clock. `before` frames of this block are played already. Returns how
// many frames more than it gives it should take now: -1, 0 or 1.
static int keep_time(TrackMixer *mixer, Outlet *outlet, double host_time, int before) {
    if (outlet->current == NOTHING) return 0;
    Run *run = &mixer->runs[outlet->current];
    long long played = atomic_load_explicit(&run->played, memory_order_relaxed);
    double late = frames_between(mixer, outlet, run->start, host_time) + before + outlet->ahead - (double)played;
    if (late > HICCUP) {
        atomic_store_explicit(&run->played, played + llround(late), memory_order_release);
        outlet->rising = FADE_IN;
        return 0;
    }
    return late > DRIFT ? 1 : late < -DRIFT ? -1 : 0;
}

// The current run gives way: `fade_out` takes care of it from now on.
static void give_way(TrackMixer *mixer, Outlet *outlet) {
    if (outlet->current == NOTHING) return;
    let_go(mixer, outlet->leaving);
    outlet->leaving = outlet->current;
    outlet->falling = FADE_OUT;
    outlet->current = NOTHING;
}

// Goes on fading out from frame `at` of the block on.
static void fade_out(TrackMixer *mixer, Outlet *outlet, int at, const Block *block) {
    if (outlet->leaving == NOTHING) return;
    int count = smaller(outlet->falling, block->frames - at);
    add_fading(mixer, &mixer->runs[outlet->leaving], at, count, (float)outlet->falling / FADE_OUT, -1.f / FADE_OUT, block);
    outlet->falling -= count;
    if (outlet->falling > 0) return;
    let_go(mixer, outlet->leaving);
    outlet->leaving = NOTHING;
}

static bool render(TrackMixer *mixer, Outlet *outlet, float *left, float *right, int frames, double host_time) {
    int news = atomic_exchange_explicit(&outlet->mail, NOTHING, memory_order_acq_rel);
    if (news != NOTHING) {
        let_go(mixer, outlet->next);
        outlet->next = news >= 0 ? news : NOTHING;
        if (news == STOP) give_way(mixer, outlet);
    }

    bool sounds = outlet->current != NOTHING || outlet->leaving != NOTHING;
    float goal[MAX_TRACKS];
    for (int t = 0; t < mixer->tracks; t++) {
        float wanted = atomic_load_explicit(&mixer->gain[t], memory_order_relaxed);
        float most = (float)frames / GLIDE, change = wanted - outlet->heard[t];
        if (!sounds) outlet->heard[t] = wanted;   // nothing to hear: be there already
        goal[t] = !sounds || fabsf(change) <= most ? wanted : outlet->heard[t] + copysignf(most, change);
    }
    Block block = {left, right, frames, outlet->heard, goal};

    // When the next run takes over, in frames from here.
    bool knows_time = isfinite(host_time) && host_time > 0;
    int before = take_stock(mixer, outlet, frames, knows_time ? host_time : 0);
    double until = INFINITY;
    if (outlet->next != NOTHING && knows_time) {
        until = round(frames_between(mixer, outlet, host_time, mixer->runs[outlet->next].start) - before - outlet->ahead);
    }
    int turn = until >= frames ? frames : until > 0 ? (int)until : 0;

    fade_out(mixer, outlet, 0, &block);
    go_on(mixer, outlet, 0, turn, knows_time ? keep_time(mixer, outlet, host_time, before) : 0, &block);
    if (until < frames) {
        if (outlet->current != NOTHING) {
            // The old run goes on for a moment while the new one starts.
            give_way(mixer, outlet);
            fade_out(mixer, outlet, turn, &block);
        }
        Run *run = &mixer->runs[outlet->next];
        if (run->samples) {
            if (until < 0) atomic_store_explicit(&run->played, (long long)-until, memory_order_release);
            outlet->current = outlet->next;
            outlet->rising = FADE_IN;
            atomic_store(&outlet->is_new, false);
            go_on(mixer, outlet, turn, frames - turn, 0, &block);
            sounds = true;
        } else {
            let_go(mixer, outlet->next);
        }
        outlet->next = NOTHING;
    }
    for (int t = 0; t < mixer->tracks; t++) outlet->heard[t] = goal[t];
    return sounds;
}

bool track_mixer_render(TrackMixer *mixer, int outlet, float *left, float *right, int frames, double host_time) {
    if (frames <= 0) return false;
    memset(left, 0, (size_t)frames * sizeof(float));
    memset(right, 0, (size_t)frames * sizeof(float));
    atomic_store(&mixer->busy, true);
    bool sounds = !atomic_load(&mixer->closed) && render(mixer, &mixer->outlets[outlet], left, right, frames, host_time);
    atomic_store(&mixer->busy, false);
    return sounds;
}
