import XCTest
@testable import MusicPracticeCore

/// Temporary: writes the scores of saved songs, to compare with the prototype.
final class LabParity: XCTestCase {
    private struct Length: Decodable { var duration: Double }

    func testScores() throws {
        guard let folder = ProcessInfo.processInfo.environment["LAB_DATA"], let out = ProcessInfo.processInfo.environment["LAB_OUT"] else { return }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let data = try Data(contentsOf: URL(fileURLWithPath: folder).appendingPathComponent("songs.json"))
        let songs = try JSONDecoder().decode([String: GuitarTranscription].self, from: data)
        let lengths = try JSONDecoder().decode([String: Length].self, from: data)
        var documents: [String: ScoreDocument] = [:], slowest = 0.0
        for (name, song) in songs {
            let started = Date()
            documents[name] = ScoreBuilder.build(song, title: "Song", songDuration: lengths[name]!.duration)
            slowest = max(slowest, Date().timeIntervalSince(started))
        }
        print("LAB \(songs.count) scores, slowest \(String(format: "%.3f", slowest)) s")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(documents).write(to: URL(fileURLWithPath: out).appendingPathComponent("scores.json"))

        // A long song: many of them one after the other.
        var all = songs["pop144"]!, shift = 0.0
        all.notes = []
        all.beats = []
        all.barStarts = []
        all.chords = []
        for name in songs.keys.sorted() where !name.hasSuffix("u") && shift < 300 {
            let song = songs[name]!
            let first = all.beats.count
            all.barStarts! += song.barStarts!.map { $0 + first }
            all.beats += song.beats.map { $0 + shift }
            all.notes += song.notes.map { note in
                var moved = note
                moved.start += shift
                moved.end += shift
                return moved
            }
            shift += lengths[name]!.duration
        }
        let started = Date()
        let long = ScoreBuilder.build(all, title: "Long", songDuration: shift)
        print("LAB a song of \(Int(shift)) s with \(all.notes.count) notes: \(String(format: "%.3f", Date().timeIntervalSince(started))) s, \(long.bars.count) bars")
    }
}
