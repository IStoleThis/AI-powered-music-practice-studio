// swift-tools-version:5.9
// Builds the app's plain-Swift code (no iOS frameworks) on its own so its unit tests run with
// `swift test` on Linux or macOS: note, beat, key and score detection, the guitar synth,
// finding and splitting the separate guitars in a guitar track, and the guitar course.
// The iOS app itself is built from MusicPracticeApp/MusicPracticeApp.xcodeproj.
import PackageDescription

let package = Package(
    name: "MusicPracticeTranscription",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "Transcription", path: "MusicPracticeApp/Transcription"),
        .target(name: "Synth", path: "MusicPracticeApp/Synth"),
        .target(name: "Separation", path: "MusicPracticeApp/Separation"),
        .target(name: "Learning", path: "MusicPracticeApp/Learning"),
        .testTarget(name: "TranscriptionTests", dependencies: ["Transcription"], path: "TranscriptionTests"),
        .testTarget(name: "SynthTests", dependencies: ["Synth"], path: "SynthTests"),
        .testTarget(name: "SeparationTests", dependencies: ["Separation", "Synth"], path: "SeparationTests"),
        .testTarget(name: "LearningTests", dependencies: ["Learning"], path: "LearningTests")
    ]
)
