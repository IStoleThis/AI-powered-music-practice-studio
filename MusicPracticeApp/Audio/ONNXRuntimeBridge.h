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

/// Spotify's Basic Pitch note model (Apache 2.0). One window is 43,844 mono samples at
/// 22,050 Hz; it yields 172 frames of 88 "note sounding" and 88 "note starts" values.
typedef struct BPSession BPSession;

BPSession *bp_create_session(const char *model_path, int intra_op_threads,
                             char *error, size_t error_capacity);
/// `notes` and `onsets` each receive 172 x 88 values, frame-major. Returns 1 on success.
int bp_run(BPSession *session, const float *input, size_t input_count,
           float *notes, float *onsets, size_t output_count, char *error, size_t error_capacity);
void bp_destroy_session(BPSession *session);

#ifdef __cplusplus
}
#endif

#endif
