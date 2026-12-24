#include "TrackStretcher.h"

#if __APPLE__

#include <AudioToolbox/AudioToolbox.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

enum {
    // The unit works on pieces of 4096 samples. It moves through what is heard by a 32nd of that when it slows the
    // song down and by an eighth when it speeds it up, and through the song by whole samples.
    PIECE = 4096,
    // Frames made at a time: whole steps of the unit.
    BLOCK = 1024,
    // After this many frames of silence nothing is left in the unit.
    EMPTY = 2 * PIECE
};

struct TrackStretcher {
    TrackMixer *mixer;
    int outlet;
    double sample_rate;
    AudioUnit unit;
    // From the other thread: the speed to begin anew at, or 0.
    _Atomic double news;
    // The audio thread's own. The block that is made and the frames of it that haven't been heard yet.
    float left[BLOCK], right[BLOCK];
    int waiting;
    // When its first frame is heard, 0 when that isn't known.
    double moment;
    double speed;
    // Since it began anew: frames made before this block, frames of the song taken, and how many of those it took
    // to begin with, before the first one that it made anything of.
    long long made, taken;
    double first;
    // Frames of silence it took last.
    int silence;
    double clock;
};

// The unit asks for more of the song. It takes what its speed calls for, and now and then some more, to have all of
// the next note ahead. That much earlier it has to get what comes after.
static OSStatus take(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *stamp, UInt32 bus,
                     UInt32 frames, AudioBufferList *list) {
    (void)flags, (void)stamp, (void)bus;
    TrackStretcher *s = context;
    if (!list->mBuffers[0].mData || !list->mBuffers[1].mData) return kAudio_ParamError;
    double ahead = (double)s->taken - s->first - (double)s->made * s->speed;
    double due = s->made > 0 && s->moment > 0 ? s->moment + ahead / (s->sample_rate * s->speed) : 0;
    bool sounds = track_mixer_render(s->mixer, s->outlet, list->mBuffers[0].mData, list->mBuffers[1].mData, (int)frames,
                                     due, s->speed);
    s->taken += frames;
    s->silence = sounds ? 0 : s->silence + (int)frames < EMPTY ? s->silence + (int)frames : EMPTY;
    return noErr;
}

static void set(AudioUnit unit, AudioUnitParameterID parameter, double value) {
    AudioUnitSetParameter(unit, parameter, kAudioUnitScope_Global, 0, (AudioUnitParameterValue)value, 0);
}

static void begin_anew(TrackStretcher *s, double speed) {
    s->speed = speed;
    s->made = 0;
    s->taken = 0;
    s->first = 0;
    s->waiting = 0;
    s->silence = EMPTY;
    AudioUnitReset(s->unit, kAudioUnitScope_Global, 0);
    set(s->unit, kNewTimePitchParam_Rate, speed);
    // Slowed down, sound is stretched from short pieces. Few of them smear every note into an echo of itself; many
    // keep it crisp. Faster than the song, few are enough and easier on the battery.
    set(s->unit, kNewTimePitchParam_Smoothness, speed < 1 ? 32 : 8);
    // Looking after the attack of each note keeps it crisp when it is stretched. Faster than the song it is as crisp
    // without, but would come up to 80 ms late.
    set(s->unit, kNewTimePitchParam_EnableTransientPreservation, speed < 1 ? 1 : 0);
}

static void make_block(TrackStretcher *s) {
    struct { AudioBufferList list; AudioBuffer second; } buffers;
    buffers.list.mNumberBuffers = 2;
    float *out[2] = {s->left, s->right};
    for (int i = 0; i < 2; i++) {
        AudioBuffer *buffer = i == 0 ? &buffers.list.mBuffers[0] : &buffers.second;
        *buffer = (AudioBuffer){1, sizeof s->left, out[i]};
    }
    AudioTimeStamp stamp = {.mSampleTime = s->clock, .mFlags = kAudioTimeStampSampleTimeValid};
    AudioUnitRenderActionFlags flags = 0;
    OSStatus status = AudioUnitRender(s->unit, &flags, &stamp, 0, BLOCK, &buffers.list);
    bool has_sound = status == noErr && !(flags & kAudioUnitRenderAction_OutputIsSilence);
    for (int i = 0; i < 2; i++) {
        const void *made = (i == 0 ? &buffers.list.mBuffers[0] : &buffers.second)->mData;
        if (!has_sound) memset(out[i], 0, sizeof s->left);
        else if (made != out[i]) memcpy(out[i], made, sizeof s->left);
    }
    if (s->made == 0) s->first = (double)s->taken - BLOCK * s->speed;
    s->made += BLOCK;
    s->clock += BLOCK;
    s->waiting = BLOCK;
}

bool track_stretcher_render(TrackStretcher *s, float *left, float *right, int frames, double host_time) {
    double speed = atomic_exchange(&s->news, 0);
    if (speed > 0) begin_anew(s, speed);
    int done = 0;
    while (done < frames) {
        if (s->waiting == 0) {
            if (s->silence == EMPTY && track_mixer_has_nothing(s->mixer, s->outlet)) break;
            s->moment = host_time > 0 ? host_time + done / s->sample_rate : 0;
            make_block(s);
        }
        int count = frames - done < s->waiting ? frames - done : s->waiting;
        memcpy(left + done, s->left + BLOCK - s->waiting, (size_t)count * sizeof(float));
        memcpy(right + done, s->right + BLOCK - s->waiting, (size_t)count * sizeof(float));
        s->waiting -= count;
        done += count;
    }
    memset(left + done, 0, (size_t)(frames - done) * sizeof(float));
    memset(right + done, 0, (size_t)(frames - done) * sizeof(float));
    return done > 0;
}

// MARK: - The other thread

TrackStretcher *track_stretcher_create(TrackMixer *mixer, int outlet, double sample_rate) {
    TrackStretcher *s = calloc(1, sizeof(TrackStretcher));
    if (!s) return NULL;
    s->mixer = mixer;
    s->outlet = outlet;
    s->sample_rate = sample_rate;
    s->speed = 1;
    s->silence = EMPTY;
    atomic_init(&s->news, 0);
    AudioComponentDescription kind = {kAudioUnitType_FormatConverter, kAudioUnitSubType_NewTimePitch,
                                      kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent component = AudioComponentFindNext(NULL, &kind);
    AudioStreamBasicDescription format = {
        .mSampleRate = sample_rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
        .mBytesPerPacket = sizeof(float), .mFramesPerPacket = 1, .mBytesPerFrame = sizeof(float),
        .mChannelsPerFrame = 2, .mBitsPerChannel = 32
    };
    UInt32 most = BLOCK;
    AURenderCallbackStruct input = {take, s};
    if (component && AudioComponentInstanceNew(component, &s->unit) == noErr
        && AudioUnitSetProperty(s->unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, sizeof format) == noErr
        && AudioUnitSetProperty(s->unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, sizeof format) == noErr
        && AudioUnitSetProperty(s->unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &most, sizeof most) == noErr
        && AudioUnitSetProperty(s->unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &input, sizeof input) == noErr
        && AudioUnitInitialize(s->unit) == noErr) return s;
    track_stretcher_destroy(s);
    return NULL;
}

void track_stretcher_destroy(TrackStretcher *s) {
    if (!s) return;
    if (s->unit) {
        AudioUnitUninitialize(s->unit);
        AudioComponentInstanceDispose(s->unit);
    }
    free(s);
}

void track_stretcher_set_speed(TrackStretcher *s, double speed) { atomic_store(&s->news, speed); }

// Half a piece is ahead in the song, and half a piece behind in what is heard.
double track_stretcher_delay(double speed, double sample_rate) { return PIECE / 2 * (1 + 1 / speed) / sample_rate; }

// A block, and what the unit may have in store: with all of a piece ahead it takes no more.
double track_stretcher_most_ahead(double speed, double sample_rate) {
    double store = speed < 1 ? PIECE / 2 * (1 - speed) + PIECE / 32 : 0;
    return (BLOCK + store / speed) / sample_rate;
}

#endif
