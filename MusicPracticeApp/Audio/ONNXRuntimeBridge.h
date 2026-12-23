#ifndef ONNX_RUNTIME_BRIDGE_H
#define ONNX_RUNTIME_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct HTD6Session HTD6Session;

/// Version string of the linked ONNX Runtime, for diagnostics.
const char *htd6_runtime_version(void);

/// Loads the model with low-memory CPU settings. Returns NULL and fills `error` on failure.
HTD6Session *htd6_create_session(const char *model_path, int intra_op_threads,
                                 char *error, size_t error_capacity);
int htd6_run(HTD6Session *session, const float *input, size_t input_count,
             float *output, size_t output_count, char *error, size_t error_capacity);
void htd6_destroy_session(HTD6Session *session);

/// A small model that listens to a stretch of a recording: one block of numbers in, one or more out.
/// Finding the notes, the beat and the chords each use one.
typedef struct ListeningModel ListeningModel;

/// Loads a model file. Returns NULL and fills `error` on failure.
ListeningModel *listening_model_open(const char *model_path, int intra_op_threads,
                                     char *error, size_t error_capacity);
void listening_model_close(ListeningModel *model);

/// Spotify's Basic Pitch note model (Apache 2.0). One window is 43,844 mono samples at 22,050 Hz.
/// It yields 172 frames of 88 "note sounding" and 88 "note starts" values, and of 264 values that
/// show pitch in steps of a third of a semitone. Returns 1 on success.
int note_model_run(ListeningModel *model, const float *samples, size_t sample_count,
                   float *notes, float *onsets, float *contour, char *error, size_t error_capacity);

/// Beat This! (MIT). `spectrogram` holds `frames` x 128 values; `beats` and `bars` receive one value
/// for each frame: how much a beat, and the first beat of a bar, is heard there. Returns 1 on success.
int beat_model_run(ListeningModel *model, const float *spectrogram, size_t frames,
                   float *beats, float *bars, char *error, size_t error_capacity);

/// ChordNet (MIT). `spectrogram` holds 108 x 144 values; `votes` receives 108 x 170: how much each of
/// 170 chords is heard in each frame. Returns 1 on success.
int chord_model_run(ListeningModel *model, const float *spectrogram,
                    float *votes, char *error, size_t error_capacity);

#ifdef __cplusplus
}
#endif

#endif
