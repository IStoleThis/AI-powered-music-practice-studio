// swift-tools-version:5.9
// Builds the app's transcription code (plain Swift, no iOS frameworks) on its own so its unit
// tests run with `swift test` on Linux or macOS. The iOS app itself is built from
// MusicPracticeApp/MusicPracticeApp.xcodeproj.
import PackageDescription

let package = Package(
    name: "MusicPracticeTranscription",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "Transcription", path: "MusicPracticeApp/Transcription"),
        .testTarget(name: "TranscriptionTests", dependencies: ["Transcription"], path: "TranscriptionTests")
    ]
)
