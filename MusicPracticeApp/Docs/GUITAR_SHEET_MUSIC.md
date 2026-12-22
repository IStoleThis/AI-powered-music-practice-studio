# Guitar sheet music and tab

The Practice screen's **Sheet music & tab** card finds the notes in the song's guitar track and
writes them out as standard notation, tab, or both. The score follows the song while it plays:
the notes being played light up and the page zooms in and scrolls along. Tapping a note jumps the
song there.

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
- **Size**: six zoom steps, and whether to zoom in while playing.

These settings are saved with the notes. Detecting again keeps the key, tempo and time signature you chose.

## Zooming in while playing

When the song plays, the page lays the score out again up to 1.7 times larger, and goes back to the
normal size shortly after it pauses. Lines then hold fewer bars, usually one on a phone held upright,
so the bar being played fills the width with the next one below it. How large depends on the music
and the screen: `score.js` estimates the width the busiest bar needs for its fret numbers not to
touch, and keeps at least half of the next line in view (or, on a phone on its side, the whole line
being played). When the next line can't be seen in full, the page turns to it halfway through the
last note of this one, so it can be read 0.3 to 0.8 seconds before it starts. While you scroll by
hand the page doesn't pull you back for three seconds.

## Repeating

The repeat button offers the bar you're in, bars you choose, or the whole song. To choose bars, tap
the first and the last on the score, or set them with the buttons. They stay framed on the score.
The rules are in `Transcription/PracticeRepeat.swift` and the controls in
`Score/PracticeTransport.swift`. The separated tracks need 0.08 seconds to start together after a
jump, so the app jumps back that much before the end, and the first beat arrives on time. The page
knows what repeats as well: it holds still when all of it fits on the screen, and otherwise shows
the first bar again just before the music gets there.

## Limits

- Notes are only as clean as the guitar track. Bleed from other instruments shows up as extra notes.
- Standard tuning is assumed. A capo or drop tuning gives correct pitches but not the fingering the player used.
- Rhythm is written on a sixteenth-note grid. Triplets, swing and grace notes are rounded to it.
- Fast strums may be written as chords, or split into several close notes.
- The key is a statistical estimate. Modal or chromatic songs can get the relative major or minor.
- Bends, slides, hammer-ons and other techniques are not detected.

## Checks

- `swift test` (from the repository root) runs the unit tests in `TranscriptionTests/` on Linux or macOS. CI runs them in the **Transcription tests** workflow.
- The model path was checked against Spotify's Python package on a 153-second guitar recording.
  The activations matched to within 2 × 10⁻⁷, and both decoders found the same 1,396 notes with the
  package's default settings. The app's guitar settings found 2,100 notes, 83.4 BPM and F♯ major on that
  recording, and wrote 53 bars of score.
- The **UI screenshots** workflow opens the score in the simulator in each layout, plays it, and runs a
  real detection on the demo song's guitar track.

## Credits

- [Basic Pitch](https://github.com/spotify/basic-pitch), © 2022 Spotify AB, Apache License 2.0.
- [alphaTab](https://alphatab.net), © Daniel Kuschny and contributors, Mozilla Public License 2.0.
  Its licence requires the "♪ alphaTab.net" attribution in rendered scores to stay visible. Removing,
  hiding, covering or cropping it needs permission from the alphaTab maintainers: <https://alphatab.net/docs/attribution>.
- [Bravura](https://github.com/steinbergmedia/bravura) music font, © Steinberg Media Technologies GmbH, SIL Open Font License 1.1.
