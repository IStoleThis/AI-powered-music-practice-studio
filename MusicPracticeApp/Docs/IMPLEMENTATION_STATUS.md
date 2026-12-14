# Implementation status

## Milestone 0 — starter foundation

Implemented:
- SwiftUI iOS application target.
- Local audio import from the iOS Files picker.
- App-private song storage and JSON library index.
- AVAudioPlayer playback, seeking, and 0.5x–1.5x playback-rate control.
- AVAudioEngine-based audible metronome with adjustable 30–240 BPM.
- Interactive six-string, 13-position beginner fretboard.
- GitHub Actions iOS Simulator build workflow.

## Milestone 2 — stem playback and project association

Implemented:
- Native AVAudioEngine multi-track stem playback engine.
- Synchronized scheduling, pause, stop, and seek for imported stem tracks.
- Per-stem volume and mute controls.
- Import an individual authorized audio stem and label it as vocals, guitar, bass, drums, piano, or other.
- Persist stem file associations inside each song project, with backward-compatible decoding of older library files.
- The mixer displays only stem files that exist and can be opened successfully.
- Original-song playback and stem-mix playback are mutually exclusive.

## Milestone 3 — guitar tablature arrangement foundation

Implemented:
- Convert timestamped MIDI note events into standard-tuning guitar string/fret positions.
- Prefer lower frets and smaller hand-position changes.
- Keep simultaneous chord notes on separate strings where possible.
- Preserve unplayable notes as unresolved.

## Milestone 5 — guitar audio transcription and score display

In progress on the guitar-audio-transcription branch:
- Run Spotify Basic Pitch ONNX locally against the dedicated six-stem guitar WAV.
- Convert note/onset activations into timestamped polyphonic MIDI-pitch events.
- Persist the events with each song.
- Display a first-pass treble staff and synchronized guitar tablature.
- Download the small transcription model on demand; no server-side audio processing.

Known limitations:
- Basic Pitch is instrument-agnostic, not a guitar-only model.
- The first note tracker uses simple thresholds and needs tuning against real guitar stems.
- The score view does not yet fully engrave rhythmic values, rests, beams, key/time signatures, or measures.
- String/fret choices are estimates; exact fingering cannot always be inferred from pitch alone.
- First pass reads/resamples the guitar file in memory and is limited to eight minutes.

## Milestone 4 — on-device source separation integration

In progress:
- Integrate the Swift Demucs package for on-device HTDemucs v4 inference through Metal.
- Download the model weights to the app's cache on demand rather than bundling them in the app.
- Separate imported audio into the model's actual output stems and save WAV files in the local song project.
- Attach generated stems to the project and reuse the existing synchronized mixer.

Model constraints:
- The default four-stem model returns vocals, drums, bass, and other instruments. It does not produce a dedicated guitar stem.
- The experimental six-stem model is not enabled by default because published evaluations report weak guitar/piano separation.
- First-run model download is approximately 84 MB; the fine-tuned model is much larger and not selected.
- Device performance, RAM, thermal behavior, and audio quality still require testing on the iPhone 13 Pro.

Not yet implemented:
- Further guitar transcription accuracy, rhythmic quantization, and full notation engraving.
- Microphone scoring, note-error detection, and section retry.
- Lyrics and vocal synchronization.
- Provider-specific music imports.

The source-separation model evaluation is documented in SOURCE_SEPARATION_MODEL_EVALUATION.md. CI simulator success does not replace physical-device validation.
