#include "InstrumentPitchAnalysis.h"
#include <Accelerate/Accelerate.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

#define MP_FFT_SIZE 8192
#define MP_MAX_HARMONICS 6
#define MP_MAX_NOTES_PER_FRAME 1

static float midi_frequency(int midi) {
    return 440.0f * powf(2.0f, ((float)midi - 69.0f) / 12.0f);
}

static float peak_near(const float *magnitudes, int bin_count, int center, int radius) {
    float peak = 0.0f;
    int first = center - radius;
    int last = center + radius;
    if (first < 1) first = 1;
    if (last >= bin_count) last = bin_count - 1;
    for (int bin = first; bin <= last; bin++) {
        if (magnitudes[bin] > peak) peak = magnitudes[bin];
    }
    return peak;
}

int mp_analyze_audio_pitches(const float *samples,
                             int sample_count,
                             float sample_rate,
                             int minimum_midi,
                             int maximum_midi,
                             float *activations,
                             int activation_capacity) {
    if (!samples || !activations || sample_count <= 0 || sample_rate <= 0.0f ||
        minimum_midi < 0 || maximum_midi > 127 || maximum_midi < minimum_midi ||
        maximum_midi - minimum_midi + 1 > MP_AUDIO_MAX_PITCH_COUNT) return -1;

    const int pitch_count = maximum_midi - minimum_midi + 1;
    const int frame_count = (sample_count + MP_AUDIO_HOP_SIZE - 1) / MP_AUDIO_HOP_SIZE + 1;
    if (activation_capacity < frame_count * pitch_count) return -2;
    memset(activations, 0, (size_t)frame_count * pitch_count * sizeof(float));

    const vDSP_Length log2_size = 13;
    FFTSetup setup = vDSP_create_fftsetup(log2_size, kFFTRadix2);
    if (!setup) return -3;

    float *window = (float *)malloc(MP_FFT_SIZE * sizeof(float));
    float *windowed = (float *)malloc(MP_FFT_SIZE * sizeof(float));
    float *real = (float *)calloc(MP_FFT_SIZE / 2, sizeof(float));
    float *imag = (float *)calloc(MP_FFT_SIZE / 2, sizeof(float));
    float *magnitudes = (float *)calloc(MP_FFT_SIZE / 2, sizeof(float));
    unsigned char *masked = (unsigned char *)calloc(MP_FFT_SIZE / 2, sizeof(unsigned char));
    if (!window || !windowed || !real || !imag || !magnitudes || !masked) {
        free(window); free(windowed); free(real); free(imag); free(magnitudes); free(masked);
        vDSP_destroy_fftsetup(setup);
        return -4;
    }

    vDSP_hann_window(window, MP_FFT_SIZE, vDSP_HANN_NORM);
    DSPSplitComplex split = { .realp = real, .imagp = imag };
    const int bin_count = MP_FFT_SIZE / 2;
    const float bin_width = sample_rate / (float)MP_FFT_SIZE;
    const int half_window = MP_FFT_SIZE / 2;

    for (int frame = 0; frame < frame_count; frame++) {
        const int center = frame * MP_AUDIO_HOP_SIZE;
        const int start = center - half_window;
        float square_sum = 0.0f;
        for (int i = 0; i < MP_FFT_SIZE; i++) {
            const int sample_index = start + i;
            const float sample = (sample_index >= 0 && sample_index < sample_count) ? samples[sample_index] : 0.0f;
            windowed[i] = sample * window[i];
            square_sum += sample * sample;
        }
        const float rms = sqrtf(square_sum / (float)MP_FFT_SIZE);
        if (rms < 0.0015f) continue;

        memset(real, 0, (MP_FFT_SIZE / 2) * sizeof(float));
        memset(imag, 0, (MP_FFT_SIZE / 2) * sizeof(float));
        vDSP_ctoz((const DSPComplex *)windowed, 2, &split, 1, MP_FFT_SIZE / 2);
        vDSP_fft_zrip(setup, &split, 1, log2_size, FFT_FORWARD);
        vDSP_zvmags(&split, 1, magnitudes, 1, bin_count);
        float frame_peak = 0.0f;
        for (int bin = 1; bin < bin_count; bin++) {
            magnitudes[bin] = sqrtf(magnitudes[bin]);
            if (magnitudes[bin] > frame_peak) frame_peak = magnitudes[bin];
        }
        if (frame_peak <= 0.0f) continue;

        memset(masked, 0, bin_count * sizeof(unsigned char));
        float frame_scores[MP_AUDIO_MAX_PITCH_COUNT];
        float frame_fundamentals[MP_AUDIO_MAX_PITCH_COUNT];
        unsigned char selected[MP_AUDIO_MAX_PITCH_COUNT] = {0};

        for (int pass = 0; pass < MP_MAX_NOTES_PER_FRAME; pass++) {
            float best_score = 0.0f;
            int best_index = -1;
            for (int note = 0; note < pitch_count; note++) {
                if (selected[note]) continue;
                const int midi = minimum_midi + note;
                const float fundamental_frequency = midi_frequency(midi);
                const int fundamental_bin = (int)lrintf(fundamental_frequency / bin_width);
                if (fundamental_bin < 1 || fundamental_bin >= bin_count || masked[fundamental_bin]) continue;

                const float fundamental = peak_near(magnitudes, bin_count, fundamental_bin, 1);
                float score = 0.0f;
                int usable_harmonics = 0;
                for (int harmonic = 1; harmonic <= MP_MAX_HARMONICS; harmonic++) {
                    const float frequency = fundamental_frequency * (float)harmonic;
                    if (frequency >= sample_rate * 0.48f) break;
                    const int bin = (int)lrintf(frequency / bin_width);
                    if (bin < 1 || bin >= bin_count || masked[bin]) continue;
                    const float weight = 1.0f / powf((float)harmonic, 0.72f);
                    score += peak_near(magnitudes, bin_count, bin, 1) * weight;
                    usable_harmonics++;
                }
                frame_scores[note] = score;
                frame_fundamentals[note] = fundamental;
                if (usable_harmonics >= 2 && fundamental > frame_peak * 0.012f && score > best_score) {
                    best_score = score;
                    best_index = note;
                }
            }
            if (best_index < 0) break;
            selected[best_index] = 1;
            const float best_fundamental = frame_fundamentals[best_index];
            const float selected_score = frame_scores[best_index];
            const float relative = selected_score > 0.0f ? selected_score / (selected_score + frame_peak * 0.45f) : 0.0f;
            float confidence = fminf(1.0f, fmaxf(0.0f, relative));
            if (best_fundamental < frame_peak * 0.035f) confidence *= 0.7f;
            activations[(size_t)frame * pitch_count + best_index] = confidence;

            const float fundamental_frequency = midi_frequency(minimum_midi + best_index);
            for (int harmonic = 1; harmonic <= MP_MAX_HARMONICS; harmonic++) {
                const float frequency = fundamental_frequency * (float)harmonic;
                if (frequency >= sample_rate * 0.48f) break;
                const int bin = (int)lrintf(frequency / bin_width);
                for (int offset = -1; offset <= 1; offset++) {
                    const int masked_bin = bin + offset;
                    if (masked_bin > 0 && masked_bin < bin_count) masked[masked_bin] = 1;
                }
            }
        }

        // Keep the dominant detected pitch for this frame.
        float strongest = 0.0f;
        for (int note = 0; note < pitch_count; note++) {
            const float value = activations[(size_t)frame * pitch_count + note];
            if (value > strongest) strongest = value;
        }
        if (strongest > 0.0f) {
            for (int note = 0; note < pitch_count; note++) {
                float *value = &activations[(size_t)frame * pitch_count + note];
                if (*value < strongest * 0.32f) *value = 0.0f;
            }
        }
    }

    free(window); free(windowed); free(real); free(imag); free(magnitudes); free(masked);
    vDSP_destroy_fftsetup(setup);
    return frame_count;
}
