# Lets the lab see every call of the mixer: outlet, host time, frames, and how late the run was.
import re
s = open("TrackMixer.c").read()
s = s.replace("long track_mixer_missing;", """long track_mixer_missing, track_mixer_calls;
static double lab_log[8192][5];
static double lab_late;
double track_mixer_log(int i, int k) { return lab_log[i & 8191][k]; }""", 1)
old = "    double late = frames_between(mixer, outlet, run->start, host_time) + before + outlet->ahead - (double)played;\n"
assert old in s
s = s.replace(old, old + "    lab_late = late;\n", 1)
old = "    atomic_store(&mixer->busy, false);\n    return sounds;"
assert old in s
s = s.replace(old, """    { double *l = lab_log[track_mixer_calls & 8191]; l[0] = outlet; l[1] = host_time; l[2] = frames; l[3] = lab_late; l[4] = mixer->outlets[outlet].ahead; track_mixer_calls++; lab_late = 0; }
""" + old, 1)
open("TrackMixer.c", "w").write(s)
h = open("TrackMixer.h").read()
h = h.replace("extern long track_mixer_missing;", "extern long track_mixer_missing, track_mixer_calls;\ndouble track_mixer_log(int i, int k);", 1)
open("TrackMixer.h", "w").write(h)
