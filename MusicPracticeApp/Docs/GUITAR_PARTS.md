# Finding each guitar

Many songs have more than one guitar. After the guitar is isolated (the six-track HTDemucs
model), the app looks for the separate guitars in that guitar track and gives each one its own
track and its own tab. Code: `MusicPracticeApp/Separation/` (plain Swift, tested on Linux by
`SeparationTests/`), run by `Audio/GuitarPartSplitService.swift`.

## Why by position, not with another AI model

The only open model that splits guitars from each other (a lead/rhythm Mel-Band RoFormer) is a
337 MB checkpoint that scores about 3.2 dB SDR, too big and too weak to run on an iPhone for
this. Mixes, though, almost always place guitars apart between the speakers: a rhythm part
recorded twice and panned hard left and right, a lead in the middle, an acoustic to one side.
The isolated guitar track is stereo and keeps that placement, so the guitars can be told apart
by where their sound comes from. That takes about a second per minute of audio.

## How it works

1. **Where is the sound?** For every short-time frequency bin (4096-sample frames, 1024 hop,
   44.1 kHz): a left-right position from the level in each channel, and whether both channels
   carry the same sound (in phase: one guitar panned somewhere) or different sounds (out of
   phase: a different take on each side, stereo effects, or two guitars overlapping). Peaks in
   an energy histogram of the in-phase positions are panned guitars; the out-of-phase sound on
   each side is a candidate of its own. About 19% of unrelated sound lines up in phase by
   chance; that share is subtracted first, so two takes on the sides don't invent a guitar in
   the middle.
2. **Which candidates are one guitar?** Each candidate's notes (energy per semitone over
   2-second stretches) and rhythm (when notes start) are compared:
   - a part recorded twice plays the same notes and rhythm on both sides → one guitar;
   - a guitar's own reverb, echo or chorus shares its notes and timing → same guitar;
   - where two different guitars on opposite sides overlap, each channel's sound turns out of
     phase; that sound goes to the guitar on its side;
   - candidates too small to stand alone (under 8% of the sound) join the one they sound most
     like, and there are at most four guitars.
3. **Split.** Soft masks cut the track into one track per guitar: in-phase sound by position
   (Gaussian weights around each guitar), out-of-phase sound by side. In every bin the masks add
   up to one, so the guitars add back up to the guitar track exactly (better than 80 dB).

The guitars are named by position: *Left guitar*, *Middle guitar*, *Right guitar*, or *Wide
guitar* for one heard from both sides (numbered if two share a name). The sheet music then
follows the loudest one; the picker on the sheet music card switches guitar.

## Measured

Signal-to-distortion ratio of each separated guitar against the guitar it should be, from the
unit tests (the app's own guitar sound playing distorted power chords, an E minor lead line, a
strummed acoustic and the demo riff, mixed the way songs place guitars):

| Mix | Found | Separation |
|---|---|---|
| Rhythm hard left, lead hard right | 2 | 29 dB, 29 dB |
| Rhythm hard left, strummed acoustic hard right (overlapping all the time) | 2 | 26 dB, 26 dB |
| Riff hard left, chords hard right | 2 | 17 dB, 14 dB |
| The same riff and chords panned to ±0.8 | 2 | 14 dB, 11 dB |
| Rhythm at −0.6, lead at +0.5 | 2 | 18 dB, 18 dB |
| Rhythm at −0.4, lead at +0.4, with reverb | 2 | 15 dB, 14 dB |
| Rhythm recorded twice (left and right), lead in the middle | 2 | 10 dB, 7 dB |
| The same with reverb | 2 | 9 dB, 6 dB |
| Rhythm left, lead at −0.3, acoustic right | 3 | 11 dB, 9 dB, 14 dB |
| Rhythm recorded twice (left and right) | 1 | – |
| One guitar in the middle; one guitar widened with a 14 ms delay | 1 | – |

## Known limits

- Guitars at the same position (two guitars both in the middle) stay together.
- A guitar recorded with two spaced microphones, or with stereo chorus, can come out as two
  guitars.
- Heavy reverb on a part recorded twice can split its two sides apart.
- A very quiet guitar (under about 8% of the guitar sound) joins the guitar it sounds most like.
- A mono guitar track has everything in one place, so there is nothing to split.

**Put the guitars back together** in the instruments menu undoes a split.
