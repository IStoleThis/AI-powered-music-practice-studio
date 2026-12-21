// swift-tools-version:5.9
// Builds the app's plain-Swift code (no iOS frameworks) on its own so its unit tests run with
// `swift test` on Linux or macOS: note, beat, key and score detection, and the guitar synth.
// The iOS app itself is built from MusicPracticeApp/MusicPracticeApp.xcodeproj.
import PackageDescription

let package = Package(
    name: "MusicPracticeTranscription",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "Transcription", path: "MusicPracticeApp/Transcription"),
        .target(name: "Synth", path: "MusicPracticeApp/Synth"),
        .testTarget(name: "TranscriptionTests", dependencies: ["Transcription"], path: "TranscriptionTests"),
        .testTarget(name: "SynthTests", dependencies: ["Synth"], path: "SynthTests")
    ]
)
