# Guitar sheet music and tab

The Practice screen's **Sheet music & tab** card finds the notes in the song's guitar track and
writes them out as standard notation, tab, or both, with the same detail as the lessons in the Learn
tab: chord names, chord shapes, triplets and swing, bars of any length, hammer-ons and pull-offs,
slides, bends, vibrato, palm mutes, ringing notes and strumming directions. The score follows the song
while it plays: the notes being played light up and the page zooms in and scrolls along. Tapping a note
jumps the song there.

Everything runs on the iPhone. On a two-core server the three models together need about 7 seconds for a
2½-minute song (notes 2.6, beat 4.0, chords 0.7); it hasn't been timed on an iPhone yet.

## Pipeline

```
guitar track ──► mono, 22,050 Hz ──► Basic Pitch ──► proposals for notes, picture of pitch
                        │                                       │
                        └──► bands and overtones ──────────► NoteReader: which are real notes,
                                                             and how each one is played
                                                                │
full song ──► mel spectrogram ──► Beat This! ──► BeatReader: beats and bars
     │                                                          │
     └──────► constant-Q ──────► ChordNet ─────► ChordReader: chords, KeyDetector: key
                                                                │
                                              TuningFinder: how the guitar is tuned
                                              StrumShapes: the chord shape of every strum
                                                                │
                                                                ▼
                    RhythmReader (written rhythm) ──► ScoreBuilder ◄── GuitarFingering
                                                                │
                                       bars of notes and rests, string, fret and finger per note,
                                       and the audio time of every beat
                                                                │
                                                                ▼
                                     alphaTab in a web view: notation / tab / both, live cursor
```

| Stage | Code | Notes |
|---|---|---|
| Decode | `Audio/GuitarTranscriber.swift` | AVAudioConverter to mono 22,050 Hz. The song's other guitars reuse its beat and chords. |
| Models | `Audio/ONNXRuntimeBridge.c`, `BasicPitch/README.md`, `MusicModels/README.md` | Basic Pitch hears notes in the guitar track. Beat This! and ChordNet hear beats and chords in the whole song. |
| Notes | `Transcription/BasicPitchDecoder.swift`, `NoteReader.swift`, `PitchPicture.swift`, `SoundPicture.swift` | See *How notes are read*. |
| Beat and bars | `Transcription/BeatReader.swift` | One steady pulse that may drift (a Viterbi search after Krebs and Böck), then bars of 2 to 7 beats whose length only changes for good reason. Chord changes speak for a bar line. A fast pulse in groups of 5 or 7 is written in eighth notes (5/8, 7/8), one in even groups of three as dotted quarters (6/8, 12/8). |
| Chords | `Transcription/ChordReader.swift` | One chord per beat at most; it rather changes on a bar line. |
| Key | `Transcription/KeyDetector.swift` | The key in which the chords are most at home. Without chords: Krumhansl–Kessler profiles. When two keys score close together, the card says "Key (guess)". |
| Tuning | `TuningFinder` in `Transcription/StrumShapes.swift` | The lowest notes say how far down the guitar goes, the chords whether only the lowest string is lower or all of them. |
| Strums | `Transcription/StrumShapes.swift` | Strums get the frets of a chord shape: the app's chord library, its movable shapes and power chords. Strings the note model missed are filled in when the recording supports them. |
| Rhythm | `Transcription/RhythmReader.swift`, `WrittenRhythm.swift`, `StrumTidying.swift`, `EvenPulse.swift` | 24 steps to a beat. Every beat is divided the way that fits what was played there: in halves, quarters or eighths, or in three or six. Swung eighths are written even, with the swing sign. See *A rhythm that doesn't rush*. |
| Score | `Transcription/ScoreBuilder.swift` | Notes last until the next ones unless they clearly stopped early. Lengths split at bar lines with ties, and into values that keep the beats visible. |
| Fingering | `Transcription/GuitarFingering.swift` | A Viterbi search over every playable string and fret. Slurs and slides stay on one string, bends avoid open strings, and lead lines sit in one position. |
| Drawing | `ScoreWeb/score.js`, `Score/ScoreWebView.swift` | alphaTab 1.9 draws the score. The app sends it the playback clock, and alphaTab's external-media mode lights up the notes along the per-beat sync points. See *The moving line*. |
| Sound | `Learning/ScorePerformance.swift`, `Score/GuitarPartPlayer.swift` | The app's guitar plays the written notes, techniques included. |

What was found is saved next to the song as `Songs/<song id>-guitar-notes.json`, so the score opens
instantly next time. If the guitar track is replaced, the card asks to detect again. Songs whose notes
were found by an earlier version (format 1) still open the way they were; finding the notes again adds
the rest.

## How notes are read

The note model proposes too much: it hears overtones as notes, starts a ringing note again and again,
and cuts bends and vibrato into semitones. `NoteReader` therefore

1. asks a **judge** about every proposal: how strong it is, what else sounds a fifth or an octave below,
   and whether anything was struck. What isn't a note is handed to the note it carries on;
2. looks at **how each note starts**: a hammer-on or pull-off changes pitch without the attack of a pick,
   a slide glides there, and a semitone or two that only lasts a moment was a bend;
3. follows the pitch **inside** each note: up and staying (bend), back down (release), down from the
   start (pre-bend), or swinging (vibrato);
4. hears **palm mutes**: they die fast and sound dull, and they rarely come alone.

The judge, the starts and the mutes are small sets of decision trees (gradient boosting, 76 KB
together in `TrainedTrees.swift`). They were trained on what the steps above measure in recordings
whose notes are known:

- this app's own lessons and 160 made-up songs, rendered with its guitar sound and with sampled guitars;
  some were mixed with drums and bass and split again;
- two pieces of the AlpacaGuitarSet open subset ("blur of life" and "starlight", anonymous submission,
  AMIW 2026, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), rendered with Guitar Pro;
- two research collections from Academia Sinica: 42 electric guitar solos with their notes (Y.-P. Chen,
  L. Su and Y.-H. Yang, *Electric guitar playing technique detection in real-world recordings based on F0
  sequence pattern recognition*, ISMIR 2015) and clips of single techniques (L. Su, L.-F. Yu and Y.-H. Yang,
  *Sparse cepstral and phase codes for guitar playing technique classification*, ISMIR 2014). The copies
  that were used state no licence.

None of these recordings are in the app or in this repository; only the trees are.

## A rhythm that doesn't rush

A recording is never exactly on the beat, and the note model adds a few hundredths of a second. Written
down as it stands, a crowded beat easily turns into a triplet or a run of thirty-seconds, and the app's
guitar rushes through it. So `RhythmReader` reads the rhythm of the whole song at once:

- **What the song usually does counts.** How likely each division of a beat is, is learned from the song
  itself in three rounds. In a song of straight eighths a triplet needs much better evidence than in a
  shuffle.
- **A strum heard twice is one strum.** The model sometimes starts the notes of one strum a tenth of a
  second apart. Two that close, with notes that go together, become one if that makes the rhythm plainer.
  Real runs of sixteenths fall right on their places and stay. Notes the model itself doubted are left
  out where they would need an odd place in the beat.
- **The pulse is even.** Beats are found to within a few hundredths of a second, which makes the tempo
  jump by 2 to 5% from beat to beat. `EvenPulse` keeps one tempo for as long as the music does and changes
  it in one place. A real change of tempo still comes through.

While it plays, `NotePlayer` watches the clock as well: when a busy phone leaves out a stretch of sound,
the notes already lined up move up by as much. Otherwise they would all come late, and the ones after
them on time.

How sure the model was of each note is saved with the notes since this version. Songs saved before get
the steadier rhythm as well, just without that last hint; finding the notes again adds it.

## How well it works

Measured during development with the same code in Python (the Swift port gives the same scores).
No recording was tested with trees that had learned from it.

| | Result |
|---|---|
| Notes in real guitar solos (F-score) | 0.85 (the previous version: 0.55) |
| Notes in the two Guitar Pro pieces | 0.97 (0.90) |
| Notes in guitar tracks split out of a mix | 0.78: nine in ten written notes are right, and about seven in ten played notes are found |
| Chord names in made-up songs | root right 98.6%, major or minor right 97.4% |
| Written rhythm in 108 made-up songs | 97% of notes on the right place, 96% of bars right |
| Strums written twice in those songs | 5 of 5,324 (before the rhythm was read as a whole: 56) |
| Triplets and other odd divisions in two real rock songs that have none | 0 (before: 30 and 11) |
| Time signature | 4/4, 3/4 and 6/8: 99–100%; 12/8: 93%; 7/8: 86%; 5/4: 67% |
| Same string and fret as played | strummed chords and arpeggios 84%; riffs 50%; lead lines 41% |

The last row isn't all mistakes: most notes can be played in several places, and a recording doesn't
say which.

Techniques are the hardest part. How many were found, and how many were heard where there were none:

| | In 42 real solos (1,167 notes) | In 108 made-up songs, split out of the mix (10,971 notes) |
|---|---|---|
| Hammer-ons and pull-offs | 118 of 211, 56 false | 21 of 98, 31 false |
| Slides | 16 of 36, 12 false | 11 of 26, 2 false |
| Bends | 71 of 114, 45 false | 40 of 59, 24 false |
| Vibrato | 38 of 74, 37 false | 43 of 100, 31 false |
| Palm mutes | none marked in the solos | 268 of 511, 33 false |

## Settings on the score

- **Notation / Tab / Both**: which staves to show.
- **Time**: as found, bar by bar, or one time signature for the whole song.
- **Tuning**: as found, or one of the common tunings. The tab is written out again for it.
- **Key**: as found or any of the 24 keys. This changes the key signature, accidentals and chord spelling.
- **Tempo**: as found, half time or double time. This fixes the usual "tempo octave" mistake.
- **Bar lines**: move them one count earlier or later, or go back to where they were found.
- **Show**: chord names, and the signs for bends, slides and so on.
- **Size**: six zoom steps, and whether to zoom in while playing.

These settings are saved with the notes and never run the detection again. Finding the notes again
keeps what you chose.

## How to play it

Like a lesson, a song has a **How to play it** card above the score, closed until it is needed: how to
count it when it isn't plain 4/4, the chord shapes it uses most, and what the signs in its tab mean.
When the song isn't in the tuning the guitar was in last, a card says how to retune.

## The moving line

Notes on a page aren't spaced by time. Four sixteenths take twice the room of the quarter note they are
as long as, and bar lines, sharps and clefs push notes apart. alphaTab's own cursor goes straight from one
note to the next, so it lurches: it speeds up to twice its pace and more, most of all where notes are
crowded and at bar lines. The page moves a line of its own instead. Its way over a line of music is worked
out as a whole, like a string pulled tight past all the notes: as straight as it can be while it is at
most half a fret number beside each note when it sounds, with every change of speed spread over a moment.
The browser runs it as one animation, so it stays smooth while the page is busy.

In Low Power Mode, and while the phone is hot, the line takes the same way in 15 steps a second. With the
notes hidden it goes from note to note, because an even motion would give the rhythm away.

## Zooming in while playing

When the song plays, the page lays the score out again up to 1.7 times larger, and goes back to the
normal size shortly after it pauses. Lines then hold fewer bars, usually one on a phone held upright,
so the bar being played fills the width with the next one below it. How large depends on the music
and the screen: `score.js` estimates the width the busiest bar needs for its fret numbers not to
touch, and keeps at least half of the next line in view. On a phone on its side the whole line being
played has to fit; when chord names and signs make the lines tall, the music may even get a little
smaller there. When the next line can't be seen in full, the page turns to it halfway through the
last note of this one, so it can be read 0.3 to 0.8 seconds before it starts. While you scroll by
hand the page doesn't pull you back for three seconds.

## Repeating

The repeat button offers the bar you're in, bars you choose, or the whole song. To choose bars, tap
the first and the last on the score, or set them with the buttons. They stay framed on the score.
The rules are in `Transcription/PracticeRepeat.swift` and the controls in
`Score/PracticeTransport.swift`. A jump takes a moment to be heard (0.08 seconds, up to 0.2 at slow
speeds), so the app asks for it that much before the end. Until then the music plays on, and the first beat
arrives exactly where the last bar ends, for the tracks, the app's guitar and the line alike. The page knows
what repeats as well: it holds still when all of it fits on the screen, and otherwise shows
the first bar again just before the music gets there.

## Limits

- Notes are only as clean as the guitar track. Bleed from other instruments shows up as extra notes, and
  what the separation takes away can't be written down.
- Techniques are often missed, and sometimes heard where there are none (see the table). They can be
  switched off under **Show**.
- Strings, frets and fingers are a comfortable way to play what is heard, not necessarily the player's.
- A song in a low tuning that rarely uses its low string looks like standard tuning. Choose the tuning
  in the settings. A capo can't be told from chords higher up the neck.
- 5/4 and changing time signatures are the least certain. A song that never says where its bars start
  can end up a beat off; **Bar lines** moves them.
- Harmonics, tapping, dead notes and tremolo picking are written as ordinary notes.
- The key is an estimate. Modal songs can get the key with the same notes.

## Checks

- `swift test` (from the repository root) runs the unit tests in `TranscriptionTests/` on Linux or macOS.
  CI runs them in the **Transcription tests** workflow. Among them is a whole piece, from what the models
  hear to the finished score; random music in random time signatures, whose bars have to add up; and
  silence, scraps of sound and models that answer nonsense.
- The Swift code was compared with the Python version it was developed in on six songs: the same notes,
  techniques, bars, strings and frets (a few confidence values differ in the last digit). Apart from the
  models, a five-minute song takes about 1.5 seconds on a server, and 0.07 to write out again when a
  setting changes.
- The note model was checked against Spotify's Python package on a 153-second guitar recording. The
  activations matched to within 2 × 10⁻⁷.
- The moving line was checked on the scores of 114 made-up songs (5,995 notes) at phone size. When a note
  sounds, the line is about 3 px from its middle, 13 at most. 99% of the time it moves at no more than 1.4
  times its usual pace, and it never goes back. The notes light up on time in every one of them, also in
  songs whose first bar starts before the recording does.
- The **UI screenshots** workflow opens the score in the simulator in each layout, plays it, and runs the
  real detection on a piece played by the app's guitar.

## Credits

- [Basic Pitch](https://github.com/spotify/basic-pitch), © 2022 Spotify AB, Apache License 2.0.
- [Beat This!](https://github.com/CPJKU/beat_this), © 2024 Institute of Computational Perception, JKU Linz,
  MIT License; ONNX version from [beat-this-rs](https://github.com/danigb/beat-this-rs), © 2025 danigb.
- ChordNet from [ChordMini](https://github.com/ptnghia-j/ChordMini), © 2026 ChordMini contributors, MIT License.
- [alphaTab](https://alphatab.net), © Daniel Kuschny and contributors, Mozilla Public License 2.0.
  Its licence requires the "♪ alphaTab.net" attribution in rendered scores to stay visible. Removing,
  hiding, covering or cropping it needs permission from the alphaTab maintainers: <https://alphatab.net/docs/attribution>.
- [Bravura](https://github.com/steinbergmedia/bravura) music font, © Steinberg Media Technologies GmbH, SIL Open Font License 1.1.
