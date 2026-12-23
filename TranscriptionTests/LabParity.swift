import XCTest
@testable import MusicPracticeCore

/// Temporary: runs packed songs through the pipeline and writes what comes out, to compare with the prototype.
final class LabParity: XCTestCase {
    private struct Song {
        var guitar: [Float] = [], notes: [Float] = [], onsets: [Float] = [], contour: [Float] = []
        var beats: [Float] = [], bars: [Float] = [], chords: [Float] = []
    }

    private func read(_ url: URL) throws -> Song {
        let data = try Data(contentsOf: url)
        var place = 0
        func size() -> Int {
            defer { place += 4 }
            return (0..<4).reduce(0) { $0 | Int(data[place + $1]) << (8 * $1) }
        }
        func bytes() -> [UInt8] {
            let count = size()
            defer { place += count }
            return [UInt8](data[place..<(place + count)])
        }
        func words() -> [Float] {
            let count = size()
            defer { place += 2 * count }
            return (0..<count).map { Float(Int16(bitPattern: UInt16(data[place + 2 * $0]) | UInt16(data[place + 2 * $0 + 1]) << 8)) / 8 }
        }
        var song = Song()
        song.guitar = bytes().map { byte in
            let y = Double(Int8(bitPattern: byte)) / 127
            return Float((y < 0 ? -1.0 : y > 0 ? 1.0 : 0) * (pow(256, abs(y)) - 1) / 255)
        }
        song.notes = bytes().map { Float($0) / 255 }
        song.onsets = bytes().map { Float($0) / 255 }
        song.contour = bytes().map { Float($0) / 255 }
        song.beats = words()
        song.bars = words()
        song.chords = words()
        return song
    }

    func testSongs() throws {
        guard let folder = ProcessInfo.processInfo.environment["LAB_DATA"], let out = ProcessInfo.processInfo.environment["LAB_OUT"] else { return }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for name in try FileManager.default.contentsOfDirectory(atPath: folder).sorted() where name.hasSuffix(".bin") {
            let song = try read(URL(fileURLWithPath: folder).appendingPathComponent(name)), id = String(name.dropLast(4))
            let activations = TranscriptionPipeline.Activations(notes: song.notes, onsets: song.onsets, contour: song.contour,
                                                                frameCount: song.notes.count / 88)
            let started = Date()
            let result = TranscriptionPipeline.transcribe(
                activations: activations, guitar: song.guitar, song: nil,
                beats: BeatReader.Answers(beats: song.beats, bars: song.bars), chords: ChordReader.Answers(votes: song.chords),
                sourceFileName: "guitar.wav")
            let middle = Date()
            let document = ScoreBuilder.build(result, title: "Song", songDuration: Double(song.guitar.count) / 22_050)
            let ended = Date()
            print("LAB \(id): \(result.notes.count) notes, \(document.bars.count) bars, \(document.beatsPerBar)/\(document.beatUnit) \(document.feel ?? ""), \(result.tuning.name), \(result.key.name); reading \(String(format: "%.2f", middle.timeIntervalSince(started))) s, score \(String(format: "%.3f", ended.timeIntervalSince(middle))) s, sound \(song.guitar.count / 22_050) s")
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(result).write(to: URL(fileURLWithPath: out).appendingPathComponent(id + ".json"))
            try Data(document.json.utf8).write(to: URL(fileURLWithPath: out).appendingPathComponent(id + ".doc.json"))
            if id == "s1006" {
                for (what, picture, width, step) in [("mel", BeatReader.spectrogram(song.guitar), 128, 25), ("cqt", ChordReader.spectrogram(song.guitar), 144, 7)] {
                    let rows = stride(from: 0, to: picture.count / width, by: step).map { row in Array(picture[(row * width)..<((row + 1) * width)]) }
                    try encoder.encode(rows).write(to: URL(fileURLWithPath: out).appendingPathComponent("\(id).\(what).json"))
                }
            }
        }
    }

    /// Five minutes of music, to see how the time grows.
    func testALongSong() throws {
        guard let folder = ProcessInfo.processInfo.environment["LAB_DATA"] else { return }
        let songs = try FileManager.default.contentsOfDirectory(atPath: folder).sorted().filter { $0.hasSuffix(".bin") }
            .map { try read(URL(fileURLWithPath: folder).appendingPathComponent($0)) }
        for times in [1, 3, 6] {
            var all = Song()
            for _ in 0..<times {
                for song in songs {
                    all.guitar += song.guitar; all.notes += song.notes; all.onsets += song.onsets; all.contour += song.contour
                    all.beats += song.beats; all.bars += song.bars; all.chords += song.chords
                }
            }
            var clock = Date()
            func lap() -> String { defer { clock = Date() }; return String(format: "%.2f", Date().timeIntervalSince(clock)) }
            let mel = BeatReader.spectrogram(all.guitar).count, melTime = lap()
            let cqt = ChordReader.spectrogram(all.guitar).count, cqtTime = lap()
            let activations = TranscriptionPipeline.Activations(notes: all.notes, onsets: all.onsets, contour: all.contour, frameCount: all.notes.count / 88)
            let hearing = NoteReader.Hearing(activations)
            let (read, proposals) = NoteReader.read(hearing, samples: all.guitar), readTime = lap()
            let answers = BeatReader.Answers(beats: all.beats, bars: all.bars), votes = ChordReader.Answers(votes: all.chords)
            let outline = BeatReader.outline(answers) { ChordReader.change(at: $0, votes) }, outlineTime = lap()
            let chords = ChordReader.chords(beats: outline.beats, barStarts: outline.barStarts, votes), chordTime = lap()
            let tuning = TuningFinder.find(read, chords: chords), tuningTime = lap()
            let whole = StrumShapes.complete(read, proposals: proposals, hearing: hearing, tuning: tuning.midi, chords: chords), wholeTime = lap()
            let result = TranscriptionPipeline.transcribe(activations: activations, guitar: all.guitar, song: nil, beats: answers, chords: votes, sourceFileName: "g")
            let resultTime = lap()
            let document = ScoreBuilder.build(result, title: "Long", songDuration: 300), scoreTime = lap()
            print("LAB long \(all.guitar.count / 22_050) s: \(proposals.count) proposals, \(read.count) notes, \(whole.count) whole, \(document.bars.count) bars; mel \(melTime) cqt \(cqtTime) read \(readTime) outline \(outlineTime) chords \(chordTime) tuning \(tuningTime) complete \(wholeTime) all \(resultTime) score \(scoreTime) (\(mel + cqt))")
        }
    }
}
