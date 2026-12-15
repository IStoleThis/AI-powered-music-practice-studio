# Architecture

## Product direction

Build a local-first music practice studio. The first instrument workflow is guitar, while the data model and audio pipeline remain instrument-agnostic.

## Modules

1. Library and import — Files picker adapters import user-accessible audio into app-managed project storage.
2. Audio playback — AVFoundation handles original-song decoding, playback, seeking, and playback rate. StemPlaybackEngine uses AVAudioEngine player nodes for synchronized multi-track playback, per-stem gain/mute, and one stem on its own. `AudioLibrary.playbackPosition` is the place in the song being heard at that moment; views that follow the music note by note use it.
3. Source separation — Apple's Core ML runtime runs HTDemucs v4 locally. The four-stem model returns drums, bass, other and vocals; the UI only offers stems actually produced. Model installation is on-demand and checksum-verified. A dedicated guitar stem is not assumed.
4. Transcription — isolated audio is converted into timestamped note events with confidence values. Spotify's Basic Pitch model runs through ONNX Runtime; beats, downbeats and key come from the full song and the detected notes (`Transcription/`, see GUITAR_SHEET_MUSIC.md).
5. Guitar arrangement — note events are mapped to playable string/fret positions. Multiple valid positions are ranked for beginner-friendly movement. The Fretboard tab's Live mode plays them on the neck (`FretboardTimeline`), with chord names from `ChordTrack`.
6. Notation — note events are quantised into bars (`ScoreBuilder`) and drawn by alphaTab in a web view as notation, tablature, or both, with a cursor that follows playback.
7. Practice engine — metronome, count-in, section markers, A/B looping, and speed control.
8. Performance analysis — microphone input is compared with expected pitch and onset timing; feedback includes confidence and latency.
9. Lyrics — lyrics are displayed only when supplied by the user or obtained through a licensed/authorized provider, with timestamp alignment where available.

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
