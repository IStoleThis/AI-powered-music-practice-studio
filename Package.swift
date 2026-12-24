// swift-tools-version:5.9
// Builds the app's plain-Swift code (no iOS frameworks) on its own so its unit tests run with
// `swift test` on Linux or macOS: note, beat, key and score detection, the guitar synth,
// finding and splitting the separate guitars in a guitar track, the mixer that keeps a song's tracks in
// step, and the guitar course.
// The iOS app itself is built from MusicPracticeApp/MusicPracticeApp.xcodeproj.
import PackageDescription

let package = Package(
    name: "MusicPracticeCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        // One module, as in the app, because the parts use each other: the course writes scores and
        // plays the synth.
        .target(
            name: "MusicPracticeCore", path: "MusicPracticeApp",
            exclude: ["App", "Assets.xcassets", "Audio", "BasicPitch", "Docs", "Guitar", "Info.plist", "Models", "MusicModels",
                      "MusicPracticeApp.xcodeproj", "ONNXRuntime-Bridging-Header.h", "Score", "ScoreWeb", "Spotify", "app"],
            sources: ["Transcription", "Synth", "Separation", "Learning"]
        ),
        .target(name: "TrackPlayback", path: "MusicPracticeApp/Audio/TrackMixer", publicHeadersPath: ".",
                linkerSettings: [.linkedLibrary("m", .when(platforms: [.linux])),
                                 .linkedFramework("AudioToolbox", .when(platforms: [.macOS, .iOS]))]),
        .testTarget(name: "TranscriptionTests", dependencies: ["MusicPracticeCore"], path: "TranscriptionTests", exclude: ["Fixtures"]),
        .testTarget(name: "SynthTests", dependencies: ["MusicPracticeCore"], path: "SynthTests"),
        .testTarget(name: "SeparationTests", dependencies: ["MusicPracticeCore"], path: "SeparationTests"),
        .testTarget(name: "LearningTests", dependencies: ["MusicPracticeCore"], path: "LearningTests"),
        .testTarget(name: "PlaybackTests", dependencies: ["TrackPlayback"], path: "PlaybackTests")
    ]
)
