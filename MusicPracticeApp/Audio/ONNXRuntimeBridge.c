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

// MARK: - Small models

struct ListeningModel {
    const OrtApi *api;
    OrtSession *session;
    OrtMemoryInfo *memory_info;
};

ListeningModel *listening_model_open(const char *model_path, int intra_op_threads,
                                     char *error, size_t error_capacity) {
    pthread_once(&g_env_once, create_env_once);
    if (!g_env || !g_api) {
        set_error(error, error_capacity, g_env_error[0] ? g_env_error : "ONNX Runtime could not start");
        return NULL;
    }
    const OrtApi *api = g_api;

    ListeningModel *result = (ListeningModel *)calloc(1, sizeof(ListeningModel));
    if (!result) { set_error(error, error_capacity, "Unable to allocate ONNX session"); return NULL; }
    result->api = api;

    // These models are small (at most 10 MB), so ONNX Runtime's normal graph optimizations are fine.
    OrtSessionOptions *options = NULL;
    if (!check_status(api, api->CreateSessionOptions(&options), error, error_capacity)) goto fail;
    if (!check_status(api, api->SetIntraOpNumThreads(options, intra_op_threads > 0 ? intra_op_threads : 2), error, error_capacity)) goto fail;
    if (!check_status(api, api->SetInterOpNumThreads(options, 1), error, error_capacity)) goto fail;
    if (!check_status(api, api->SetSessionExecutionMode(options, ORT_SEQUENTIAL), error, error_capacity)) goto fail;
    // The beat model needs a few hundred MB for a moment. Give them back right away.
    if (!check_status(api, api->DisableCpuMemArena(options), error, error_capacity)) goto fail;
    if (!check_status(api, api->DisableMemPattern(options), error, error_capacity)) goto fail;
    if (!check_status(api, api->AddSessionConfigEntry(options, "session.intra_op.allow_spinning", "0"), error, error_capacity)) goto fail;
    if (!check_status(api, api->CreateSession(g_env, model_path, options, &result->session), error, error_capacity)) goto fail;
    api->ReleaseSessionOptions(options);
    options = NULL;

    if (!check_status(api, api->CreateCpuMemoryInfo(OrtDeviceAllocator, OrtMemTypeDefault, &result->memory_info), error, error_capacity)) goto fail;
    return result;

fail:
    if (options) api->ReleaseSessionOptions(options);
    listening_model_close(result);
    return NULL;
}

void listening_model_close(ListeningModel *model) {
    if (!model) return;
    if (model->api) {
        if (model->memory_info) model->api->ReleaseMemoryInfo(model->memory_info);
        if (model->session) model->api->ReleaseSession(model->session);
    }
    free(model);
}

typedef struct {
    const char *name;
    float *values;
    size_t count;
} ModelOutput;

static int copy_output(const OrtApi *api, OrtValue *value, ModelOutput output, char *error, size_t error_capacity) {
    OrtTensorTypeAndShapeInfo *info = NULL;
    ONNXTensorElementDataType type = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED;
    size_t count = 0;
    float *data = NULL;
    int ok = 0;
    if (!check_status(api, api->GetTensorTypeAndShape(value, &info), error, error_capacity)) goto done;
    if (!check_status(api, api->GetTensorElementType(info, &type), error, error_capacity)) goto done;
    if (!check_status(api, api->GetTensorShapeElementCount(info, &count), error, error_capacity)) goto done;
    if (type != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT || count != output.count) {
        set_error(error, error_capacity, "The model's answer has an unexpected size");
        goto done;
    }
    if (!check_status(api, api->GetTensorMutableData(value, (void **)&data), error, error_capacity)) goto done;
    if (!data) { set_error(error, error_capacity, "The model returned no answer"); goto done; }
    memcpy(output.values, data, count * sizeof(float));
    ok = 1;
done:
    if (info) api->ReleaseTensorTypeAndShapeInfo(info);
    return ok;
}

#define MAX_OUTPUTS 3

static int run_model(ListeningModel *model, const char *input_name, const float *input, const int64_t *shape,
                     size_t rank, const ModelOutput *outputs, size_t output_count, char *error, size_t error_capacity) {
    size_t input_count = 1;
    for (size_t i = 0; i < rank; i++) input_count *= (size_t)shape[i];
    int is_complete = model && model->session && input && input_count > 0 && output_count <= MAX_OUTPUTS;
    for (size_t i = 0; is_complete && i < output_count; i++) is_complete = outputs[i].values != NULL;
    if (!is_complete) {
        set_error(error, error_capacity, "Something is missing to run the model");
        return 0;
    }

    const OrtApi *api = model->api;
    const char *output_names[MAX_OUTPUTS] = {NULL};
    OrtValue *input_value = NULL;
    OrtValue *values[MAX_OUTPUTS] = {NULL};
    int ok = 0;
    for (size_t i = 0; i < output_count; i++) output_names[i] = outputs[i].name;

    if (!check_status(api, api->CreateTensorWithDataAsOrtValue(
            model->memory_info, (void *)input, input_count * sizeof(float),
            shape, rank, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input_value),
            error, error_capacity)) return 0;

    if (!check_status(api, api->Run(model->session, NULL, &input_name,
                                    (const OrtValue * const *)&input_value, 1,
                                    output_names, output_count, values),
                      error, error_capacity)) goto done;

    for (size_t i = 0; i < output_count; i++) {
        if (!copy_output(api, values[i], outputs[i], error, error_capacity)) goto done;
    }
    ok = 1;

done:
    for (size_t i = 0; i < output_count; i++) {
        if (values[i]) api->ReleaseValue(values[i]);
    }
    if (input_value) api->ReleaseValue(input_value);
    return ok;
}

int note_model_run(ListeningModel *model, const float *samples, size_t sample_count,
                   float *notes, float *onsets, float *contour, char *error, size_t error_capacity) {
    if (sample_count != 43844) {
        set_error(error, error_capacity, "The note model listens to 43,844 samples at a time");
        return 0;
    }
    const int64_t shape[] = {1, (int64_t)sample_count, 1};
    // Which output is which: basic_pitch/inference.py.
    const ModelOutput outputs[] = {
        {"StatefulPartitionedCall:1", notes, 172 * 88},
        {"StatefulPartitionedCall:2", onsets, 172 * 88},
        {"StatefulPartitionedCall:0", contour, 172 * 264},
    };
    return run_model(model, "serving_default_input_2:0", samples, shape, 3, outputs, 3, error, error_capacity);
}

int beat_model_run(ListeningModel *model, const float *spectrogram, size_t frames,
                   float *beats, float *bars, char *error, size_t error_capacity) {
    const int64_t shape[] = {1, (int64_t)frames, 128};
    const ModelOutput outputs[] = {{"beat", beats, frames}, {"downbeat", bars, frames}};
    return run_model(model, "spectrogram", spectrogram, shape, 3, outputs, 2, error, error_capacity);
}

int chord_model_run(ListeningModel *model, const float *spectrogram,
                    float *votes, char *error, size_t error_capacity) {
    const int64_t shape[] = {1, 108, 144};
    const ModelOutput outputs[] = {{"logits", votes, 108 * 170}};
    return run_model(model, "features", spectrogram, shape, 3, outputs, 1, error, error_capacity);
}
