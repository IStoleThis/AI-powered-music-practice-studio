import Foundation
import XCTest
@testable import MusicPracticeCore

/// Tests for finding and splitting the separate guitars in a stereo guitar track. The guitars are
/// played by the app's own guitar voice: a distorted power-chord rhythm part (recorded twice for
/// the doubled scenes, the second take a little late and a few cents sharp), a lead line that
/// comes in at bar 3, and a strummed acoustic, mixed the way songs place guitars.
final class GuitarPartSplitterTests: XCTestCase {
    typealias Stereo = (left: [Float], right: [Float])

    // MARK: - Transforms

    func testForwardTransformMatchesADirectTransform() {
        let size = 64
        let fft = StereoFFT(size: size)
        var random = SplitMix64(seed: 5)
        let left = (0..<size).map { _ in Float(random.normal()) }
        let right = (0..<size).map { _ in Float(random.normal()) }
        let ones = [Float](repeating: 1, count: size)
        let bins = size / 2 + 1
        var lr = [Float](repeating: 0, count: bins), li = lr, rr = lr, ri = lr
        fft.forward(left: left, right: right, window: ones, leftReal: &lr, leftImag: &li, rightReal: &rr, rightImag: &ri)
        for k in 0..<bins {
            var sums = (lr: 0.0, li: 0.0, rr: 0.0, ri: 0.0)
            for n in 0..<size {
                let angle = -2 * Double.pi * Double(k * n) / Double(size)
                sums.lr += Double(left[n]) * cos(angle)
                sums.li += Double(left[n]) * sin(angle)
                sums.rr += Double(right[n]) * cos(angle)
                sums.ri += Double(right[n]) * sin(angle)
            }
            XCTAssertEqual(Double(lr[k]), sums.lr, accuracy: 1e-3, "left real, bin \(k)")
            XCTAssertEqual(Double(li[k]), sums.li, accuracy: 1e-3, "left imaginary, bin \(k)")
            XCTAssertEqual(Double(rr[k]), sums.rr, accuracy: 1e-3, "right real, bin \(k)")
            XCTAssertEqual(Double(ri[k]), sums.ri, accuracy: 1e-3, "right imaginary, bin \(k)")
        }
    }

    func testInverseTransformRestoresTheFrame() {
        let size = 4096
        let fft = StereoFFT(size: size)
        var random = SplitMix64(seed: 9)
        let left = (0..<size).map { _ in Float(random.normal()) }
        let right = (0..<size).map { _ in Float(random.normal()) }
        let ones = [Float](repeating: 1, count: size)
        let bins = size / 2 + 1
        var lr = [Float](repeating: 0, count: bins), li = lr, rr = lr, ri = lr
        fft.forward(left: left, right: right, window: ones, leftReal: &lr, leftImag: &li, rightReal: &rr, rightImag: &ri)
        var backLeft = [Float](repeating: 0, count: size), backRight = backLeft
        fft.inverse(leftReal: lr, leftImag: li, rightReal: rr, rightImag: ri, left: &backLeft, right: &backRight)
        for n in 0..<size {
            XCTAssertEqual(backLeft[n], left[n], accuracy: 1e-4)
            XCTAssertEqual(backRight[n], right[n], accuracy: 1e-4)
        }
    }

    // MARK: - Finding the guitars

    func testTwoGuitarsOnOppositeSides() throws {
        let rhythm = pan(Self.rhythmA, -1), lead = pan(Self.lead, 1)
        let result = try split(mix(rhythm, lead))
        XCTAssertEqual(result.analysis.parts.map(\.title), ["Left guitar", "Right guitar"])
        try assertParts(result, match: [rhythm, lead], atLeast: [30, 30])
    }

    func testPartiallyPannedGuitars() throws {
        let rhythm = pan(Self.rhythmA, -0.6), lead = pan(Self.lead, 0.5)
        let result = try split(mix(rhythm, lead))
        XCTAssertEqual(result.analysis.parts.map(\.title), ["Left guitar", "Right guitar"])
        try assertParts(result, match: [rhythm, lead], atLeast: [20, 20])
    }

    func testDoubledRhythmWithALeadInTheMiddle() throws {
        let rhythm = mix(pan(Self.rhythmA, -1), pan(Self.rhythmB, 1)), lead = pan(Self.lead, 0)
        let result = try split(mix(rhythm, lead))
        XCTAssertEqual(result.analysis.parts.map(\.title), ["Wide guitar", "Middle guitar"])
        XCTAssertEqual(result.analysis.parts.map(\.isWide), [true, false])
        try assertParts(result, match: [rhythm, lead], atLeast: [10, 7.5])
    }

    func testTheMiddleIsQuietWhileItsGuitarRests() throws {
        // The lead only comes in at bar 3. A fifth of what two takes play lines up in both channels by
        // chance; it must not play on in the middle like an echo until then.
        let rhythm = mix(pan(Self.rhythmA, -1), pan(Self.rhythmB, 1)), lead = pan(Self.lead, 0)
        let track = mix(rhythm, lead), result = try split(track)
        XCTAssertEqual(result.analysis.parts.map(\.title), ["Wide guitar", "Middle guitar"])
        let start = try XCTUnwrap(Self.lead.firstIndex { abs($0) > 1e-4 })
        let before = Int(0.3 * Self.rate)..<(start - Int(0.8 * Self.rate))
        XCTAssertGreaterThan(before.count, Int(Self.rate))
        func cut(_ sound: Stereo) -> Stereo { (Array(sound.left[before]), Array(sound.right[before])) }
        let echo = 20 * log10(max(1e-9, Self.rms(cut(result.parts[1]).left)) / Self.rms(cut(track).left))
        print("the middle while its guitar rests: \(String(format: "%.1f", echo)) dB")
        XCTAssertLessThan(echo, -35)
        XCTAssertGreaterThan(sdr(reference: cut(track), estimate: cut(result.parts[0])), 30, "the wide guitar is left alone")
    }

    func testThreeGuitars() throws {
        let rhythm = pan(Self.rhythmA, -1), lead = pan(Self.lead, -0.3), acoustic = pan(Self.acoustic, 1)
        let result = try split(mix(rhythm, mix(lead, acoustic)))
        XCTAssertEqual(result.analysis.parts.map(\.title), ["Left guitar", "Middle guitar", "Right guitar"])
        try assertParts(result, match: [rhythm, lead, acoustic], atLeast: [9.5, 8, 13.5])
    }

    func testTwoDifferentGuitarsThatOverlap() throws {
        // Where both play at once, each channel's sound is out of phase with the other's; that
        // must not turn into a third "guitar" or a part recorded twice.
        let riff = pan(Self.riff, -1), chords = pan(Self.chords, 1)
        let result = try split(mix(riff, chords))
        XCTAssertEqual(result.analysis.parts.map(\.title), ["Left guitar", "Right guitar"])
        try assertParts(result, match: [riff, chords], atLeast: [30, 30])

        let rhythm = pan(Self.rhythmA, -1), acoustic = pan(Self.acoustic, 1)
        let strummed = try split(mix(rhythm, acoustic))
        XCTAssertEqual(strummed.analysis.parts.map(\.title), ["Left guitar", "Right guitar"])
        try assertParts(strummed, match: [rhythm, acoustic], atLeast: [30, 30])
    }

    func testTwoDifferentGuitarsPannedPartway() throws {
        let riff = pan(Self.riff, -0.8), chords = pan(Self.chords, 0.8)
        let result = try split(mix(riff, chords))
        XCTAssertEqual(result.analysis.parts.map(\.title), ["Left guitar", "Right guitar"])
        try assertParts(result, match: [riff, chords], atLeast: [15, 12])
    }

    func testGuitarsInAReverberantMix() throws {
        let rhythm = reverb(mix(pan(Self.rhythmA, -1), pan(Self.rhythmB, 1)))
        let lead = reverb(pan(Self.lead, 0))
        let result = try split(mix(rhythm, lead))
        XCTAssertEqual(result.analysis.parts.map(\.title), ["Wide guitar", "Middle guitar"])
        try assertParts(result, match: [rhythm, lead], atLeast: [8.5, 6])

        let left = reverb(pan(Self.rhythmA, -0.4)), right = reverb(pan(Self.lead, 0.4))
        let second = try split(mix(left, right))
        XCTAssertEqual(second.analysis.parts.map(\.title), ["Left guitar", "Right guitar"])
        try assertParts(second, match: [left, right], atLeast: [12.5, 12.5])
    }

    func testOnePartRecordedTwiceIsOneGuitar() throws {
        let result = try split(mix(pan(Self.rhythmA, -1), pan(Self.rhythmB, 1)))
        XCTAssertFalse(result.analysis.hasSeveralGuitars, "found \(result.analysis.parts.map(\.title))")
        XCTAssertTrue(result.parts.isEmpty, "nothing is written for a single guitar")
    }

    func testOneGuitarInTheMiddleIsOneGuitar() throws {
        let result = try split(pan(Self.acoustic, 0))
        XCTAssertEqual(result.analysis.parts.count, 1)
        XCTAssertEqual(result.analysis.parts.first?.title, "Middle guitar")
    }

    func testAWidenedGuitarIsOneGuitar() throws {
        // The same take in both channels, one 14 ms later: a common way to make a guitar wide.
        let delay = Int(0.014 * Self.rate)
        let delayed = [Float](repeating: 0, count: delay) + Self.acoustic.dropLast(delay)
        let result = try split((Self.acoustic, delayed))
        XCTAssertFalse(result.analysis.hasSeveralGuitars, "found \(result.analysis.parts.map(\.title))")
    }

    // MARK: - The split itself

    func testPartsAddUpToTheTrack() throws {
        let track = mix(pan(Self.rhythmA, -1), mix(pan(Self.lead, -0.3), pan(Self.acoustic, 1)))
        let result = try split(track)
        XCTAssertEqual(result.parts.count, 3)
        for part in result.parts {
            XCTAssertEqual(part.left.count, track.left.count)
            XCTAssertEqual(part.right.count, track.right.count)
        }
        var sum: Stereo = ([Float](repeating: 0, count: track.left.count), [Float](repeating: 0, count: track.right.count))
        for part in result.parts {
            for i in part.left.indices {
                sum.left[i] += part.left[i]
                sum.right[i] += part.right[i]
            }
        }
        XCTAssertGreaterThan(sdr(reference: track, estimate: sum), 80, "the parts add back up to the track")
    }

    func testOddLengthsAreKeptExactly() throws {
        let length = 3 * GuitarPartSplitter.hop * 40 + 517
        let rhythm = pan(Array(Self.rhythmA.prefix(length)), -1)
        let lead = pan(Array(Self.lead.prefix(length + 9 * 44_100).suffix(length)), 1)
        let track = mix(rhythm, lead)
        let analysis = try GuitarPartSplitter.analyze(open: { ArraySource(track, chunk: 333) })
        XCTAssertEqual(analysis.sampleCount, length)
        XCTAssertTrue(analysis.hasSeveralGuitars)
        var written = [Int](repeating: 0, count: analysis.parts.count)
        try GuitarPartSplitter.split(analysis, source: ArraySource(track, chunk: 1)) { part, _, _, count in
            written[part] += count
        }
        XCTAssertEqual(written, [Int](repeating: length, count: analysis.parts.count))
    }

    func testSilenceAndTinyTracksDoNotSplit() throws {
        for length in [0, 1, 100, 5000, 2 * 44_100] {
            let silent = try split(([Float](repeating: 0, count: length), [Float](repeating: 0, count: length)))
            XCTAssertTrue(silent.analysis.parts.isEmpty, "silence, \(length) samples")
            var random = SplitMix64(seed: UInt64(length + 1))
            let noise = (0..<length).map { _ in Float(0.1 * random.normal()) }
            let result = try split((noise, noise))
            XCTAssertLessThanOrEqual(result.analysis.parts.count, 1, "mono noise, \(length) samples")
        }
    }

    func testDamagedSamplesAreIgnored() throws {
        var track = mix(pan(Self.rhythmA, -1), pan(Self.lead, 1))
        for i in stride(from: 1000, to: track.left.count, by: 97_003) {
            track.left[i] = .nan
            track.right[i + 1] = .infinity
        }
        let result = try split(track)
        XCTAssertEqual(result.analysis.parts.map(\.title), ["Left guitar", "Right guitar"])
        for part in result.parts {
            XCTAssertTrue(part.left.allSatisfy(\.isFinite) && part.right.allSatisfy(\.isFinite))
        }
    }

    func testStopsWhenCancelled() {
        let track = mix(pan(Self.rhythmA, -1), pan(Self.lead, 1))
        XCTAssertThrowsError(try GuitarPartSplitter.analyze(open: { ArraySource(track) }, isCancelled: { true })) { error in
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testReportsProgress() throws {
        let track = mix(pan(Self.rhythmA, -1), pan(Self.lead, 1))
        var steps: [Double] = []
        let analysis = try GuitarPartSplitter.analyze(open: { ArraySource(track) }, expectedSamples: track.left.count,
                                                      progress: { steps.append($0) })
        XCTAssertEqual(steps.last, 1)
        XCTAssertEqual(steps, steps.sorted(), "progress only goes forward")
        var splitSteps: [Double] = []
        try GuitarPartSplitter.split(analysis, source: ArraySource(track), write: { _, _, _, _ in },
                                     progress: { splitSteps.append($0) })
        XCTAssertEqual(splitSteps.last, 1)
        XCTAssertGreaterThan(splitSteps.count, 5)
    }

    func testTitles() {
        func part(_ position: Double, wide: Bool = false) -> GuitarPartSplitter.Part {
            GuitarPartSplitter.Part(regionIndices: [], position: position, share: 0.5, isWide: wide, title: "")
        }
        XCTAssertEqual(GuitarPartSplitter.titles(for: [part(-1), part(1)]), ["Left guitar", "Right guitar"])
        XCTAssertEqual(GuitarPartSplitter.titles(for: [part(0, wide: true), part(0)]), ["Wide guitar", "Middle guitar"])
        XCTAssertEqual(GuitarPartSplitter.titles(for: [part(-0.9), part(-0.5), part(0.2)]),
                       ["Left guitar 1", "Left guitar 2", "Middle guitar"])
    }

    func testSpeed() throws {
        let track = mix(pan(Self.rhythmA, -1), mix(pan(Self.lead, -0.3), pan(Self.acoustic, 1)))
        let start = Date()
        let result = try split(track)
        let seconds = Date().timeIntervalSince(start)
        let minutes = Double(track.left.count) / Self.rate / 60
        print("Guitar split: \(result.parts.count) parts, \(String(format: "%.2f", seconds / minutes)) s per minute of audio")
        XCTAssertLessThan(seconds / minutes, 30)
    }

    // MARK: - Helpers

    private func split(_ track: Stereo) throws -> (analysis: GuitarPartSplitter.Analysis, parts: [Stereo]) {
        let analysis = try GuitarPartSplitter.analyze(open: { ArraySource(track) }, expectedSamples: track.left.count)
        var parts = [Stereo](repeating: ([], []), count: analysis.hasSeveralGuitars ? analysis.parts.count : 0)
        try GuitarPartSplitter.split(analysis, source: ArraySource(track)) { index, left, right, count in
            parts[index].left.append(contentsOf: UnsafeBufferPointer(start: left, count: count))
            parts[index].right.append(contentsOf: UnsafeBufferPointer(start: right, count: count))
        }
        return (analysis, parts)
    }

    /// Each part is closest to the reference at the same index, by at least the given SDR (dB).
    private func assertParts(_ result: (analysis: GuitarPartSplitter.Analysis, parts: [Stereo]), match references: [Stereo],
                             atLeast minimums: [Double], file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(result.parts.count, references.count, "parts", file: file, line: line)
        guard result.parts.count == references.count else { return }
        for (index, part) in result.parts.enumerated() {
            let scores = references.map { sdr(reference: $0, estimate: part) }
            let best = scores.indices.max { scores[$0] < scores[$1] }!
            XCTAssertEqual(best, index, "part \(index) sounds most like reference \(best), scores \(scores)", file: file, line: line)
            XCTAssertGreaterThanOrEqual(scores[index], minimums[index],
                                        "part \(index) (\(result.analysis.parts[index].title)) separation", file: file, line: line)
            print("part \(index) \(result.analysis.parts[index].title): \(String(format: "%.1f", scores[index])) dB")
        }
    }

    private func sdr(reference: Stereo, estimate: Stereo) -> Double {
        var signal = 0.0, error = 0.0
        for i in reference.left.indices {
            let dl = Double(reference.left[i]) - Double(estimate.left[i])
            let dr = Double(reference.right[i]) - Double(estimate.right[i])
            signal += Double(reference.left[i]) * Double(reference.left[i]) + Double(reference.right[i]) * Double(reference.right[i])
            error += dl * dl + dr * dr
        }
        return 10 * log10(signal / max(error, 1e-30))
    }

    private func pan(_ mono: [Float], _ position: Double) -> Stereo {
        let angle = (position + 1) * Double.pi / 4
        let left = Float(cos(angle)), right = Float(sin(angle))
        return (mono.map { $0 * left }, mono.map { $0 * right })
    }

    private func mix(_ a: Stereo, _ b: Stereo) -> Stereo {
        (zip(a.left, b.left).map { $0 + $1 }, zip(a.right, b.right).map { $0 + $1 })
    }

    /// A small room for each channel (feedback delay network), mixed in at 30% of the level.
    private func reverb(_ dry: Stereo) -> Stereo {
        let wetLeft = Self.feedbackReverb(dry.left, delays: [29.7, 37.1, 41.1, 43.7, 47.9, 53.3, 59.9, 67.7])
        let wetRight = Self.feedbackReverb(dry.right, delays: [31.3, 34.9, 39.7, 45.1, 50.3, 55.7, 61.3, 71.9])
        func add(_ dry: [Float], _ wet: [Float]) -> [Float] {
            let gain = Float(0.3 * Self.rms(dry) / max(Self.rms(wet), 1e-12))
            return zip(dry, wet).map { $0 + gain * $1 }
        }
        return (add(dry.left, wetLeft), add(dry.right, wetRight))
    }

    // MARK: - Test material

    static let rate = GuitarPartSplitter.sampleRate
    static let beat = 0.6
    static let bars = 8
    static let length = Int((Double(bars * 4) * beat + 2) * rate)

    static let rhythmA = normalized(distort(render(powerChords(jitter: 0, seed: 11), seed: 11)))
    static let rhythmB = detune(normalized(distort(render(powerChords(jitter: 0.008, seed: 23), seed: 23))), cents: 4)
        .map { $0 * 0.9 }
    static let lead = normalized(render(leadLine(), seed: 37))
    static let acoustic = normalized(render(strums(), seed: 53))
    /// The app's demo riff (single notes and power chords) and higher chords strummed every two
    /// beats, a second guitar that overlaps it most of the time.
    static let riff = normalized(render(demoRiff(), seed: 3))
    static let chords = normalized(render(halfNoteChords(), seed: 5)).map { $0 * 0.7 }

    struct Note {
        var start: Double
        var duration: Double
        var midi: Int
        var string: Int?
        var velocity: Float
    }

    static func render(_ notes: [Note], seed: UInt64) -> [Float] {
        let synth = GuitarSynth(sampleRate: rate, seed: seed)
        for (index, note) in notes.enumerated() {
            synth.schedule(.pluck(id: index + 1, midi: note.midi, string: note.string, velocity: note.velocity),
                           at: Int64(note.start * rate))
            synth.schedule(.release(id: index + 1), at: Int64((note.start + note.duration) * rate))
        }
        var output = [Float](repeating: 0, count: length)
        output.withUnsafeMutableBufferPointer { buffer in
            synth.render(into: buffer.baseAddress!, count: buffer.count)
        }
        return output
    }

    /// Eighth-note power chords: E5 E5 G5 A5, one per bar.
    static func powerChords(jitter: Double, seed: UInt64) -> [Note] {
        var random = SplitMix64(seed: seed)
        let shapes = [[40, 47, 52], [40, 47, 52], [43, 50, 55], [45, 52, 57]]
        var notes: [Note] = []
        for bar in 0..<bars {
            let chord = shapes[bar % 4]
            for eighth in 0..<8 {
                let time = (Double(bar * 4) + Double(eighth) * 0.5) * beat + jitter * random.normal()
                let velocity = Float(0.8 + 0.04 * random.normal())
                for (index, midi) in chord.enumerated() {
                    notes.append(Note(start: max(0, time + Double(index) * 0.004), duration: 0.5 * beat * 0.85,
                                      midi: midi, string: index, velocity: velocity))
                }
            }
        }
        return notes
    }

    /// An E minor pentatonic line from bar 3.
    static func leadLine() -> [Note] {
        let phrase: [(Int, Double)] = [(76, 1), (74, 0.5), (71, 0.5), (69, 1), (67, 0.5), (69, 0.5),
                                       (71, 2), (74, 0.5), (76, 0.5), (79, 1), (76, 0.5), (74, 0.5), (71, 1), (69, 1),
                                       (67, 0.25), (69, 0.25), (71, 0.25), (74, 0.25), (76, 2)]
        var notes: [Note] = []
        var time = 2 * 4 * beat
        let end = Double(bars * 4) * beat
        playing: while time < end - 1 {
            for (midi, beats) in phrase {
                if time >= end - 0.5 { break playing }
                notes.append(Note(start: time, duration: beats * beat * 0.95, midi: midi,
                                  string: midi < 71 ? 4 : 5, velocity: 0.85))
                time += beats * beat
            }
        }
        return notes
    }

    /// E minor riffs at 96 BPM: two bass-string riffs, power chords and a fast lick.
    static func demoRiff() -> [Note] {
        let beat = 0.625, start = 0.5
        var notes: [Note] = []
        func add(_ pitches: [Int], at position: Double, beats length: Double, velocity: Float = 0.75) {
            for pitch in pitches {
                notes.append(Note(start: start + position * beat, duration: length * beat * 0.92, midi: pitch,
                                  string: nil, velocity: velocity))
            }
        }
        let riffA = [40, 40, 43, 40, 45, 40, 47, 45], riffB = [40, 40, 43, 40, 50, 47, 45, 43]
        let lick = [64, 62, 59, 57, 59, 57, 55, 52]
        for bar in 0..<9 {
            let first = Double(bar * 4)
            switch bar % 4 {
            case 0: for (index, pitch) in riffA.enumerated() { add([pitch], at: first + Double(index) * 0.5, beats: 0.5) }
            case 1: for (index, pitch) in riffB.enumerated() { add([pitch], at: first + Double(index) * 0.5, beats: 0.5) }
            case 2:
                add([40, 47, 52], at: first, beats: 2, velocity: 0.85)
                add([43, 50, 55], at: first + 2, beats: 1, velocity: 0.8)
                add([45, 52, 57], at: first + 3, beats: 1, velocity: 0.8)
            default:
                for (index, pitch) in lick.enumerated() { add([pitch], at: first + Double(index) * 0.25, beats: 0.25) }
                add([55], at: first + 2, beats: 1)
                add([52], at: first + 3, beats: 1)
            }
        }
        return notes
    }

    /// Em Em G A, strummed every two beats in a higher register.
    static func halfNoteChords() -> [Note] {
        let beat = 0.625, start = 0.5
        let shapes = [[52, 55, 59, 64], [52, 55, 59, 64], [55, 59, 62, 67], [57, 61, 64, 69]]
        var notes: [Note] = []
        for bar in 0..<9 {
            for half in 0..<2 {
                let time = start + Double(bar * 4 + half * 2) * beat
                for (index, midi) in shapes[bar % 4].enumerated() {
                    notes.append(Note(start: time + Double(index) * 0.012, duration: 2 * beat * 0.95, midi: midi,
                                      string: nil, velocity: 0.6))
                }
            }
        }
        return notes
    }

    /// Open chords strummed on every beat: Em C G D.
    static func strums() -> [Note] {
        let chords = [[40, 47, 52, 55, 59, 64], [48, 52, 55, 60, 64], [43, 47, 50, 55, 59, 67], [50, 57, 62, 66]]
        var notes: [Note] = []
        for bar in 0..<bars {
            let chord = chords[bar % 4]
            for beatIndex in 0..<4 {
                let time = Double(bar * 4 + beatIndex) * beat
                for (index, midi) in chord.enumerated() {
                    notes.append(Note(start: time + Double(index) * 0.015, duration: beat * 0.95, midi: midi,
                                      string: 6 - chord.count + index, velocity: 0.7))
                }
            }
        }
        return notes
    }

    /// Overdrive (soft clipping) and a speaker cabinet's roll-off above 5 kHz.
    static func distort(_ x: [Float]) -> [Float] {
        let peak = Double(x.map { abs($0) }.max() ?? 1)
        let w0 = 2 * Double.pi * 5000 / rate
        let alpha = sin(w0) / (2 * 0.5.squareRoot())
        let a0 = 1 + alpha
        let b0 = (1 - cos(w0)) / 2 / a0, b1 = (1 - cos(w0)) / a0, b2 = b0
        let a1 = -2 * cos(w0) / a0, a2 = (1 - alpha) / a0
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        return x.map { sample in
            let clipped = tanh(4 * Double(sample) / max(peak, 1e-9)) / tanh(4)
            let y = b0 * clipped + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = clipped
            y2 = y1
            y1 = y
            return Float(0.3 * y)
        }
    }

    /// Plays `x` a few cents sharp (read slightly faster), like a second take tuned differently.
    static func detune(_ x: [Float], cents: Double) -> [Float] {
        let ratio = pow(2, cents / 1200)
        return x.indices.map { i in
            let position = Double(i) * ratio
            let index = Int(position)
            guard index < x.count - 1 else { return x[x.count - 1] }
            let fraction = Float(position - Double(index))
            return x[index] + (x[index + 1] - x[index]) * fraction
        }
    }

    static func normalized(_ x: [Float]) -> [Float] {
        let gain = Float(0.1 / max(rms(x), 1e-12))
        return x.map { $0 * gain }
    }

    static func rms(_ x: [Float]) -> Double {
        (x.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(x.count, 1))).squareRoot()
    }

    static func feedbackReverb(_ input: [Float], delays: [Double], decay: Double = 1.3) -> [Float] {
        let lengths = delays.map { Int($0 * rate / 1000) }
        let gains = lengths.map { pow(10, -3 * Double($0) / rate / decay) }
        var lines = lengths.map { [Double](repeating: 0, count: $0) }
        var positions = [Int](repeating: 0, count: lengths.count)
        var taps = [Double](repeating: 0, count: lengths.count)
        var output = [Float](repeating: 0, count: input.count)
        let lineCount = Double(lengths.count)
        for n in input.indices {
            var sum = 0.0, scaled = 0.0
            for i in lengths.indices {
                let value = lines[i][positions[i]]
                sum += value
                taps[i] = value * gains[i]
                scaled += taps[i]
            }
            output[n] = Float(sum)
            let shared = 2 / lineCount * scaled          // Householder feedback: taps − (2/N)·Σ taps
            for i in lengths.indices {
                lines[i][positions[i]] = taps[i] - shared + Double(input[n])
                positions[i] += 1
                if positions[i] == lengths[i] { positions[i] = 0 }
            }
        }
        return output
    }
}

/// Reads stereo arrays in blocks of `chunk` samples, like a file reader.
final class ArraySource: StereoSampleSource {
    private let left: [Float]
    private let right: [Float]
    private let chunk: Int
    private var position = 0

    init(_ track: (left: [Float], right: [Float]), chunk: Int = 700) {
        left = track.left
        right = track.right
        self.chunk = max(1, chunk)
    }

    func read(left output: UnsafeMutablePointer<Float>, right outputRight: UnsafeMutablePointer<Float>, count: Int) throws -> Int {
        let n = min(count, chunk, left.count - position)
        guard n > 0 else { return 0 }
        for i in 0..<n {
            output[i] = left[position + i]
            outputRight[i] = right[position + i]
        }
        position += n
        return n
    }
}

/// Seeded random numbers, so the test material is the same on every run.
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func uniform() -> Double { Double(next() >> 11) / Double(1 << 53) }

    /// Standard normal (Box–Muller).
    mutating func normal() -> Double {
        let u = max(uniform(), 1e-12), v = uniform()
        return (-2 * log(u)).squareRoot() * cos(2 * Double.pi * v)
    }
}
