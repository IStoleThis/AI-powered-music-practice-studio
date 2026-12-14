#ifndef ONNX_RUNTIME_BRIDGE_H
#define ONNX_RUNTIME_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct HTD6Session HTD6Session;
typedef struct BasicPitchSession BasicPitchSession;

/// Version string of the linked ONNX Runtime, for diagnostics.
const char *htd6_runtime_version(void);

/// Loads the model with low-memory CPU settings. Returns NULL and fills `error` on failure.
HTD6Session *htd6_create_session(const char *model_path, int intra_op_threads,
                                 char *error, size_t error_capacity);
int htd6_run(HTD6Session *session, const float *input, size_t input_count,
             float *output, size_t output_count, char *error, size_t error_capacity);
void htd6_destroy_session(HTD6Session *session);

/// Basic Pitch: 2-second mono 22.05 kHz audio -> note, onset and contour activations.
BasicPitchSession *bp_create_session(const char *model_path, int intra_op_threads,
                                     char *error, size_t error_capacity);
int bp_run(BasicPitchSession *session, const float *input, size_t input_count,
           float *notes, size_t notes_count, float *onsets, size_t onsets_count,
           float *contours, size_t contours_count, char *error, size_t error_capacity);
void bp_destroy_session(BasicPitchSession *session);

#ifdef __cplusplus
}
#endif

#endif
