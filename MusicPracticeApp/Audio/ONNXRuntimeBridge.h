#ifndef ONNX_RUNTIME_BRIDGE_H
#define ONNX_RUNTIME_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct HTD6Session HTD6Session;

HTD6Session *htd6_create_session(const char *model_path, char *error, size_t error_capacity);
int htd6_run(HTD6Session *session, const float *input, size_t input_count,
             float *output, size_t output_count, char *error, size_t error_capacity);
void htd6_destroy_session(HTD6Session *session);

#ifdef __cplusplus
}
#endif

#endif
