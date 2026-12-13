#include "ONNXRuntimeBridge.h"
#include "ONNXRuntimeHeaders/onnxruntime_c_api.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#define HTD6_SAMPLES 343980
#define HTD6_INPUT_COUNT (2 * HTD6_SAMPLES)
#define HTD6_GUITAR_OUTPUT_COUNT (2 * HTD6_SAMPLES)
#define HTD6_MODEL_OUTPUT_COUNT (6 * 2 * HTD6_SAMPLES)
#define HTD6_GUITAR_STEM_INDEX 4

struct HTD6Session {
    const OrtApi *api;
    OrtEnv *env;
    OrtSession *session;
    OrtMemoryInfo *memory_info;
};

static void set_error(char *buffer, size_t capacity, const char *message) {
    if (buffer && capacity) {
        snprintf(buffer, capacity, "%s", message ? message : "Unknown ONNX Runtime error");
    }
}

static int check_status(const OrtApi *api, OrtStatus *status, char *error, size_t capacity) {
    if (!status) return 1;
    const char *message = api->GetErrorMessage(status);
    set_error(error, capacity, message);
    api->ReleaseStatus(status);
    return 0;
}

HTD6Session *htd6_create_session(const char *model_path, char *error, size_t error_capacity) {
    const OrtApiBase *base = OrtGetApiBase();
    if (!base) { set_error(error, error_capacity, "ONNX Runtime API is unavailable"); return NULL; }
    const OrtApi *api = base->GetApi(ORT_API_VERSION);
    if (!api) { set_error(error, error_capacity, "ONNX Runtime API version is incompatible"); return NULL; }

    HTD6Session *result = (HTD6Session *)calloc(1, sizeof(HTD6Session));
    if (!result) { set_error(error, error_capacity, "Unable to allocate ONNX session"); return NULL; }
    result->api = api;

    OrtSessionOptions *options = NULL;
    if (!check_status(api, api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "HTDemucs6s", &result->env), error, error_capacity)) goto fail;
    if (!check_status(api, api->CreateSessionOptions(&options), error, error_capacity)) goto fail;
    if (!check_status(api, api->SetIntraOpNumThreads(options, 2), error, error_capacity)) goto fail;
    if (!check_status(api, api->SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL), error, error_capacity)) goto fail;
    if (!check_status(api, api->CreateSession(result->env, model_path, options, &result->session), error, error_capacity)) goto fail;
    api->ReleaseSessionOptions(options);
    options = NULL;

    if (!check_status(api, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &result->memory_info), error, error_capacity)) goto fail;
    return result;

fail:
    if (options) api->ReleaseSessionOptions(options);
    htd6_destroy_session(result);
    return NULL;
}

int htd6_run(HTD6Session *session, const float *input, size_t input_count,
             float *guitar_output, size_t guitar_output_count, char *error, size_t error_capacity) {
    if (!session || !input || !guitar_output ||
        input_count != HTD6_INPUT_COUNT || guitar_output_count != HTD6_GUITAR_OUTPUT_COUNT) {
        set_error(error, error_capacity, "Invalid six-stem inference buffer dimensions");
        return 0;
    }

    const int64_t input_shape[] = {1, 2, HTD6_SAMPLES};
    OrtValue *input_value = NULL;
    OrtValue *output_value = NULL;
    const char *input_names[] = {"mix"};
    const char *output_names[] = {"stems"};
    const OrtApi *api = session->api;

    if (!check_status(api, api->CreateTensorWithDataAsOrtValue(
            session->memory_info, (void *)input, input_count * sizeof(float),
            input_shape, 3, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input_value),
            error, error_capacity)) return 0;

    OrtStatus *status = api->Run(session->session, NULL, input_names,
                                 (const OrtValue * const *)&input_value, 1,
                                 output_names, 1, &output_value);
    if (!check_status(api, status, error, error_capacity)) {
        api->ReleaseValue(input_value);
        return 0;
    }

    size_t actual_count = 0;
    status = api->GetTensorShapeElementCount(output_value, &actual_count);
    if (!check_status(api, status, error, error_capacity) || actual_count != HTD6_MODEL_OUTPUT_COUNT) {
        if (output_value) api->ReleaseValue(output_value);
        api->ReleaseValue(input_value);
        if (actual_count != HTD6_MODEL_OUTPUT_COUNT) {
            set_error(error, error_capacity, "Model output shape was not [1, 6, 2, 343980]");
        }
        return 0;
    }

    float *data = NULL;
    status = api->GetTensorMutableData(output_value, (void **)&data);
    if (!check_status(api, status, error, error_capacity) || !data) {
        if (output_value) api->ReleaseValue(output_value);
        api->ReleaseValue(input_value);
        return 0;
    }

    // Model order: drums, bass, other, vocals, guitar, piano.
    // Copy only guitar's planar left/right channels into the caller's smaller buffer.
    const size_t channel_size = HTD6_SAMPLES;
    const size_t guitar_left_offset = HTD6_GUITAR_STEM_INDEX * 2 * channel_size;
    const size_t guitar_right_offset = guitar_left_offset + channel_size;
    memcpy(guitar_output, data + guitar_left_offset, channel_size * sizeof(float));
    memcpy(guitar_output + channel_size, data + guitar_right_offset, channel_size * sizeof(float));

    api->ReleaseValue(output_value);
    api->ReleaseValue(input_value);
    return 1;
}

void htd6_destroy_session(HTD6Session *session) {
    if (!session) return;
    if (session->api) {
        if (session->memory_info) session->api->ReleaseMemoryInfo(session->memory_info);
        if (session->session) session->api->ReleaseSession(session->session);
        if (session->env) session->api->ReleaseEnv(session->env);
    }
    free(session);
}
