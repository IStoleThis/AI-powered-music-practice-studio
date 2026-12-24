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
   (Gaussian weights around each guitar), out-of-phase sound by side. What one guitar gets is taken
   from the others, so together they are the guitar track again (better than 80 dB).

The guitars are named by position: *Left guitar*, *Middle guitar*, *Right guitar*, or *Wide
guitar* for one heard from both sides (numbered if two share a name). The sheet music then
follows the loudest one; the picker on the sheet music card switches guitar.

In the mixer, **All guitars** stands before them: one level, mute and solo for all of them together.
That is the guitar track as it was isolated, and the most natural thing to listen to. Any one guitar
on its own went through a mask.

## Without the echo

Masks leave marks, and on a guitar played alone they sound like an echo or a hollow room. Three things
keep them down:

- **A resting guitar is silent.** A fifth of what two takes at the sides play lines up in both channels
  by chance, and used to go to the guitar in the middle: while that one rested, the others played on in
  it, 12 dB softer. Now a panned guitar only gets sound while clearly more lines up in its place than
  chance can explain, looking at the second around each moment. How much more depends on how many
  tones there are, because chance evens out over many tones and not over a few.
- **Masks follow the sound.** Each mask is averaged over five frames (0.1 seconds), louder ones counting
  more. Bins that flicker between two guitars are what sounds watery.
- **A panned guitar keeps its place.** It only gets what is in its place in both channels. The rest goes
  back to the sides.

## Measured

Signal-to-distortion ratio of each separated guitar against the guitar it should be, from the
unit tests (the app's own guitar sound playing distorted power chords, an E minor lead line, a
strummed acoustic and the demo riff, mixed the way songs place guitars):

| Mix | Found | Separation |
|---|---|---|
| Rhythm hard left, lead hard right | 2 | 39 dB, 39 dB |
| Rhythm hard left, strummed acoustic hard right (overlapping all the time) | 2 | 38 dB, 38 dB |
| Riff hard left, chords hard right | 2 | 41 dB, 38 dB |
| The same riff and chords panned to ±0.8 | 2 | 16 dB, 13 dB |
| Rhythm at −0.6, lead at +0.5 | 2 | 22 dB, 22 dB |
| Rhythm at −0.4, lead at +0.4, with reverb | 2 | 14 dB, 13 dB |
| Rhythm recorded twice (left and right), lead in the middle | 2 | 11 dB, 8 dB |
| The same with reverb | 2 | 10 dB, 7 dB |
| Rhythm left, lead at −0.3, acoustic right | 3 | 11 dB, 9 dB, 15 dB |
| Rhythm recorded twice (left and right) | 1 | – |
| One guitar in the middle; one guitar widened with a 14 ms delay | 1 | – |

A guitar track isolated from a full song is harder, because the isolation itself is not perfect. On five
made-up band songs run through the real model, the guitar in the middle comes out at 4.0 dB on average
(2.0 before the steps above) and the ones at the sides at 7.8 dB (7.4). While the middle guitar rests,
what is left of the others in it is 31 dB down instead of 12.

## Known limits

- One guitar on its own still sounds less natural than all of them together, most of all a quiet one in
  the middle of a dense song. Echo and reverb that were played or mixed into the recording stay, too.

- Guitars at the same position (two guitars both in the middle) stay together.
- A guitar recorded with two spaced microphones, or with stereo chorus, can come out as two
  guitars.
- Heavy reverb on a part recorded twice can split its two sides apart.
- A very quiet guitar (under about 8% of the guitar sound) joins the guitar it sounds most like.
- A mono guitar track has everything in one place, so there is nothing to split.

**Put the guitars back together** in the instruments menu undoes a split.
