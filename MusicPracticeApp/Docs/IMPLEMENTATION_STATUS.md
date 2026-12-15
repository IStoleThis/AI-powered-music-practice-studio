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
- Microphone scoring, note-error detection, and section retry.
- Lyrics and vocal synchronization.
- Provider-specific music imports.

The source-separation model evaluation is documented in SOURCE_SEPARATION_MODEL_EVALUATION.md. CI simulator success does not replace physical-device validation.

## Milestone 5 — guitar sheet music and tab

Implemented (details in GUITAR_SHEET_MUSIC.md):
- On-device note detection on the guitar track with Spotify's Basic Pitch model (bundled, 230 KB) through ONNX Runtime.
- Beat tracking on the full song, downbeat estimation, and key detection with confidence.
- Score building: sixteenth-note quantisation on the tracked beat grid, chords, rests, ties across bar lines, overtone removal.
- String and fret assignment for every note (Viterbi search over playable positions).
- Full-screen score drawn with alphaTab in notation, tab, or both, following playback with a cursor and highlighted notes. Tapping a note seeks there.
- Score settings: time signature, bar-line shift, half/double tempo, key override and size, saved with the notes.
- Unit tests for the transcription code (`swift test`, run in CI on Linux).

Not yet validated:
- Detection time, memory use and accuracy on a physical iPhone with real songs.

## Milestone 6 — live fretboard

Implemented (details in GUITAR_SHEET_MUSIC.md):
- Live mode in the Fretboard tab: the neck lights up the guitar part's notes and chords as the song plays, with rings for the next ones.
- Guitar-only playback of the extracted track, independent of the mixer's levels and mutes.
- Stepping through the part one note or chord at a time, hearing each from the recording.
- Chord names (major, minor, power) from the detected notes.
- Playback clock corrected for the start delay, the time-pitch unit and the output route. The score's cursor uses it too.

Not yet validated:
- The lights against the sound on a physical iPhone, especially over Bluetooth.
