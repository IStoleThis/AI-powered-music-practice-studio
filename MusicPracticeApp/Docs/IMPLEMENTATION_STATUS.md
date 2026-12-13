# Implementation status

## Milestone 0 — starter foundation

Implemented:
- SwiftUI iOS application target.
- Local audio import from the iOS Files picker.
- App-private song storage and JSON library index.
- AVAudioPlayer playback, seeking, and 0.5x–1.5x playback-rate control.
- AVAudioEngine-based audible metronome with adjustable 30–240 BPM.
- Interactive six-string, 13-position beginner fretboard.
- Replaceable protocols for future on-device stem separation and guitar transcription.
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

Important limitation:
- Stem import/mixing is a testing and playback foundation. The app does not yet separate a full song automatically. No AI-generated stem is displayed or implied.

## Milestone 3 — guitar tablature arrangement foundation

Implemented:
- Convert timestamped MIDI note events into standard-tuning guitar string/fret positions.
- Prefer lower frets and smaller hand-position changes when selecting among valid positions.
- Preserve unplayable notes as unresolved instead of silently dropping them.
- Keep confidence filtering optional; by default, uncertain events remain visible to downstream review.

Important limitation:
- This is the note-to-fret arrangement stage only. It does not transcribe audio, create note events, or render a scrolling tablature score yet.

Not yet implemented:
- Demucs/Core ML or ExecuTorch model runtime and model-weight installation.
- Model-specific preprocessing, chunking, inference, overlap-add, and WAV export.
- Separation UI and inference progress reporting.
- Guitar audio transcription from an isolated guitar stem.
- Scrolling tablature and sheet-music renderer.
- Microphone scoring, note-error detection, and section retry.
- Lyrics and vocal synchronization.
- Provider-specific music imports.

The source-separation model evaluation plan is in SOURCE_SEPARATION_MODEL_EVALUATION.md. CI build success does not replace physical-device testing for synchronized audio behavior, model memory use, thermal behavior, and inference performance.
