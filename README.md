# Music Practice

A native SwiftUI iPhone app for learning songs, beginning with guitar practice. The app prioritizes on-device processing and local-first storage.

## Install with AltStore

<p align="left">
  <a href="https://intradeus.github.io/http-protocol-redirector?r=altstore://source?url=https://github.com/IStoleThis/AI-powered-music-practice-studio/releases/latest/download/altstore-source.json">
    <img alt="Add Music Practice to AltStore" src="https://img.shields.io/badge/Add%20to-AltStore-2678D8?style=for-the-badge&logo=apple&logoColor=white">
  </a>
  &nbsp;
  <a href="https://github.com/IStoleThis/AI-powered-music-practice-studio/releases/latest/download/altstore-source.json">
    <img alt="Direct AltStore source URL" src="https://img.shields.io/badge/AltStore-Source%20URL-555555?style=for-the-badge">
  </a>
</p>

**Add the source once:** tap **Add to AltStore** above on your iPhone. If the redirect does not open AltStore, copy this source URL and add it in AltStore under **Sources → +**:

`https://github.com/IStoleThis/AI-powered-music-practice-studio/releases/latest/download/altstore-source.json`

**Getting the latest build into AltStore:** every update merged into `main` automatically builds a new unsigned iPhone IPA, generates `altstore-source.json` from that exact IPA, and publishes both together as the latest GitHub release. Pull-request builds are test artifacts only; they do not publish a release. A manual **Build IPA and publish AltStore source** workflow run is also available from the Actions tab when needed.

The source URL above always points to the **latest published release**, so you do not need to change or re-add it when a newer version is published. After a release completes, open AltStore and refresh the source to see the new version.
The IPA is intentionally unsigned for distribution. AltStore signs it with your Apple ID when you install it; a free Apple ID generally requires refreshing the app every 7 days. The GitHub release and repository must remain public so AltStore can retrieve the source and IPA.

## Current app capabilities

- Import audio files through the iOS Files picker and store them locally.
- Play, pause, seek, and adjust playback speed.
- Run an adjustable audible metronome.
- Explore a beginner-friendly six-string guitar fretboard.
- Separate imported audio on-device using the Demucs Swift package and the standard four-stem model (vocals, drums, bass, and other instruments).

The standard four-stem model does not produce a dedicated guitar stem. Guitar transcription from audio, generated tablature, microphone scoring, and section looping are still under development. The app must not display fabricated AI results when a model is unavailable.

## Build locally

Open `MusicPracticeApp/MusicPracticeApp.xcodeproj` in Xcode, select the `MusicPracticeApp` scheme, choose an iPhone simulator or connected iPhone, then Build and Run.

The project targets iOS 16.0+. On-device separation downloads the model on demand and runs locally; the first model download requires an internet connection.

## Project structure

- `MusicPracticeApp/App/`: SwiftUI entry point and screens.
- `MusicPracticeApp/Audio/`: audio import, playback, stem separation, and metronome.
- `MusicPracticeApp/Guitar/`: fretboard and guitar tablature position utilities.
- `MusicPracticeApp/Models/`: song and stem domain models.
- `Docs/`: architecture and implementation roadmap.
