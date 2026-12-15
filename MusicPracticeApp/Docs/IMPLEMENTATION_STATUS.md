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

Implemented on the separate guitar-tab feature branch:
- Convert timestamped MIDI note events into standard-tuning guitar string/fret positions.
- Prefer lower frets and smaller hand-position changes.
- Preserve unplayable notes as unresolved.

## Milestone 3 — per-stem sheet music

Implemented:
- Select an isolated vocals, guitar, bass, drums, piano, or other stem and save its own score arrangement with the song.
- Use standard treble, bass, and percussion clefs; place piano parts on a treble-and-bass grand staff.
- Set tempo, time signature, and key signature; quantize note starts to sixteenths and write standard note values, rests, ties, measures, and barlines.
- Follow playback with a score cursor and export each instrument as MusicXML 4.0.
- Write guitar and bass notation one octave above sounding pitch, using standard transposing-instrument notation.

Pitched stems currently follow one dominant note at a time, so guitar and piano chords are not fully transcribed. Drum hits use a lightweight spectral-band onset classifier. Tempo, meter, and key are user-editable rather than inferred. This is a practice draft that still needs listening review.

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
- Dedicated high-quality guitar source separation.
- Polyphonic chord transcription, playable-string tablature, and PDF export.
- Microphone scoring, note-error detection, and section retry.
- Lyrics and vocal synchronization.
- Provider-specific music imports.

The source-separation model evaluation is documented in SOURCE_SEPARATION_MODEL_EVALUATION.md. CI simulator success does not replace physical-device validation.
