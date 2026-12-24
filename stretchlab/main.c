// Temporary: the stretcher with every pattern of blocks a phone may use, for minutes.
#include "TrackStretcher.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#define S 44100.0
#define TEN 441000
static float ten[TEN];
static double pluck(double t) {
    int k = (int)(t / 0.5); double inside = t - 0.5 * k; if (inside >= 0.45) return 0;
    static const double chord[5] = {82.4, 123.5, 164.8, 207.7, 246.9}, single[5] = {110, 146.8, 196, 220, 164.8}, p[7][2] = {{1, .5}, {2, .35}, {3, .25}, {4, .12}, {5, .15}, {8, .1}, {12, .06}};
    int n = k % 4 == 3 ? 5 : 1; double x = 0;
    for (int j = 0; j < n; j++) { double f = n == 5 ? chord[j] : single[k % 5], u = inside - 0.004 * j; if (u <= 0) continue; for (int h = 0; h < 7; h++) x += p[h][1] * exp(-u * 6 * sqrt(p[h][0])) * sin(2 * M_PI * f * p[h][0] * u) * fmin(1, u / 0.0015); }
    return 0.25 * x / sqrt(n);
}
typedef struct { TrackMixer *m; TrackStretcher *s; float *out; long n; double now; struct { int run; long first; } runs[8]; int count; int pattern; double lost, drift; long long fed; } Player;
static Player make(double speed, int pattern) {
    Player p = {0}; p.m = track_mixer_create(S); track_mixer_set_tracks(p.m, 1); p.s = track_stretcher_create(p.m, 1, S); if (!p.s) { printf("LAB no stretcher\n"); exit(1); }
    track_stretcher_set_speed(p.s, speed); p.out = malloc(sizeof(float) * 44100 * 330); p.now = 100; p.pattern = pattern; return p;
}
static void done(Player *p) { track_stretcher_destroy(p->s); track_mixer_destroy(p->m); free(p->out); }
static void fill(Player *p) {
    static float a[4096]; int k = 0;
    for (int i = 0; i < p->count; i++) if (track_mixer_is_in_use(p->m, p->runs[i].run)) p->runs[k++] = p->runs[i];
    p->count = k;
    for (int i = 0; i < k; i++) { int64_t from; while (track_mixer_room(p->m, p->runs[i].run, &from) >= 4096) { for (int j = 0; j < 4096; j++) a[j] = ten[(p->runs[i].first + from + j) % TEN]; track_mixer_write(p->m, p->runs[i].run, 0, from, a, a, 4096); track_mixer_commit(p->m, p->runs[i].run, from + 4096); } }
}
static void play(Player *p, double place, double moment) { int r = track_mixer_new_run(p->m); if (r < 0) { printf("LAB no run\n"); return; } p->runs[p->count].run = r; p->runs[p->count++].first = lround(place * S); fill(p); track_mixer_start(p->m, 1, r, moment); }
static int block(Player *p, long i) {
    switch (p->pattern) { case 0: return 1024; case 1: return (int)((i + 1) * 940.8) - (int)(i * 940.8); case 2: return (int)((i + 1) * 470.4) - (int)(i * 470.4); case 3: return (int)((i + 1) * 3763.2) - (int)(i * 3763.2); case 4: return 100 + rand() % 1100; default: return 256; }
}
static void render(Player *p, double seconds) {
    static float l[8192], r[8192]; long end = p->n + (long)(seconds * S); static long i;
    while (p->n < end) { int n = block(p, i++); fill(p); track_stretcher_render(p->s, l, r, n, p->now + (p->pattern == 4 ? 1e-4 * (rand() % 100) / 100 : 0)); memcpy(p->out + p->n, l, n * sizeof(float)); p->n += n; p->now += n / S * (1 + p->drift); }
}
// How late (ms) the steepest climb near `due` (seconds from the start) comes.
static double lateness(const float *out, long n, double due) {
    enum { HOP = 44, W = 428 }; long a = (long)(due * S) / HOP - 148; if (a < 0 || (a + W + 1) * HOP >= n) return NAN;
    double loud[W], smooth[W]; for (int k = 0; k < W; k++) { double s = 0; for (int i = 0; i < HOP; i++) { double x = out[(a + k) * HOP + i]; s += x * x; } loud[k] = s; }
    for (int k = 0; k < W; k++) { double s = 0; for (int j = k < 2 ? 0 : k - 2; j <= (k + 2 < W ? k + 2 : W - 1); j++) s += loud[j]; smooth[k] = sqrt(s); }
    double best = 0; int at = 0; for (int k = 8; k < W; k++) if (smooth[k] - smooth[k - 6] > best) { best = smooth[k] - smooth[k - 6]; at = k; }
    return ((a + at - 3) * HOP / S - due) * 1000;
}
static int less(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static double median(double *v, int n) { int k = 0; for (int i = 0; i < n; i++) if (!isnan(v[i])) v[k++] = v[i]; if (!k) return NAN; qsort(v, k, sizeof *v, less); return v[k / 2]; }
static double bias[20];   // of the measure itself, for each of the twenty notes
static double off(const float *out, long n, double due, int note) { return lateness(out, n, due) - bias[note % 20]; }
int main(void) {
    setbuf(stdout, NULL);
    for (int i = 0; i < TEN; i++) ten[i] = (float)pluck(i / S);
    { float *twice = malloc(sizeof(float) * TEN * 3); for (int k = 0; k < 3; k++) memcpy(twice + k * TEN, ten, sizeof ten); for (int k = 0; k < 20; k++) bias[k] = lateness(twice, 3 * TEN, 10 + 0.5 * k); free(twice); }
    printf("LAB bias of the measure:"); for (int k = 0; k < 20; k++) printf(" %.0f", bias[k]); printf("\n");
    const char *names[6] = {"1024", "940/941", "470/471", "3763/3764", "random", "256"};
    double speeds[20]; int count = 0; for (int s = 50; s <= 150; s += 5) if (s != 100) { double step = s < 100 ? 128 : 512; speeds[count++] = round(s / 100. * step) / step; }
    for (int i = 0; i < count; i++) for (int pattern = 0; pattern < 6; pattern++) {
        if (pattern != 1 && !(fabs(speeds[i] - 0.5) < 1e-9 || fabs(speeds[i] - 0.75) < 1e-9 || fabs(speeds[i] - 0.8984375) < 1e-9 || fabs(speeds[i] - 1.25) < 1e-9)) continue;
        double r = speeds[i], seconds = pattern == 1 ? 300 : 60, moment = 0.6; Player p = make(r, pattern); clock_t c = clock();
        render(&p, 0.3); play(&p, 1, 100 + moment - track_stretcher_delay(r, S)); render(&p, seconds);
        double took = (double)(clock() - c) / CLOCKS_PER_SEC, ends[7] = {3, 10, 30, 60, 120, 200, 300}, from = 0; static double v[4000]; printf("LAB %.4f, blocks of %s: notes late by", r, names[pattern]);
        for (int e = 0; e < 7 && from < seconds; e++) { int k = 0; for (int note = 2; ; note++) { double due = (0.5 * note - 1) / r; if (due >= ends[e] || due >= seconds) break; if (due >= from) v[k++] = off(p.out, p.n, moment + due, note); } double m = median(v, k); printf(" %.0f", m); int g = 0; for (int q = 0; q < k; q++) if (!isnan(v[q])) g++; printf(" (%.0f..%.0f)", g ? v[(int)(0.05 * (g - 1))] : NAN, g ? v[(int)(0.95 * (g - 1))] : NAN); from = ends[e]; }
        printf(" ms; %.1f%% of a core\n", took / seconds * 100); done(&p);
    }
    double some[6] = {0.5, 0.6015625, 0.75, 0.796875, 0.8984375, 1.25};
    for (int i = 0; i < 6; i++) {   // loops of two seconds, from the middle of a note
        double r = some[i], moment = 0.6; Player p = make(r, 1); render(&p, 0.3);
        for (int k = 0; k < 40; k++) { play(&p, 1.25, 100 + moment - track_stretcher_delay(r, S)); moment += 2 / r; while (p.now < 100 + moment - 0.08 - track_stretcher_delay(r, S) - track_stretcher_most_ahead(r, S)) render(&p, 0.02); }
        render(&p, 1); double v[80]; printf("LAB %.4f, forty loops: notes late by", r);
        for (int q = 0; q < 4; q++) { int k = 0; for (int loop = q * 10; loop < q * 10 + 10; loop++) for (int note = 0; note < 4; note++) v[k++] = off(p.out, p.n, 0.6 + 2 / r * loop + (0.25 + 0.5 * note) / r, 3 + note); double m = median(v, k); printf(" %.0f (%.0f..%.0f)", m, v[1], v[k - 2]); }
        printf(" ms\n"); done(&p);
    }
    for (int i = 0; i < 6; i++) {   // hiccups, and a sound card that runs 0.01% slow
        double r = some[i], moment = 0.6, lost = 0; Player p = make(r, 1); render(&p, 0.3); play(&p, 1, 100 + moment - track_stretcher_delay(r, S)); printf("LAB %.4f, 21 ms left out every 6 s: notes late by", r);
        for (int h = 0; h < 6; h++) { double from = p.now - 100; render(&p, 6); double v[60]; int k = 0; for (int note = 2; note < 200; note++) { double due = moment + (0.5 * note - 1) / r; if (due > from + 0.5 && due < p.now - 100 - 0.4 && k < 60) v[k++] = off(p.out, p.n, due - lost, note); } printf(" %.0f", median(v, k)); p.now += 1024 / 48000.; lost += 1024 / 48000.; }
        printf(" ms\n"); done(&p);
        p = make(r, 1); p.drift = 1e-4; render(&p, 0.3); play(&p, 1, 100 + moment - track_stretcher_delay(r, S)); render(&p, 120); double v[200]; printf("LAB %.4f, sound card 0.01%% slow: notes late by", r);
        for (int q = 0; q < 4; q++) { int k = 0; for (int note = 2; note < 400; note++) { double due = moment + (0.5 * note - 1) / r; if (due > 30 * q && due < 30 * q + 30 && k < 200) v[k++] = off(p.out, p.n, due / (1 + 1e-4), note); } printf(" %.0f", median(v, k)); }
        printf(" ms\n"); done(&p);
    }
    return 0;
}
