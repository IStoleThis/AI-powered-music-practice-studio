#include "ONNXRuntimeBridge.h"
#include "ONNXRuntimeHeaders/onnxruntime_c_api.h"
#include <pthread.h>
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
    OrtSession *session;
    OrtMemoryInfo *memory_info;
};

// ONNX Runtime expects one environment per process. Creating and releasing it on
// every run is unnecessary, so it is created once and kept for the app's lifetime.
static pthread_once_t g_env_once = PTHREAD_ONCE_INIT;
static const OrtApi *g_api = NULL;
static OrtEnv *g_env = NULL;
static char g_env_error[512] = {0};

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

static void create_env_once(void) {
    const OrtApiBase *base = OrtGetApiBase();
    if (!base) { set_error(g_env_error, sizeof g_env_error, "ONNX Runtime API is unavailable"); return; }
    const OrtApi *api = base->GetApi(ORT_API_VERSION);
    if (!api) { set_error(g_env_error, sizeof g_env_error, "ONNX Runtime API version is incompatible"); return; }
    OrtEnv *env = NULL;
    if (!check_status(api, api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "HTDemucs6s", &env),
                      g_env_error, sizeof g_env_error)) return;
    g_api = api;
    g_env = env;
}

const char *htd6_runtime_version(void) {
    const OrtApiBase *base = OrtGetApiBase();
    return base ? base->GetVersionString() : "unavailable";
}

HTD6Session *htd6_create_session(const char *model_path, int intra_op_threads,
                                 char *error, size_t error_capacity) {
    pthread_once(&g_env_once, create_env_once);
    if (!g_env || !g_api) {
        set_error(error, error_capacity, g_env_error[0] ? g_env_error : "ONNX Runtime could not start");
        return NULL;
    }
    const OrtApi *api = g_api;

    HTD6Session *result = (HTD6Session *)calloc(1, sizeof(HTD6Session));
    if (!result) { set_error(error, error_capacity, "Unable to allocate ONNX session"); return NULL; }
    result->api = api;

    OrtSessionOptions *options = NULL;
    if (!check_status(api, api->CreateSessionOptions(&options), error, error_capacity)) goto fail;
    if (!check_status(api, api->SetIntraOpNumThreads(options, intra_op_threads > 0 ? intra_op_threads : 2), error, error_capacity)) goto fail;
    if (!check_status(api, api->SetInterOpNumThreads(options, 1), error, error_capacity)) goto fail;
    if (!check_status(api, api->SetSessionExecutionMode(options, ORT_SEQUENTIAL), error, error_capacity)) goto fail;
    // Graph optimizations must stay off for this model. Its export holds ~11,600 Constant
    // nodes feeding Shape/Range/ScatterND chains; constant folding (part of every
    // optimization level) materializes them, and loading then peaks at ~5.3 GB, far over
    // the ~3 GB iOS lets an app use on a 6 GB iPhone, so iOS killed the app mid-load.
    // Unoptimized, loading peaks at ~250 MB and a window at ~1 GB, and the guitar output
    // matches the optimized graph (max difference ~1e-6). Turning off only ConstantFolding,
    // or capping its output size, trips an out-of-bounds assertion in ONNX Runtime 1.28.2.
    // Measured on arm64 with the real model: Diagnostics/six-stem-probe.
    if (!check_status(api, api->SetSessionGraphOptimizationLevel(options, ORT_DISABLE_ALL), error, error_capacity)) goto fail;
    // iPhone memory limits: the default CPU arena never gives memory back and grows in
    // power-of-two regions, and the memory-pattern planner reserves a second large block
    // from the second window onward. Together they push the footprint past what iOS
    // allows. Plain malloc/free returns each window's activations to the system.
    if (!check_status(api, api->DisableCpuMemArena(options), error, error_capacity)) goto fail;
    if (!check_status(api, api->DisableMemPattern(options), error, error_capacity)) goto fail;
    // Busy-waiting worker threads only add heat and battery drain on a phone.
    if (!check_status(api, api->AddSessionConfigEntry(options, "session.intra_op.allow_spinning", "0"), error, error_capacity)) goto fail;
    if (!check_status(api, api->CreateSession(g_env, model_path, options, &result->session), error, error_capacity)) goto fail;
    api->ReleaseSessionOptions(options);
    options = NULL;

    if (!check_status(api, api->CreateCpuMemoryInfo(OrtDeviceAllocator, OrtMemTypeDefault, &result->memory_info), error, error_capacity)) goto fail;
    return result;

fail:
    if (options) api->ReleaseSessionOptions(options);
    htd6_destroy_session(result);
    return NULL;
}

int htd6_run(HTD6Session *session, const float *input, size_t input_count,
             float *guitar_output, size_t guitar_output_count, char *error, size_t error_capacity) {
    if (!session || !session->session || !input || !guitar_output ||
        input_count != HTD6_INPUT_COUNT || guitar_output_count != HTD6_GUITAR_OUTPUT_COUNT) {
        set_error(error, error_capacity, "Invalid six-stem inference buffer dimensions");
        return 0;
    }

    const int64_t input_shape[] = {1, 2, HTD6_SAMPLES};
    const char *input_names[] = {"mix"};
    const char *output_names[] = {"stems"};
    const OrtApi *api = session->api;
    const size_t channel_size = HTD6_SAMPLES;
    const size_t guitar_left_offset = HTD6_GUITAR_STEM_INDEX * 2 * channel_size;
    const size_t guitar_right_offset = guitar_left_offset + channel_size;
    OrtValue *input_value = NULL;
    OrtValue *output_value = NULL;
    OrtTensorTypeAndShapeInfo *output_info = NULL;
    ONNXTensorElementDataType output_type = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED;
    size_t actual_count = 0;
    float *data = NULL;
    int ok = 0;

    if (!check_status(api, api->CreateTensorWithDataAsOrtValue(
            session->memory_info, (void *)input, input_count * sizeof(float),
            input_shape, 3, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input_value),
            error, error_capacity)) return 0;

    if (!check_status(api, api->Run(session->session, NULL, input_names,
                                    (const OrtValue * const *)&input_value, 1,
                                    output_names, 1, &output_value),
                      error, error_capacity)) goto done;

    // The element count must be read from the tensor's type-and-shape info. Passing the
    // OrtValue itself (as the earlier bridge did) makes ONNX Runtime read unrelated memory
    // as a shape after the first window finishes.
    if (!check_status(api, api->GetTensorTypeAndShape(output_value, &output_info), error, error_capacity)) goto done;
    if (!check_status(api, api->GetTensorElementType(output_info, &output_type), error, error_capacity)) goto done;
    if (!check_status(api, api->GetTensorShapeElementCount(output_info, &actual_count), error, error_capacity)) goto done;
    if (output_type != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT || actual_count != HTD6_MODEL_OUTPUT_COUNT) {
        set_error(error, error_capacity, "Model output was not a float32 [1, 6, 2, 343980] tensor");
        goto done;
    }

    if (!check_status(api, api->GetTensorMutableData(output_value, (void **)&data), error, error_capacity)) goto done;
    if (!data) { set_error(error, error_capacity, "Model returned no output data"); goto done; }

    // Model order: drums, bass, other, vocals, guitar, piano.
    // Copy only guitar's planar left/right channels into the caller's smaller buffer.
    memcpy(guitar_output, data + guitar_left_offset, channel_size * sizeof(float));
    memcpy(guitar_output + channel_size, data + guitar_right_offset, channel_size * sizeof(float));
    ok = 1;

done:
    if (output_info) api->ReleaseTensorTypeAndShapeInfo(output_info);
    if (output_value) api->ReleaseValue(output_value);
    if (input_value) api->ReleaseValue(input_value);
    return ok;
}

void htd6_destroy_session(HTD6Session *session) {
    if (!session) return;
    if (session->api) {
        if (session->memory_info) session->api->ReleaseMemoryInfo(session->memory_info);
        if (session->session) session->api->ReleaseSession(session->session);
    }
    free(session);
}


// MARK: - Spotify Basic Pitch bridge

#define BP_INPUT_SAMPLES 43844
#define BP_NOTE_VALUES (172 * 88)
#define BP_CONTOUR_VALUES (172 * 264)

struct BasicPitchSession {
    const OrtApi *api;
    OrtSession *session;
    OrtMemoryInfo *memory_info;
};

BasicPitchSession *bp_create_session(const char *model_path, int intra_op_threads,
                                     char *error, size_t error_capacity) {
    pthread_once(&g_env_once, create_env_once);
    if (!g_env || !g_api) {
        set_error(error, error_capacity, g_env_error[0] ? g_env_error : "ONNX Runtime could not start");
        return NULL;
    }

    const OrtApi *api = g_api;
    BasicPitchSession *result = (BasicPitchSession *)calloc(1, sizeof(BasicPitchSession));
    if (!result) {
        set_error(error, error_capacity, "Unable to allocate Basic Pitch session");
        return NULL;
    }
    result->api = api;

    OrtSessionOptions *options = NULL;
    if (!check_status(api, api->CreateSessionOptions(&options), error, error_capacity)) goto bp_fail;
    if (!check_status(api, api->SetIntraOpNumThreads(options, intra_op_threads > 0 ? intra_op_threads : 2), error, error_capacity)) goto bp_fail;
    if (!check_status(api, api->SetInterOpNumThreads(options, 1), error, error_capacity)) goto bp_fail;
    if (!check_status(api, api->SetSessionExecutionMode(options, ORT_SEQUENTIAL), error, error_capacity)) goto bp_fail;
    if (!check_status(api, api->SetSessionGraphOptimizationLevel(options, ORT_ENABLE_BASIC), error, error_capacity)) goto bp_fail;
    if (!check_status(api, api->DisableCpuMemArena(options), error, error_capacity)) goto bp_fail;
    if (!check_status(api, api->DisableMemPattern(options), error, error_capacity)) goto bp_fail;
    if (!check_status(api, api->AddSessionConfigEntry(options, "session.intra_op.allow_spinning", "0"), error, error_capacity)) goto bp_fail;
    if (!check_status(api, api->CreateSession(g_env, model_path, options, &result->session), error, error_capacity)) goto bp_fail;
    api->ReleaseSessionOptions(options);
    options = NULL;

    if (!check_status(api, api->CreateCpuMemoryInfo(OrtDeviceAllocator, OrtMemTypeDefault, &result->memory_info), error, error_capacity)) goto bp_fail;
    return result;

bp_fail:
    if (options) api->ReleaseSessionOptions(options);
    bp_destroy_session(result);
    return NULL;
}

int bp_run(BasicPitchSession *session, const float *input, size_t input_count,
           float *notes, size_t notes_count, float *onsets, size_t onsets_count,
           float *contours, size_t contours_count, char *error, size_t error_capacity) {
    if (!session || !session->session || !input || !notes || !onsets || !contours ||
        input_count != BP_INPUT_SAMPLES || notes_count != BP_NOTE_VALUES ||
        onsets_count != BP_NOTE_VALUES || contours_count != BP_CONTOUR_VALUES) {
        set_error(error, error_capacity, "Invalid Basic Pitch inference buffer dimensions");
        return 0;
    }

    const int64_t input_shape[] = {1, BP_INPUT_SAMPLES, 1};
    const char *input_names[] = {"serving_default_input_2:0"};
    const char *output_names[] = {
        "StatefulPartitionedCall:1", // note activations
        "StatefulPartitionedCall:2", // onset activations
        "StatefulPartitionedCall:0"  // pitch contours
    };
    OrtValue *input_value = NULL;
    OrtValue *outputs[3] = {NULL, NULL, NULL};
    OrtTensorTypeAndShapeInfo *infos[3] = {NULL, NULL, NULL};
    float *data[3] = {NULL, NULL, NULL};
    const size_t expected[3] = {BP_NOTE_VALUES, BP_NOTE_VALUES, BP_CONTOUR_VALUES};
    float *destinations[3] = {notes, onsets, contours};
    int ok = 0;
    const OrtApi *api = session->api;

    if (!check_status(api, api->CreateTensorWithDataAsOrtValue(
            session->memory_info, (void *)input, input_count * sizeof(float),
            input_shape, 3, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input_value),
            error, error_capacity)) return 0;

    if (!check_status(api, api->Run(session->session, NULL, input_names,
                                    (const OrtValue * const *)&input_value, 1,
                                    output_names, 3, outputs),
                      error, error_capacity)) goto bp_done;

    for (size_t i = 0; i < 3; ++i) {
        ONNXTensorElementDataType type = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED;
        size_t count = 0;
        if (!check_status(api, api->GetTensorTypeAndShape(outputs[i], &infos[i]), error, error_capacity)) goto bp_done;
        if (!check_status(api, api->GetTensorElementType(infos[i], &type), error, error_capacity)) goto bp_done;
        if (!check_status(api, api->GetTensorShapeElementCount(infos[i], &count), error, error_capacity)) goto bp_done;
        if (type != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT || count != expected[i]) {
            set_error(error, error_capacity, "Basic Pitch returned an unexpected output tensor shape");
            goto bp_done;
        }
        if (!check_status(api, api->GetTensorMutableData(outputs[i], (void **)&data[i]), error, error_capacity)) goto bp_done;
        if (!data[i]) {
            set_error(error, error_capacity, "Basic Pitch returned an empty output tensor");
            goto bp_done;
        }
        memcpy(destinations[i], data[i], count * sizeof(float));
    }
    ok = 1;

bp_done:
    for (size_t i = 0; i < 3; ++i) {
        if (infos[i]) api->ReleaseTensorTypeAndShapeInfo(infos[i]);
        if (outputs[i]) api->ReleaseValue(outputs[i]);
    }
    if (input_value) api->ReleaseValue(input_value);
    return ok;
}

void bp_destroy_session(BasicPitchSession *session) {
    if (!session) return;
    if (session->api) {
        if (session->memory_info) session->api->ReleaseMemoryInfo(session->memory_info);
        if (session->session) session->api->ReleaseSession(session->session);
    }
    free(session);
}
