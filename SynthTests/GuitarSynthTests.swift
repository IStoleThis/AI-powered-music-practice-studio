import XCTest
@testable import Synth

/// Tests for the guitar voice the app plays notes with: tuning, the pluck-and-sustain shape,
/// damped releases, guitar-like string behaviour and sample-accurate scheduling.
final class GuitarSynthTests: XCTestCase {
    private let rate = 48_000.0

    /// Renders in 512-sample blocks, the way the audio callback calls it.
    private func render(_ synth: GuitarSynth, seconds: Double) -> [Float] {
        var output = [Float](repeating: 0, count: Int(seconds * rate))
        output.withUnsafeMutableBufferPointer { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = min(512, buffer.count - offset)
                synth.render(into: buffer.baseAddress! + offset, count: count)
                offset += count
            }
        }
        return output
    }

    private func rms(_ x: [Float], from start: Double, to end: Double) -> Double {
        let a = Int(start * rate), b = min(Int(end * rate), x.count)
        guard b > a else { return 0 }
        var sum = 0.0
        for i in a..<b { sum += Double(x[i]) * Double(x[i]) }
        return (sum / Double(b - a)).squareRoot()
    }

    /// Frequency from the autocorrelation peak several periods out (for sub-sample precision),
    /// refined with a parabola through the peak and its neighbours.
    private func measuredFrequency(_ x: [Float], expected: Double, from start: Double, length: Double) -> Double {
        let begin = Int(start * rate)
        let count = Int(length * rate)
        let period = rate / expected
        let cycles = max(1, Int(3000 / period))
        let center = period * Double(cycles)
        func correlation(_ lag: Int) -> Double {
            var sum = 0.0, first = 0.0, second = 0.0
            for n in begin..<(begin + count) {
                let u = Double(x[n]), v = Double(x[n + lag])
                sum += u * v
                first += u * u
                second += v * v
            }
            return sum / (first * second).squareRoot()
        }
        var best = Int(center.rounded())
        var bestValue = -Double.infinity
        for lag in Int(center * 0.994)...(Int(center * 1.006) + 1) {
            let value = correlation(lag)
            if value > bestValue {
                bestValue = value
                best = lag
            }
        }
        let before = correlation(best - 1), after = correlation(best + 1)
        let shift = 0.5 * (before - after) / (before - 2 * bestValue + after)
        return rate * Double(cycles) / (Double(best) + shift)
    }

    func testNotesAreInTuneAcrossTheNeck() {
        for midi in [40, 45, 50, 55, 59, 64, 69, 76, 83, 88] {
            let synth = GuitarSynth(sampleRate: rate, seed: UInt64(midi))
            synth.schedule(.pluck(id: 1, midi: midi, string: nil, velocity: 0.8))
            let output = render(synth, seconds: 0.95)
            let expected = GuitarSynth.frequency(midi: midi)
            let measured = measuredFrequency(output, expected: expected, from: 0.35, length: 0.45)
            let cents = 1200 * log2(measured / expected)
            XCTAssertLessThan(abs(cents), 3, "MIDI \(midi) is \(cents) cents off")
        }
    }

    func testPluckHasAnAttackAndALongSustain() {
        let synth = GuitarSynth(sampleRate: rate)
        synth.schedule(.pluck(id: 1, midi: 40, string: 0, velocity: 0.8))
        let output = render(synth, seconds: 2.2)
        let attack = rms(output, from: 0.02, to: 0.12)
        XCTAssertGreaterThan(attack, 0.02)
        XCTAssertLessThan(output.map { abs($0) }.max() ?? 1, 0.8, "a single pluck shouldn't reach the ceiling")
        // Fades like a plucked string, but a low E still rings two seconds later.
        let late = rms(output, from: 2.0, to: 2.2)
        XCTAssertLessThan(late, attack * 0.7)
        XCTAssertGreaterThan(late, attack * 0.03)
    }

    func testHighNotesFadeFasterThanLowNotes() {
        func remaining(_ midi: Int) -> Double {
            let synth = GuitarSynth(sampleRate: rate)
            synth.schedule(.pluck(id: 1, midi: midi, string: nil, velocity: 0.8))
            let output = render(synth, seconds: 1.6)
            return rms(output, from: 1.4, to: 1.6) / rms(output, from: 0.02, to: 0.12)
        }
        XCTAssertGreaterThan(remaining(40), remaining(76))
    }

    func testReleaseDampsInsteadOfCutting() {
        let synth = GuitarSynth(sampleRate: rate)
        synth.schedule(.pluck(id: 7, midi: 52, string: 1, velocity: 0.8))
        let ringing = render(synth, seconds: 0.5)
        let level = rms(ringing, from: 0.45, to: 0.5)
        synth.schedule(.release(id: 7))
        let released = render(synth, seconds: 0.45)
        // No click: the first few milliseconds carry on at about the same level...
        XCTAssertGreaterThan(rms(released, from: 0, to: 0.004), level * 0.5)
        // ...then the string is quiet well within a quarter of a second.
        XCTAssertLessThan(rms(released, from: 0.3, to: 0.45), level * 0.001)
        XCTAssertEqual(synth.activeVoiceCount, 0)
    }

    func testANewNoteOnTheSameStringStopsTheOldOne() {
        let synth = GuitarSynth(sampleRate: rate)
        synth.schedule(.pluck(id: 1, midi: 40, string: 0, velocity: 0.8))
        synth.schedule(.pluck(id: 2, midi: 47, string: 1, velocity: 0.8))
        _ = render(synth, seconds: 0.3)
        XCTAssertEqual(synth.activeVoiceCount, 2)
        synth.schedule(.pluck(id: 3, midi: 43, string: 0, velocity: 0.8))   // same string as id 1
        _ = render(synth, seconds: 0.4)
        XCTAssertEqual(synth.activeVoiceCount, 2, "the B string keeps ringing; the old low E note stops")
    }

    func testScheduledPlucksStartOnTheirSample() {
        let synth = GuitarSynth(sampleRate: rate)
        synth.schedule(.pluck(id: 1, midi: 57, string: nil, velocity: 0.8), at: 1000)
        var output = [Float](repeating: 0, count: 4096)
        output.withUnsafeMutableBufferPointer { synth.render(into: $0.baseAddress!, count: $0.count) }
        let first = output.firstIndex { abs($0) > 1e-7 }
        XCTAssertEqual(first, 1000)
        XCTAssertEqual(synth.sampleTime, 4096)
    }

    func testStopAllSilencesNotesAndDropsScheduledOnes() {
        let synth = GuitarSynth(sampleRate: rate)
        synth.schedule(.pluck(id: 1, midi: 45, string: 1, velocity: 0.9))
        _ = render(synth, seconds: 0.2)
        synth.schedule(.pluck(id: 2, midi: 50, string: 2, velocity: 0.9), at: synth.sampleTime + 12_000)
        synth.schedule(.stopAll)
        let output = render(synth, seconds: 0.8)
        // The dropped pluck was due 0.25 s in and would be loud; only a faint body ring-out may remain.
        XCTAssertLessThan(rms(output, from: 0.15, to: 0.8), 1e-3)
        XCTAssertTrue(synth.isSilent)
    }

    func testBigChordsStayWithinFullScale() {
        let synth = GuitarSynth(sampleRate: rate, voiceCount: 16)
        for (index, midi) in [40, 47, 52, 56, 59, 64, 40, 47, 52, 56, 59, 64].enumerated() {
            synth.schedule(.pluck(id: index, midi: midi, string: nil, velocity: 1), at: Int64(index * 300))
        }
        let output = render(synth, seconds: 1)
        XCTAssertFalse(output.contains { !$0.isFinite })
        XCTAssertLessThanOrEqual(output.map { abs($0) }.max() ?? 0, 1)
    }

    func testVoicesAreFreedOnceSilent() {
        let synth = GuitarSynth(sampleRate: rate)
        for (index, midi) in [52, 55, 59].enumerated() {
            synth.schedule(.pluck(id: index, midi: midi, string: index, velocity: 0.7))
        }
        _ = render(synth, seconds: 0.3)
        for index in 0..<3 { synth.schedule(.release(id: index)) }
        _ = render(synth, seconds: 1.5)
        XCTAssertEqual(synth.activeVoiceCount, 0)
        XCTAssertTrue(synth.isSilent)
    }

    func testHarderPlucksAreLouder() {
        func level(_ velocity: Float) -> Double {
            let synth = GuitarSynth(sampleRate: rate, seed: 5)
            synth.schedule(.pluck(id: 1, midi: 55, string: nil, velocity: velocity))
            return rms(render(synth, seconds: 0.3), from: 0, to: 0.3)
        }
        XCTAssertGreaterThan(level(0.9), level(0.4) * 1.5)
    }
}
