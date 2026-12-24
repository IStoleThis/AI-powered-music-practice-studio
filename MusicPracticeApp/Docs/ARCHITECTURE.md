# Architecture

## Product direction

Build a local-first music practice studio. The first instrument workflow is guitar, while the data model and audio pipeline remain instrument-agnostic.

## Modules

1. Library and import — Files picker adapters import user-accessible audio into app-managed project storage.
2. Audio playback — AVFoundation handles original-song decoding, playback, seeking, and playback rate. StemPlaybackEngine plays the separated tracks through one source that mixes them, with a level and mute for each (see *Playing tracks in step*).
3. Source separation — Apple's Core ML runtime runs HTDemucs v4 locally. The four-stem model returns drums, bass, other and vocals; the UI only offers stems actually produced. Model installation is on-demand and checksum-verified. A dedicated guitar stem is not assumed.
4. Transcription — isolated audio is converted into timestamped note events with confidence values. Spotify's Basic Pitch model runs through ONNX Runtime and hears the guitar track; Beat This! and ChordNet hear beats, bars and chords in the full song. Plain Swift turns that into notes, techniques, key and tuning (`Transcription/`, see GUITAR_SHEET_MUSIC.md).
5. Guitar arrangement — note events are mapped to playable string/fret positions. Multiple valid positions are ranked for beginner-friendly movement.
6. Notation — note events are quantised into bars (`ScoreBuilder`) and drawn by alphaTab in a web view as notation, tablature, or both, with a line that follows playback.
7. Practice engine — metronome, count-in, section markers, A/B looping, and speed control.
8. Performance analysis — microphone input is compared with expected pitch and onset timing; feedback includes confidence and latency.
9. Lyrics — lyrics are displayed only when supplied by the user or obtained through a licensed/authorized provider, with timestamp alignment where available.

## Playing tracks in step

Two tracks a few hundredths of a second apart sound like an echo, all the more when one still holds a little
of the other, as separated guitars do. AVAudioEngine has no way to start several players together:
`play(at:)` waits for the audio thread once for every player, and those that are told too late start late.
Measured on a Mac with a phone's audio buffer (1024 samples), six players that were to start together came in
0, 4, 28, 51, 74 and 97 ms late. So the app has one source for all tracks:

- `Audio/TrackMixer/TrackMixer.c` (C, for the real-time audio thread) mixes every track from the same place in
  the song. It holds 0.75 seconds of each track and never waits for anything.
- `Audio/TrackMixer/TrackStretcher.c` plays the mix at other speeds with Apple's time-pitch unit.
- `Audio/TrackFeeder.swift` reads the files ahead of it on a thread of its own, and brings imported tracks to
  44.1 kHz stereo.
- `Audio/StemPlaybackEngine.swift` tells them from where in the song to play, and from which moment on.

A jump lets the old place play on until the new one takes over, so a loop has no gap. The mixer compares
itself with the phone's clock in every block: it takes one sample more or less when the audio hardware runs a
little fast or slow, and leaves out what a busy phone left out. The app's guitar (`NotePlayer`) does the same,
and the line over the score goes by that clock, so all three stay together.

The time-pitch unit (`AUNewTimePitch`, the one inside `AVAudioUnitTimePitch`) has its catches, and
`TrackStretcher` knows them:

- Sound comes out of it late, by 93 ms even when it changes nothing. So at normal speed the tracks don't go
  through it, and at other speeds they start that much earlier.
- The few overlapping pieces it works with by default blur every note at slow speeds. With 32 instead of 8 a
  click stays a click down to 0.75×.
- It moves through the song by whole samples, 128 at a time when it slows the song down. Speeds in between slip
  by up to two milliseconds a second, half a second by the end of a song. So the app only uses speeds that fit,
  for its clock as well: 0.9× is 0.898×.
- It slips as well when it is asked for whatever number of samples the audio hardware wants. `TrackStretcher`
  always asks for 1,024.
- To look after the attack of a note it takes up to 1,000 samples more now and then, and everything after that is
  heard later by as much, 50 ms at half speed. `TrackStretcher` counts them and tells the mixer when each sample
  is really due.
- Above normal speed, looking after attacks makes notes 60 to 85 ms late and no crisper, so there it is off.

A new speed starts in a second stretcher while the old speed still sounds from the first, so the song goes on
without a gap. `PlaybackTests/` checks the mixer (on Linux, too) and the stretcher (on a Mac). Measured over five
minutes at every speed of the app and with every block size, the notes stay within 2 ms of the clock on average,
and within 6 ms at half speed. They do after many loops, and after the phone has left out some sound.

## Local-first constraints

- Imported audio and project metadata remain on device by default.
- Model files are optional, versioned assets installed separately from the app binary.
- Heavy model inference must be benchmarked on supported devices before claiming real-time capability.
- The iPhone 13 Pro is the initial performance target.
- Cloud processing is not part of the initial design.

## AI pipeline

Audio file -> decode/resample -> stem separation -> guitar stem -> note transcription -> note events -> string/fret optimization -> tab/notation

Keep each stage replaceable. A failed or low-confidence stage must be surfaced as uncertain rather than silently inventing notes.

## Initial implementation milestones

- M0: SwiftUI app shell, local audio import, playback, tempo control, metronome, fretboard.
- M1: persistent song library and practice projects.
- M2: benchmark and integrate a commercially compatible on-device source-separation model.
- M3: guitar transcription and confidence-aware tablature.
- M4: microphone practice evaluation and section retry.
- M5: authorized lyrics and synchronized vocal practice.
- M6: expand to bass, drums, keys, and other instruments.

## Import-source policy

The app can support local audio and future provider adapters. Streaming platforms and video sites are not assumed to permit downloading or extracting their protected audio. Each adapter must use an authorized API/export/share mechanism and respect provider terms and copyright.
