# Guitar sheet music, tab and live fretboard

The Practice screen's **Sheet music & tab** card finds the notes in the song's guitar track and
writes them out as standard notation, tab, or both. The score follows the song while it plays:
the notes being played light up and the page scrolls along. Tapping a note jumps the song there.
The same notes also play on the neck in the Fretboard tab (see [Live fretboard](#live-fretboard)).

Everything runs on the iPhone. On a desktop CPU the note model needs about 11 seconds for a
2½-minute song; it hasn't been timed on an iPhone yet.

## Pipeline

```
guitar track ──► mono, 22,050 Hz ──► Basic Pitch (ONNX Runtime) ──► note + onset activations
                                                                          │
full song ──► spectral flux (mel bands) ──┐                               ▼
                                          ├─► onset envelope ──► beats   notes (pitch, start, end, strength)
guitar onsets (from Basic Pitch) ─────────┘          │                    │
                                                     ▼                    ▼
                                    where bars start (kick, bass, chord change)   key (Krumhansl–Kessler)
                                                     │                    │
                                                     └──► ScoreBuilder ◄──┘
                                                               │
                                       bars of notes and rests, string and fret per note,
                                       and the audio time of every beat
                                                               │
                                                               ▼
                                     alphaTab in a web view: notation / tab / both, live cursor
```

| Stage | Code | Notes |
|---|---|---|
| Decode | `Audio/GuitarTranscriber.swift` | AVAudioConverter to mono 22,050 Hz. |
| Notes | `Audio/ONNXRuntimeBridge.c` (`bp_*`), `Transcription/TranscriptionPipeline.swift`, `Transcription/BasicPitchDecoder.swift` | Spotify's Basic Pitch model over 2-second windows (see `BasicPitch/README.md`). The decoder follows Basic Pitch's own note decoding, limited to the guitar's range (E2–E6) and notes at least 5 frames (58 ms) long. |
| Beat | `Transcription/OnsetEnvelope.swift`, `Transcription/BeatTracker.swift` | The full song's onsets plus the guitar's note onsets. Tempo is scored on the beat and its related note lengths, weighted towards common tempos. Beats are then placed by dynamic programming (Ellis 2007), so they follow tempo drift. |
| Bars | `BeatTracker.estimateBarOffset` | The downbeat is the beat phase with the most kick drum, low notes and chord changes. |
| Key | `Transcription/KeyDetector.swift` | Krumhansl–Kessler profiles in all 24 keys. When the best two key signatures score close together, the card says "Key (guess)". |
| Score | `Transcription/ScoreBuilder.swift` | Note starts snap to a sixteenth-note grid that bends with the tracked beats. Notes starting together become a chord. Likely overtones are dropped. Lengths split at bar lines with ties. |
| Fingering | `Transcription/GuitarFingering.swift` | A Viterbi search over every playable string and fret for each chord. It favours small hand movements, low positions and open strings, and keeps chords inside a playable span. |
| Drawing | `ScoreWeb/score.js`, `Score/ScoreWebView.swift` | alphaTab 1.9 draws the score. The app sends it the playback clock, and alphaTab's external-media mode moves the cursor along the per-beat sync points. |

The detected notes are saved next to the song as `Songs/<song id>-guitar-notes.json`, so the
score opens instantly next time. If the guitar track is replaced, the card asks to detect again.

## Settings on the score

- **Notation / Tab / Both**: which staves to show.
- **Time signature**: 2/4, 3/4 or 4/4. The detector assumes 4/4.
- **Bar lines**: move the first beat of the bar one beat earlier or later, or go back to the detected position.
- **Tempo**: as detected, half time or double time. This fixes the usual "tempo octave" mistake.
- **Key**: the detected key or any of the 24 keys. This changes the key signature and accidentals only.
- **Size**: six zoom steps.

These settings are saved with the notes. Detecting again keeps the key, tempo and time signature you chose.

## Live fretboard

The Fretboard tab has two modes. **Explore** is the note finder: tap a fret to hear it. **Live** plays
the current song's guitar part on the neck:

- Each note and chord lights up on its string and fret as it is heard. Gold rings close in on the ones that come next.
- The sound is the extracted guitar track by itself. The **Guitar** menu can switch to what the
  Practice screen plays, or turn the rings off. Leaving the tab brings the Practice choice and the mixer's
  levels and mutes back.
- The back and forward buttons move one note or chord at a time. While paused, each step plays that moment
  of the guitar recording.
- The card at the top names the chord, its frets and the chord after it.

| Part | Code | Notes |
|---|---|---|
| Notes on the neck | `Transcription/FretboardTimeline.swift` | The strings and frets of the tab, with the times that were really played instead of the written rhythm. A string sounds one note at a time, and a note is let go when the hand has to reach too far for the next one. The neck shows 12 frets and slides only when a whole passage is higher up. Single notes out of view are marked at the edge. |
| Chord names | `Transcription/ChordTrack.swift` | The pitch classes sounding in each beat are matched with major, minor and power chords. A Viterbi search keeps the name steady between beats. Beats without a clear chord get no name. |
| Sound | `Audio/StemPlaybackEngine.swift`, `NotePlayer` in `Guitar/GuitarFretboardView.swift` | Guitar only is a solo in the stem engine. Single steps are clips read from the guitar track. |
| Screen | `Guitar/LiveFretboardView.swift`, `Guitar/FretboardNeck.swift` | The lights are drawn at up to 60 frames a second from `AudioLibrary.playbackPosition`. |

`playbackPosition` is the place in the song that is being heard, so it allows for every delay after the
players: their start, the time-pitch unit (93 ms at normal speed, also while bypassed) and the speaker or
headphones as reported by iOS. In the simulator it matched the recorded output to within 0.1 ms at normal
speed, and to within 35 ms at 0.5× to 1.5×.

## Limits

- Notes are only as clean as the guitar track. Bleed from other instruments shows up as extra notes.
- Standard tuning is assumed. A capo or drop tuning gives correct pitches but not the fingering the player used.
- Rhythm is written on a sixteenth-note grid. Triplets, swing and grace notes are rounded to it.
- Fast strums may be written as chords, or split into several close notes.
- The key is a statistical estimate. Modal or chromatic songs can get the relative major or minor.
- Bends, slides, hammer-ons and other techniques are not detected.
- Chord names on the live fretboard are limited to major, minor and power chords. Sevenths and other
  extensions are shown as the plain chord underneath.
- With Bluetooth headphones the lights depend on the delay iOS reports for them. This hasn't been tested on a device.

## Checks

- `swift test` (from the repository root) runs the unit tests in `TranscriptionTests/` on Linux or macOS. CI runs them in the **Transcription tests** workflow.
- The model path was checked against Spotify's Python package on a 153-second guitar recording.
  The activations matched to within 2 × 10⁻⁷, and both decoders found the same 1,396 notes with the
  package's default settings. The app's guitar settings found 2,100 notes, 83.4 BPM and F♯ major on that
  recording, and wrote 53 bars of score.
- The **UI screenshots** workflow opens the score in the simulator in each layout, plays it, and runs a
  real detection on the demo song's guitar track. It also captures the live fretboard paused, playing and
  before there are notes.

## Credits

- [Basic Pitch](https://github.com/spotify/basic-pitch), © 2022 Spotify AB, Apache License 2.0.
- [alphaTab](https://alphatab.net), © Daniel Kuschny and contributors, Mozilla Public License 2.0.
  Its licence requires the "♪ alphaTab.net" attribution in rendered scores to stay visible. Removing,
  hiding, covering or cropping it needs permission from the alphaTab maintainers: <https://alphatab.net/docs/attribution>.
- [Bravura](https://github.com/steinbergmedia/bravura) music font, © Steinberg Media Technologies GmbH, SIL Open Font License 1.1.
