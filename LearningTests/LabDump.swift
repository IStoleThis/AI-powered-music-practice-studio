import Foundation
import XCTest
@testable import MusicPracticeCore

/// Lab only: writes lessons, scores, generated riffs and rendered guitars to files.
final class LabDump: XCTestCase {
    private struct Item: Encodable {
        var id: String, level: Int, style: String, title: String, tempo: Int, beats: Int, position: Int, repeats: Int, tonic: Int, minor: Bool
        var tuning: String, tab: String, kind: String, fingers: [[Int]], midi: [[Int]], times: [Double], bars: [String]
    }

    private func item(_ lesson: Lesson, level: Int, style: String = "") throws -> Item {
        let piece = try lesson.piece()
        return Item(id: lesson.id, level: level, style: style, title: lesson.title, tempo: lesson.tempo, beats: lesson.beatsPerBar,
                    position: lesson.position, repeats: lesson.repeats, tonic: lesson.key.tonic, minor: lesson.key.isMinor,
                    tuning: lesson.tuning.name, tab: lesson.tab, kind: lesson.kind.rawValue,
                    fingers: piece.events.map { $0.notes.map { $0.finger ?? 0 } }, midi: piece.events.map { $0.notes.map(\.midi) },
                    times: piece.events.map(\.beat), bars: piece.bars.map(\.meter.name))
    }

    private func write<T: Encodable>(_ value: T, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["LAB_OUT"] else { return }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }

    func testDump() throws {
        try write(try Curriculum.units.flatMap { unit in try unit.lessons.map { try item($0, level: unit.level) } }, "lessons.json")
        var riffs: [Item] = []
        for level in RiffGenerator.levels {
            for style in RiffStyle.allCases where level > 10 || style == .math {
                for seed in UInt64(0)..<40 {
                    let riff = RiffGenerator.make(level: level, style: style, seed: seed &* 7919 &+ 13)
                    do { riffs.append(try item(riff.lesson, level: level, style: style.rawValue)) } catch { print("LAB bad riff \(level) \(style) \(seed): \(error)") }
                }
            }
        }
        try write(riffs, "riffs.json")
        try write(try ["14-2", "17-3", "22-4", "23-4", "24-4", "1-1", "9-3"].map { try LessonScore.document(for: XCTUnwrap(Curriculum.lesson(id: $0))) }, "scores.json")
    }

    /// Renders every lesson and prints how it sounds in numbers; keeps the audio of a few.
    func testRender() throws {
        guard let folder = ProcessInfo.processInfo.environment["LAB_OUT"] else { return }
        let keep = Set((ProcessInfo.processInfo.environment["LAB_WAV"] ?? "").split(separator: ",").map(String.init))
        let rate = 44_100.0
        for lesson in Curriculum.lessons {
            let timeline = LessonTimeline(lesson: lesson, piece: try lesson.piece())
            let steps = LessonPerformance.steps(for: timeline)
            let synth = GuitarSynth(sampleRate: rate, seed: DailyChallenge.stableHash(lesson.id))
            var out = [Float](repeating: 0, count: Int(timeline.duration * rate))
            var next = 0, position = 0, voices = 0
            let start = Date()
            out.withUnsafeMutableBufferPointer { buffer in
                while position < buffer.count {
                    let count = min(4410, buffer.count - position)
                    while next < steps.count && steps[next].time < Double(position + count) / rate + 0.1 {
                        synth.schedule(steps[next].command, at: max(Int64(max(steps[next].time, 0) * rate), synth.sampleTime))
                        next += 1
                    }
                    synth.render(into: buffer.baseAddress! + position, count: count)
                    voices = max(voices, synth.activeVoiceCount)
                    position += count
                }
            }
            let peak = out.reduce(Float(0)) { max($0, abs($1)) }
            let music = out[Int(timeline.time(ofBeat: 0, pass: 0) * rate)...]
            let rms = (music.reduce(Double(0)) { $0 + Double($1) * Double($1) } / Double(music.count)).squareRoot()
            print("LAB sound \(lesson.id) \(String(format: "%.1f s, peak %.3f, rms %.4f, voices %d, steps %d, made in %.2f s", timeline.duration, peak, rms, voices, steps.count, Date().timeIntervalSince(start)))")
            XCTAssertTrue(out.allSatisfy(\.isFinite), lesson.id)
            if keep.contains(lesson.id) {
                var data = Data(capacity: out.count * 2)
                for value in out { withUnsafeBytes(of: Int16(max(-1, min(1, value)) * 32767).littleEndian) { data.append(contentsOf: $0) } }
                try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(lesson.id).pcm"))
            }
        }
    }
}
