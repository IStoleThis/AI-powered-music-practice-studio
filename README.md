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

**Getting the latest build into AltStore:** IPA files created by pull-request checks are test artifacts and do not automatically appear in AltStore. To publish a new installable version, open the repository's **Actions** tab, select **Build IPA and publish AltStore source**, and run the workflow on the desired branch. The workflow:

1. Builds the unsigned iPhone IPA and gives it a version/build-number filename.
2. Reads the app's bundle ID, version, build number, minimum iOS version, and file checksum from that exact IPA.
3. Generates `altstore-source.json` with a download link to that IPA.
4. Publishes both files together on a GitHub release.

The source URL above always points to the **latest published release**, so you do not need to change or re-add the source URL when a newer release is published. Open AltStore and refresh the source to see the latest version. A successful pull-request build alone does not publish a release or update the AltStore listing.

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
