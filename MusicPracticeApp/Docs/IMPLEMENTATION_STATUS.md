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

## Milestone 2 — stem playback foundation

Implemented:
- Native AVAudioEngine multi-track stem playback engine.
- Synchronized start scheduling for supplied stem files.
- Per-stem volume and mute controls.
- Pause, stop, and seek support across loaded stems.
- Only supplied stem files are exposed; missing stems are not fabricated.

Not yet implemented:
- Demucs/Core ML or ExecuTorch model runtime and model-weight installation.
- Model-specific preprocessing, chunking, inference, overlap-add, and WAV export.
- Persistent association between separated stem files and a song project.
- Separation UI and progress reporting.
- Guitar audio transcription and playable tablature generation.
- Sheet-music renderer.
- Microphone scoring, note-error detection, and section retry.
- Lyrics and vocal synchronization.
- Provider-specific music imports.

The source-separation model evaluation plan is in SOURCE_SEPARATION_MODEL_EVALUATION.md. The first build must pass in GitHub Actions before this milestone is considered verified on a simulator. Device installation, synchronized audio behavior, model memory use, and inference performance still require physical-device testing.
