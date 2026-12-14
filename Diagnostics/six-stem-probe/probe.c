// Loads the six-stem model through the app's own ONNXRuntimeBridge.c, on a worker thread
// with a chosen stack size (iOS gives background threads 512 KB), and samples memory
// while ONNX Runtime works. Prints lines starting with "PROBE" for the CI summary.
//
// usage: probe MODEL WINDOWS STACK_KB THREADS [INPUT.raw OUTPUT.raw]
#define _GNU_SOURCE
#include "ONNXRuntimeBridge.h"
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define N 343980

static long status_kb(const char *key) {
    FILE *f = fopen("/proc/self/status", "r");
    char line[256];
    long value = -1;
    while (f && fgets(line, sizeof line, f)) {
        if (!strncmp(line, key, strlen(key))) sscanf(line + strlen(key), "%ld", &value);
    }
    if (f) fclose(f);
    return value;
}

static double now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

static volatile int g_done = 0;
static double g_t0;

static void *sampler(void *unused) {
    (void)unused;
    long last = -1;
    while (!g_done) {
        long second = (long)(now() - g_t0);
        if (second != last) {
            last = second;
            printf("PROBE sample t=%lds rss=%ldMB peak=%ldMB\n", second,
                   status_kb("VmRSS:") / 1024, status_kb("VmHWM:") / 1024);
            fflush(stdout);
        }
        usleep(50000);
    }
    return NULL;
}

struct job {
    const char *model;
    int windows;
    int threads;
    const char *input_path;   // optional: 2 x N float32 (left then right)
    const char *output_path;  // optional: guitar output of the first window
    int ok;
};

static void *work(void *arg) {
    struct job *job = arg;
    char error[2048] = {0};
    double start = now();
    HTD6Session *session = htd6_create_session(job->model, job->threads, error, sizeof error);
    printf("PROBE load %s in %.2fs | rss %ldMB peak %ldMB%s%s\n", session ? "ok" : "FAILED",
           now() - start, status_kb("VmRSS:") / 1024, status_kb("VmHWM:") / 1024,
           session ? "" : " | error: ", session ? "" : error);
    fflush(stdout);
    if (!session) return NULL;

    float *input = malloc(sizeof(float) * 2 * N);
    float *output = malloc(sizeof(float) * 2 * N);
    if (job->input_path) {
        FILE *file = fopen(job->input_path, "rb");
        size_t read = file ? fread(input, sizeof(float), 2 * N, file) : 0;
        if (file) fclose(file);
        if (read != 2 * N) {
            printf("PROBE could not read %s (%zu floats)\n", job->input_path, read);
            htd6_destroy_session(session);
            return NULL;
        }
    } else {
        for (int i = 0; i < N; i++) {
            float t = (float)i / 44100.0f;
            input[i] = 0.3f * sinf(2.0f * (float)M_PI * 196.0f * t);      // left
            input[N + i] = 0.3f * sinf(2.0f * (float)M_PI * 246.9f * t);  // right
        }
    }
    for (int w = 0; w < job->windows; w++) {
        memset(error, 0, sizeof error);
        start = now();
        int result = htd6_run(session, input, 2 * N, output, 2 * N, error, sizeof error);
        double energy = 0;
        for (int i = 0; i < 2 * N; i++) energy += (double)output[i] * output[i];
        printf("PROBE window %d %s in %.2fs | rss %ldMB peak %ldMB | guitar rms %.4f%s%s\n", w,
               result == 1 ? "ok" : "FAILED", now() - start, status_kb("VmRSS:") / 1024,
               status_kb("VmHWM:") / 1024, sqrt(energy / (2.0 * N)),
               result == 1 ? "" : " | error: ", result == 1 ? "" : error);
        fflush(stdout);
        if (result != 1) {
            htd6_destroy_session(session);
            return NULL;
        }
        if (w == 0 && job->output_path) {
            FILE *file = fopen(job->output_path, "wb");
            if (file) {
                fwrite(output, sizeof(float), 2 * N, file);
                fclose(file);
            }
        }
    }
    htd6_destroy_session(session);
    printf("PROBE destroyed | rss %ldMB\n", status_kb("VmRSS:") / 1024);
    free(input);
    free(output);
    job->ok = 1;
    return NULL;
}

int main(int argc, char **argv) {
    if (argc < 5) {
        fprintf(stderr, "usage: probe MODEL WINDOWS STACK_KB THREADS [INPUT.raw OUTPUT.raw]\n");
        return 2;
    }
    struct job job = {argv[1], atoi(argv[2]), atoi(argv[4]),
                      argc > 5 ? argv[5] : NULL, argc > 6 ? argv[6] : NULL, 0};
    size_t stack_kb = (size_t)atol(argv[3]);
    printf("PROBE start runtime %s | stack %zuKB | intra-op threads %d | windows %d\n",
           htd6_runtime_version(), stack_kb, job.threads, job.windows);
    fflush(stdout);

    g_t0 = now();
    pthread_t sample_thread, worker;
    pthread_create(&sample_thread, NULL, sampler, NULL);
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, stack_kb * 1024);
    if (pthread_create(&worker, &attr, work, &job) != 0) {
        printf("PROBE could not start worker thread\n");
        return 1;
    }
    pthread_join(worker, NULL);
    g_done = 1;
    pthread_join(sample_thread, NULL);
    printf("PROBE result %s | stack %zuKB | total %.1fs | peak %ldMB\n", job.ok ? "OK" : "FAILED",
           stack_kb, now() - g_t0, status_kb("VmHWM:") / 1024);
    return job.ok ? 0 : 1;
}
