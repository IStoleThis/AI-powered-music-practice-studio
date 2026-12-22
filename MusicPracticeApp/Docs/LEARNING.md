# The guitar course

The **Learn** tab teaches guitar from the first open string to fast riffs. Everything in it is
written for the app: original exercises and riffs, plus melodies that are in the public domain.
No copyrighted songs are included.

## Levels

| Level | Title | What it adds |
| --- | --- | --- |
| 1 | First sounds | Open strings, steady down-strokes, crossing strings |
| 2 | Your first frets | Pressing notes on the low strings, one finger per fret |
| 3 | First melodies | The top strings; *Mary Had a Little Lamb*, *Twinkle, Twinkle*, *Ode to Joy*, *Jingle Bells* |
| 4 | First chords | Em, Am, C, G, D, A and changing between them; *Amazing Grace* |
| 5 | Strumming | Down-up strumming, the campfire pattern, changing in time, 3/4 |
| 6 | Power chords | Two-note power chords, moving them, chugging eighth notes, the first heavy riffs |
| 7 | The pentatonic box | The minor pentatonic at the 5th fret, licks and runs |
| 8 | Blues | The boogie pattern, the twelve-bar form, the blue note, walking blues |
| 9 | Longer melodies | Arpeggios; *Greensleeves*, *Für Elise*, *Minuet in G* |
| 10 | Guitar hero | Gallops, sixteenth notes, speed licks |

A lesson opens once the one before it is played through. A player who can already play the early
lessons can **skip ahead** to any lesson from its preview; the lessons before it stay open.

## Practising a lesson

A lesson opens in the same workspace as a song: the score and tab follow along, the fretboard shows
where each note goes **with the finger to use**, and the transport repeats bars and changes speed. A
lesson adds:

- **How to play it**: short steps, a tip, and chord boxes or the notes on the neck, numbered with fingers.
- **A click with a one-bar count-in**, and a choice between *Play along* (hear the part) and
  *On your own* (only the click).
- **Done**: playing to the end, or tapping Done, asks whether you played it all the way through.
  **Keep practicing** repeats the lesson without asking again, and nothing asks while anything repeats.
  The question at the end can be turned off in the score settings.

Stars come from the speed: one at any speed, two from 0.75×, three at full speed. Stars earn points
(10 each), and finishing a level earns a 25-point bonus. It's on the honour system: the app doesn't
listen yet.

The audio is made on the iPhone the first time a lesson opens (a moment), with the same plucked-guitar
sound the app uses everywhere, and kept for the dozen most recent lessons. Lessons never appear in the
Library, and the song that was open before comes back as it was when the lesson closes.

## Daily challenge

Every day at midnight a new riff appears, made for the level you're at when you first open the Learn
tab that day; it doesn't change during the day. The first run through earns 20 points, plus 5 more for
every day your streak has already run (up to 30 extra), and better stars earn a little more.

## Riff generator

Makes a new riff on demand in one of four styles (rock, blues, folk, metal), at your level or any level
you choose. Riffs only use what that level has taught: open strings at level 1, the first frets at
level 2, the top strings at 3, chords from 4, strumming patterns from 5, power chords from 6, the
pentatonic box from 7, blues patterns at 8, melodies in G major or A minor at 9, and sixteenth notes and
gallops at 10. The same level, style and seed always make the same riff. Each new riff played through
earns 5 points.

## Writing lessons

Lessons are written in a small tab notation (`TabScript`), one token per note:

```
6:0 6:3 5:0 5:2 | 6:0h -h |     string:fret, then an optional length (w h q e s, a dot for dotted)
[6:0 5:2] {Em} {Em^}            notes together; a chord strummed down; strummed up
@5 6:5 6:8 5:5 5:7              move the hand so the index finger is at fret 5
```

Strings are numbered like guitarists say them: 1 is the thin high E, 6 the thick low E. Fingers
follow the hand position (one finger per fret), and chords use their usual fingering.

The code lives in `MusicPracticeApp/Learning/` (plain Swift) and is unit-tested on Linux by
`LearningTests/`: every lesson must parse, every bar must add up, songs must start and end on the
right notes, lessons may only use what they've taught, and 1,200 generated riffs are checked against
their level's rules.
