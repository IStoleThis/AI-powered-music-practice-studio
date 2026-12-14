# Guitar audio transcription

## Current implementation

The first guitar transcription pass uses Spotify's Basic Pitch ONNX model, downloaded on demand from the pinned upstream revision:

- Upstream: https://github.com/spotify/basic-pitch
- Revision: \`fa5997af0a8210982619003269994a1be25eddf3\`
- Model file: \`basic_pitch/saved_models/icassp_2022/nmp.onnx\` (230,444 bytes)
- License: Apache License 2.0; see [ThirdPartyLicenses/BasicPitch-LICENSE.txt](ThirdPartyLicenses/BasicPitch-LICENSE.txt).

The model is lightweight and polyphonic. It works best on one instrument at a time, so the app feeds it only the dedicated guitar WAV created by the six-stem separator—not the original mix. Model input is mono 22.05 kHz audio in two-second windows. The ONNX bridge returns note, onset and contour activations; the first Swift post-processor turns note/onset activations into timestamped MIDI-pitch events.

The app persists detected events with the song and displays a first-pass treble staff and guitar tablature. Lower-confidence notes are visibly marked for review.

## Known limitations of this first pass

- Basic Pitch is instrument-agnostic, not a guitar-only transcription network. The isolated guitar stem is the instrument-specific conditioning step.
- Note segmentation currently uses fixed activation/onset thresholds and a minimum duration. It does not yet perform musical beat quantization, key-signature inference, rest detection, or advanced rhythmic engraving.
- The staff renderer places noteheads by detected pitch and audio time; note values/beams and measure layout are not yet fully engraved.
- String/fret assignment is a playable-position estimate. Audio pitch alone cannot always identify the exact string/fret originally played.
- Transcription currently reads and resamples the selected stem in memory and limits a run to eight minutes. A streaming decoder and chunked post-processing pass should follow before longer recordings are targeted.
- Distortion, bends, slides, harmonics, tapping, alternate tunings, capo position, and dense chords need dedicated validation and later improvements.

Treat the generated score as an editable practice draft, not authoritative sheet music. The next validation gate is a short, clean guitar stem on a physical iPhone: compare note pitches and timing against the audio, then tune thresholds and notation before expanding the feature.
