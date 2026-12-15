<p align="center">
  <img src="MusicPracticeApp/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Music Practice app icon">
</p>

<h1 align="center">Music Practice</h1>

<p align="center">
  Learn songs one instrument at a time. Split a song into parts with on-device AI,<br>
  slow it down, solo the part you're learning, and play along.
</p>

<p align="center">
  <a href="https://intradeus.github.io/http-protocol-redirector?r=altstore://source?url=https://github.com/IStoleThis/AI-powered-music-practice-studio/releases/latest/download/altstore-source.json"><img alt="Add to AltStore" src="https://img.shields.io/badge/Add%20to-AltStore-2678D8?style=for-the-badge&logo=apple&logoColor=white"></a>
  &nbsp;
  <a href="https://github.com/IStoleThis/AI-powered-music-practice-studio/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/IStoleThis/AI-powered-music-practice-studio?style=for-the-badge&label=Latest&color=FF7845"></a>
</p>

<p align="center">
  <img src="MusicPracticeApp/Docs/Screenshots/1-library.jpg" width="200" alt="Library">
  <img src="MusicPracticeApp/Docs/Screenshots/2-practice.jpg" width="200" alt="Practice: waveform, transport and speed">
  <img src="MusicPracticeApp/Docs/Screenshots/3-instruments.jpg" width="200" alt="Instrument mixer with mute and solo">
  <img src="MusicPracticeApp/Docs/Screenshots/4-fretboard.jpg" width="200" alt="Interactive fretboard">
  <img src="MusicPracticeApp/Docs/Screenshots/5-sheet-music.jpg" width="200" alt="Guitar sheet music and tab following the song">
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

**Split a song into instruments.** An on-device AI model separates any song you import into vocals, drums, bass and other instruments. A larger beta model can also pull out a dedicated guitar track. Nothing is uploaded; it all runs on your iPhone.

**Practice the part you're learning.**
- Play the full song or your own mix of the separated tracks
- Mute or solo any instrument and set its level
- Slow down to 0.5× or speed up to 1.5×, and the pitch stays the same
- Scrub on the song's real waveform and skip back or forward 5 seconds

**Read the guitar part.** The app listens to the guitar track and writes out what it plays as sheet music, tab, or both, with the song's key and tempo. Press play and the score follows along, lighting up the notes as they're played. Tap any note to jump there. If the detector gets the time signature, bar lines, tempo or key wrong, you can fix them on the score.

**Keep time.** A metronome with beat lights, tempo names and tap tempo.

**Learn the fretboard.** In *Explore*, tap any string and fret to see the note, which finger to use, and hear it. Turn on *Show every note* to see the whole neck.

**Play along on the neck.** In *Live*, the fretboard plays the song's guitar part: you hear the guitar track, and every note and chord lights up where you'd fret it, with the next ones marked in gold. Slow it down, or step through it one note or chord at a time.

**Find songs to learn.** Connect Spotify to browse your playlists and liked songs for ideas, then import audio you own to practice it.

## Coming next

- Sheet music for the other instruments
- Looping a section, with a restart point you choose
- Listening through the microphone to check your timing and notes
- Lyrics that scroll with the vocals

## Privacy

Songs, separated tracks, detected notes and settings stay in the app's own storage on your iPhone. The separation models are downloaded once, verified against a pinned checksum, and run locally. The note detection model is small and ships inside the app. Spotify is used only after you connect it, through Spotify's own sign-in page.

## Building from source

Every push is built by GitHub Actions on macOS, so no Mac is needed to work on the app:

- **Build IPA and publish AltStore source** archives the app for iPhone. On `main` it publishes a GitHub release with the IPA and `altstore-source.json`. On pull requests the IPA is a test artifact only.
- **Music Practice iOS Build** compiles the app for the iOS Simulator.
- **UI screenshots** runs on `ui/**` branches. It launches the app in an iPhone simulator with built-in demo songs and captures every screen.
- **Transcription tests** runs the unit tests for note, beat, key, chord and score detection on Linux. Run them yourself with `swift test` from the repository root.

With a Mac: open `MusicPracticeApp/MusicPracticeApp.xcodeproj`, select the `MusicPracticeApp` scheme and run. The app targets iOS 16 and later.

## Project structure

- `MusicPracticeApp/App/` – app entry, design system (`Theme.swift`), Library and Practice screens
- `MusicPracticeApp/Audio/` – import, playback, stem separation (Core ML and ONNX), note detection, waveform, metronome
- `MusicPracticeApp/Transcription/` – turns detected notes into beats, key, chords, bars, tab and lights on the neck (plain Swift, unit-tested by `TranscriptionTests/`)
- `MusicPracticeApp/Score/`, `MusicPracticeApp/ScoreWeb/` – the sheet music screen and the alphaTab page that draws it
- `MusicPracticeApp/BasicPitch/` – the bundled note detection model
- `MusicPracticeApp/Guitar/` – the fretboard, its live mode and the note player
- `MusicPracticeApp/Spotify/` – Spotify sign-in and discovery
- `MusicPracticeApp/Models/` – song and stem models
- `MusicPracticeApp/Docs/` – architecture notes and model evaluations
- `Scripts/make_altstore_source.py` – builds the AltStore source from the finished IPA

## Credits

- Note detection uses Spotify's [Basic Pitch](https://github.com/spotify/basic-pitch) model (Apache License 2.0).
- Scores are drawn with [alphaTab](https://alphatab.net) (Mozilla Public License 2.0) and the [Bravura](https://github.com/steinbergmedia/bravura) music font (SIL Open Font License 1.1). alphaTab's licence requires its "♪ alphaTab.net" mark to stay visible on rendered scores.

How the sheet music and the live fretboard work, and their limits: [`MusicPracticeApp/Docs/GUITAR_SHEET_MUSIC.md`](MusicPracticeApp/Docs/GUITAR_SHEET_MUSIC.md).
