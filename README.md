<p align="center">
  <img src="MusicPracticeApp/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Music Practice app icon">
</p>

<h1 align="center">Music Practice</h1>

<p align="center">
  Learn guitar from your very first note, then learn real songs one instrument at a time.<br>
  Split a song into parts with on-device AI, slow it down, solo the part you're learning, and play along.
</p>

<p align="center">
  <a href="https://intradeus.github.io/http-protocol-redirector?r=altstore://source?url=https://github.com/IStoleThis/AI-powered-music-practice-studio/releases/latest/download/altstore-source.json"><img alt="Add to AltStore" src="https://img.shields.io/badge/Add%20to-AltStore-2678D8?style=for-the-badge&logo=apple&logoColor=white"></a>
  &nbsp;
  <a href="https://github.com/IStoleThis/AI-powered-music-practice-studio/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/IStoleThis/AI-powered-music-practice-studio?style=for-the-badge&label=Latest&color=FF7845"></a>
</p>

<p align="center">
  <img src="MusicPracticeApp/Docs/Screenshots/0-learn.jpg" width="160" alt="Learn: your level, the next lesson and today's challenge">
  <img src="MusicPracticeApp/Docs/Screenshots/1-library.jpg" width="160" alt="Library">
  <img src="MusicPracticeApp/Docs/Screenshots/2-practice.jpg" width="160" alt="Practice: player with waveform, transport and speed">
  <img src="MusicPracticeApp/Docs/Screenshots/3-instruments.jpg" width="160" alt="Instrument mixer with each guitar on its own track">
  <img src="MusicPracticeApp/Docs/Screenshots/4-fretboard.jpg" width="160" alt="Fretboard: the chord library, and a chord on the neck">
  <img src="MusicPracticeApp/Docs/Screenshots/5-sheet-music.jpg" width="160" alt="Guitar sheet music and tab following the song">
</p>

## Install

1. On your iPhone, open this page in **Safari** and tap **Add to AltStore** above. AltStore opens and adds the Music Practice source.
2. In AltStore, open **Browse → Music Practice** and tap **Free** to install it.

Every change merged into `main` builds a new version and publishes it to the same source. Open AltStore, go to **My Apps**, pull down to refresh, and tap **Update**.

> [!IMPORTANT]
> AltStore only offers updates for apps installed **from the source's listing** (step 2). A copy installed from an `.ipa` file, by AltStore or by another sideloader, never gets update prompts. If that's how you installed it, install once from **Browse → Music Practice**. Over an AltStore-installed copy this keeps your songs, and from then on updates appear in **My Apps**.

<details>
<summary>The button didn't open AltStore?</summary>

- Make sure you opened the page in Safari. Some in-app browsers, including the GitHub app's, block links that open other apps.
- Or add the source by hand: in AltStore go to **Sources → +** and paste
  `https://github.com/IStoleThis/AI-powered-music-practice-studio/releases/latest/download/altstore-source.json`
- Or install the latest build as a file: download
  [`MusicPractice.ipa`](https://github.com/IStoleThis/AI-powered-music-practice-studio/releases/latest/download/MusicPractice.ipa)
  in Safari and share it to AltStore. A copy installed this way won't receive update prompts (see above).

AltStore signs the app with your Apple ID when it installs it. With a free Apple ID, AltStore needs to refresh the app every 7 days.
</details>

## What it does

**Learn guitar from zero, and keep going.** The Learn tab is a course of 110 lessons in 25 levels, from your first open string to chords, strumming, power chords and the blues, and on through three more tiers: **Advanced** (legato, bends, fast picking, odd time), **Master** (tapping, math rock in open tunings, sweeps, polyrhythms) and **God** (shred, 13/16, two-handed pieces, *Flight of the Bumblebee*). Each lesson is a short riff or a public-domain piece (*Ode to Joy*, *Für Elise*, *Caprice No. 24*…) that plays along with you, with a click and count-in, the tab, and a fretboard that shows which finger goes where. Play it through to earn stars (three at full speed) and open the next lesson, or skip ahead if you already know it. Each upper tier ends with a boss. There's a new **daily challenge** every day, made for your level, and a **riff generator** that writes fresh riffs in rock, blues, folk, metal or math rock using only what you've learned. More in [`Docs/LEARNING.md`](MusicPracticeApp/Docs/LEARNING.md).

**Make it harder.** Let a lesson get 5% faster every time round, have the click drop out for two bars at a time, or hide the music and play from memory. Playing a lesson faster than written or by heart earns its crown.

**Add songs.** Import audio from Files, or look songs up through your Spotify account from the Library's **+** menu.

**Split a song into instruments.** An on-device AI model separates any song you import into vocals, drums, bass and other instruments. A larger beta model can also pull out a dedicated guitar track. Nothing is uploaded; it all runs on your iPhone.

**Hear each guitar on its own.** Many songs have more than one guitar: a rhythm part recorded twice and panned left and right, a lead in the middle, an acoustic off to one side. Right after the guitar is isolated, the app looks for the separate guitars by where each one sits between the speakers and gives each its own track (*Left guitar*, *Middle guitar*, *Right guitar*, or *Wide guitar* for one that fills both sides), each with its own level, mute and solo, and its own tab. **All guitars** plays them together exactly as they were isolated, which is the most natural sound. It takes a few seconds. Guitars stacked in exactly the same spot can't be told apart this way and stay together, and **Put the guitars back together** in the instruments menu undoes it.

**Practice the part you're learning.**
- Play the original song or your own mix of the separated tracks, all exactly in step
- Mute or solo any instrument and set its level
- Slow down to 0.5× or speed up to 1.5×; the pitch stays the same and the notes stay crisp
- Scrub on the song's real waveform and skip back or forward 5 seconds

**Read the guitar part.** One tap isolates the guitar and writes out what it plays as sheet music, tab, or both, with the detail you know from the lessons: chord names and shapes, bends, slides, hammer-ons, vibrato, palm mutes and strumming directions, triplets and swing, odd time signatures, and drop tunings. A *How to play it* card explains how to count it and what the signs mean. When the song has several guitars, choose which one the tab follows. Press play and the score zooms in on the music and follows along, lighting up the notes as they're played, while a fretboard shows where to put your fingers. Tap any note to jump there, step through the song bar by bar, and repeat one bar, a few bars you tap on the score, or the whole song. Turn the phone on its side and the controls shrink to one slim row to make room for the music. For the guitar you can hear the original recording, the notes from the tab played with a realistic plucked-guitar sound, or nothing at all so you can play the part yourself. The written rhythm keeps an even pulse even where the recording is crowded, and the line over the score moves at an even pace. It's a careful guess, not the official tab: if the time signature, bar lines, tuning, tempo or key come out wrong, you can fix them on the score.

**Learn the fretboard.** Tap any string and fret to see the note, which finger to use, and hear it. Switch to *Chords* for the 100 chords every guitarist should know, from open chords and barre chords to sevenths, power chords, sus and slash chords: each with its fingering. Tap one to hear it strummed and see it on the neck, or build your own shape and see its name. Turn on *All notes* to see the whole neck.

**Keep time.** A metronome with beat lights, tempo names, presets and tap tempo.

## Coming next

- Sheet music for the other instruments
- Listening through the microphone to check your timing and notes
- Lyrics that scroll with the vocals

## Building from source

Every push is built by GitHub Actions on macOS, so no Mac is needed to work on the app:

- **Build IPA and publish AltStore source** archives the app for iPhone. On `main` it publishes a GitHub release with the IPA and `altstore-source.json`. On pull requests the IPA is a test artifact only.
- **Music Practice iOS Build** compiles the app for the iOS Simulator.
- **UI screenshots** runs on `ui/**` branches, or by hand from the Actions tab (on an Intel Mac too, when the others have a queue). It launches the app in an iPhone simulator with built-in demo songs and captures every screen.
- **Transcription tests** runs the unit tests for note, beat, key and score detection, the guitar synth, the guitar splitter, the track mixer and the guitar course on Linux. Run them yourself with `swift test -c release -Xswiftc -enable-testing` from the repository root (an optimized build, since the splitter tests process whole minutes of audio).
- **Playback tests** checks on a Mac that songs keep time at every speed, because Apple's time-pitch unit does part of that work.

With a Mac: open `MusicPracticeApp/MusicPracticeApp.xcodeproj`, select the `MusicPracticeApp` scheme and run. The app targets iOS 16 and later.

## Project structure

- `MusicPracticeApp/App/` – app entry, design system (`Theme.swift`), Learn, Library, Practice and Metronome screens
- `MusicPracticeApp/Learning/` – the guitar course: lessons, tab notation, riff generator, daily challenge and progress (plain Swift, unit-tested by `LearningTests/`)
- `MusicPracticeApp/Audio/` – import, playback, stem separation (Core ML and ONNX), note detection, lesson audio, waveform, metronome; what keeps all tracks in step, at any speed, is in `TrackMixer/` (C, unit-tested by `PlaybackTests/`)
- `MusicPracticeApp/Transcription/` – works out notes, techniques, beats, bars, chords, tuning and tab from what the models hear (plain Swift, unit-tested by `TranscriptionTests/`)
- `MusicPracticeApp/Score/`, `MusicPracticeApp/ScoreWeb/` – the sheet music screen and the alphaTab page that draws it
- `MusicPracticeApp/BasicPitch/`, `MusicPracticeApp/MusicModels/` – the bundled models that hear notes, beats and chords
- `MusicPracticeApp/Guitar/` – interactive fretboard with notes and chords
- `MusicPracticeApp/Synth/` – the plucked-guitar sound every played note uses (plain Swift, unit-tested by `SynthTests/`)
- `MusicPracticeApp/Separation/` – finds the separate guitars in a guitar track and splits it into one track per guitar (plain Swift, unit-tested by `SeparationTests/`)
- `MusicPracticeApp/Spotify/` – Spotify sign-in and discovery
- `MusicPracticeApp/Models/` – song and stem models
- `MusicPracticeApp/Docs/` – architecture notes and model evaluations
- `Scripts/make_altstore_source.py` – builds the AltStore source from the finished IPA

## Credits

- Note detection uses Spotify's [Basic Pitch](https://github.com/spotify/basic-pitch) model (Apache License 2.0). Beats come from [Beat This!](https://github.com/CPJKU/beat_this) (JKU Linz, MIT License) and chords from [ChordMini](https://github.com/ptnghia-j/ChordMini) (MIT License).
- Scores are drawn with [alphaTab](https://alphatab.net) (Mozilla Public License 2.0) and the [Bravura](https://github.com/steinbergmedia/bravura) music font (SIL Open Font License 1.1). alphaTab's licence requires its "♪ alphaTab.net" mark to stay visible on rendered scores.

How the sheet music is made, and its limits: [`MusicPracticeApp/Docs/GUITAR_SHEET_MUSIC.md`](MusicPracticeApp/Docs/GUITAR_SHEET_MUSIC.md).
