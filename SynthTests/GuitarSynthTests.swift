import XCTest
@testable import MusicPracticeCore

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

    func testNotesStayOnTimeWhenTheDeviceLeavesOutSound() {
        let synth = GuitarSynth(sampleRate: rate, seed: 7)
        synth.schedule(.pluck(id: 1, midi: 52, string: 2, velocity: 0.8), at: 6000)
        synth.schedule(.pluck(id: 2, midi: 64, string: 5, velocity: 0.8), at: 24_000)
        _ = render(synth, seconds: 512 / rate)
        // The device skips 0.1 s, so for the synth everything is that much closer.
        synth.catchUp(4800)
        let after = render(synth, seconds: 0.6)
        let first = after.firstIndex { abs($0) > 1e-5 }
        XCTAssertEqual(Double(first ?? 0), 1200 - 512, accuracy: 40, "the first note comes when it was due")
        let steady = rms(after, from: 0.3, to: 0.38), struck = rms(after, from: 0.392, to: 0.42)
        XCTAssertGreaterThan(struck, 1.3 * steady, "and so does the second")

        // What was due during the gap plays at once instead of being lost.
        let late = GuitarSynth(sampleRate: rate, seed: 7)
        late.schedule(.pluck(id: 1, midi: 52, string: 2, velocity: 0.8), at: 1000)
        late.catchUp(4800)
        XCTAssertLessThan(render(late, seconds: 0.1).firstIndex { abs($0) > 1e-5 } ?? 9999, 60)
        late.catchUp(-5)   // the clock never goes back
        late.catchUp(0)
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

    func testAHandOnTheStringsLeavesWhatComesLater() {
        // How a loop turns around: the last notes ring until then, and the first ones are waiting already.
        let synth = GuitarSynth(sampleRate: rate, seed: 7)
        for (string, midi) in [40, 47, 52].enumerated() {
            synth.schedule(.pluck(id: string, midi: midi, string: string, velocity: 0.8), at: 0)
        }
        synth.schedule(.dampAll, at: Int64(0.5 * rate))
        synth.schedule(.pluck(id: 9, midi: 64, string: 5, velocity: 0.8), at: Int64(0.8 * rate))
        let sound = render(synth, seconds: 1)
        XCTAssertGreaterThan(rms(sound, from: 0.45, to: 0.5), 0.02)
        XCTAssertLessThan(rms(sound, from: 0.7, to: 0.8), 0.02 * rms(sound, from: 0.45, to: 0.5))
        XCTAssertGreaterThan(rms(sound, from: 0.81, to: 0.9), 0.02)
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

    // MARK: - Techniques

    /// How far a stretch of sound is from a pitch, in cents.
    private func cents(_ x: [Float], midi: Double, from start: Double, length: Double = 0.2) -> Double {
        let expected = 440 * pow(2, (midi - 69) / 12)
        return 1200 * log2(measuredFrequency(x, expected: expected, from: start, length: length) / expected)
    }

    func testHammerOnsAndPullOffsChangeThePitchWithoutAPick() {
        for (first, second) in [(57, 59), (64, 76), (76, 64), (52, 50)] {
            let synth = GuitarSynth(sampleRate: rate, seed: 5)
            synth.schedule(.pluck(id: 1, midi: first, string: 1, velocity: 0.8))
            synth.schedule(.slur(id: 2, midi: second, string: 1, velocity: 0.45), at: Int64(0.4 * rate))
            synth.schedule(.release(id: 1), at: Int64(0.41 * rate))   // the note goes by its new id
            let output = render(synth, seconds: 1)
            XCTAssertEqual(synth.activeVoiceCount, 1, "it is still the same string")
            XCTAssertLessThan(abs(cents(output, midi: Double(second), from: 0.5)), 4, "\(first) to \(second)")
            let before = rms(output, from: 0.3, to: 0.4), after = rms(output, from: 0.42, to: 0.52)
            XCTAssertGreaterThan(after, before * 0.6, "\(first) to \(second) keeps ringing")
            XCTAssertLessThan(after, 0.3)
        }
    }

    func testLegatoNotesAreEvenlyLoud() {
        // The finger's strike must never cancel what is still ringing.
        var levels: [Double] = []
        for midi in 57...72 {
            let synth = GuitarSynth(sampleRate: rate, seed: 11)
            synth.schedule(.pluck(id: 1, midi: midi - 2, string: 1, velocity: 0.8))
            synth.schedule(.slur(id: 2, midi: midi, string: 1, velocity: 0.45), at: Int64(0.12 * rate))
            levels.append(rms(render(synth, seconds: 0.3), from: 0.14, to: 0.21))
        }
        for (index, level) in levels.enumerated().dropFirst() {
            XCTAssertLessThan(max(level, levels[index - 1]) / min(level, levels[index - 1]), 1.35, "MIDI \(57 + index)")
        }
        // A long trill neither fades away nor builds up.
        let synth = GuitarSynth(sampleRate: rate, seed: 11)
        synth.schedule(.pluck(id: 1, midi: 64, string: 1, velocity: 0.8))
        for note in 1..<24 {
            synth.schedule(.slur(id: 1 + note, midi: note % 2 == 0 ? 64 : 67, string: 1, velocity: 0.42),
                           at: Int64(Double(note) * 0.12 * rate))
        }
        let trill = render(synth, seconds: 2.9)
        XCTAssertEqual(rms(trill, from: 0.26, to: 0.34) / rms(trill, from: 2.66, to: 2.74), 1, accuracy: 0.3)
    }

    func testBendsReachTheirPitchAndComeBack() {
        let synth = GuitarSynth(sampleRate: rate, seed: 3)
        synth.schedule(.pluck(id: 1, midi: 67, string: 3, velocity: 0.8))
        synth.schedule(.bend(string: 3, halfSteps: 2, seconds: 0.15), at: Int64(0.1 * rate))
        synth.schedule(.bend(string: 3, halfSteps: 0, seconds: 0.15), at: Int64(0.7 * rate))
        let output = render(synth, seconds: 1.3)
        XCTAssertLessThan(abs(cents(output, midi: 69, from: 0.35)), 4, "a whole step up")
        XCTAssertLessThan(abs(cents(output, midi: 67, from: 0.95)), 4, "and back down")
        // The way there is smooth: no jumps between samples beyond what the note itself has.
        func jump(_ start: Double, _ end: Double) -> Float {
            (Int(start * rate)..<Int(end * rate)).reduce(Float(0)) { max($0, abs(output[$1 + 1] - output[$1])) }
        }
        XCTAssertLessThan(jump(0.1, 0.25), jump(0.03, 0.1) * 1.3)
    }

    func testVibratoOnlyGoesSharp() {
        let synth = GuitarSynth(sampleRate: rate, seed: 3)
        synth.schedule(.pluck(id: 1, midi: 64, string: 2, velocity: 0.8))
        synth.schedule(.vibrato(string: 2, halfSteps: 0.45), at: Int64(0.1 * rate))
        let output = render(synth, seconds: 1.4)
        let average = cents(output, midi: 64.2, from: 0.6, length: 0.37) + 20
        XCTAssertGreaterThan(average, 5)
        XCTAssertLessThan(average, 45)
    }

    func testMutedNotesAreShort() {
        func ring(_ touch: GuitarSynth.Touch) -> [Float] {
            let synth = GuitarSynth(sampleRate: rate, seed: 7)
            synth.schedule(.play(id: 1, midi: 45, string: 1, velocity: 0.85, touch: touch))
            return render(synth, seconds: 0.6)
        }
        let picked = ring(.picked), muted = ring(.palmMuted), dead = ring(.dead)
        XCTAssertGreaterThan(rms(muted, from: 0.005, to: 0.05), rms(picked, from: 0.005, to: 0.05) * 0.4, "a palm mute hits hard")
        XCTAssertLessThan(rms(muted, from: 0.3, to: 0.35), rms(picked, from: 0.3, to: 0.35) * 0.2, "and stops soon")
        XCTAssertLessThan(rms(dead, from: 0.1, to: 0.15), rms(muted, from: 0.1, to: 0.15) * 0.3, "a dead note is only a click")
        XCTAssertGreaterThan(rms(dead, from: 0, to: 0.03), 0.005)
    }

    func testHarmonicsRingInTune() {
        for midi in [52, 64, 76] {
            let synth = GuitarSynth(sampleRate: rate, seed: 7)
            synth.schedule(.play(id: 1, midi: midi, string: 2, velocity: 0.8, touch: .harmonic))
            let output = render(synth, seconds: 0.95)
            XCTAssertLessThan(abs(cents(output, midi: Double(midi), from: 0.35, length: 0.45)), 3)
            XCTAssertGreaterThan(rms(output, from: 0.8, to: 0.9), 0.003, "it rings on")
        }
    }

    func testASilentStringCanBeHammered() {
        let synth = GuitarSynth(sampleRate: rate, seed: 7)
        synth.schedule(.slur(id: 1, midi: 69, string: 4, velocity: 0.6))
        let output = render(synth, seconds: 0.7)
        XCTAssertGreaterThan(rms(output, from: 0.01, to: 0.1), 0.02)
        XCTAssertLessThan(abs(cents(output, midi: 69, from: 0.2)), 4)
        // Bending a string that isn't ringing does nothing.
        synth.schedule(.bend(string: 0, halfSteps: 2, seconds: 0.1))
        synth.schedule(.vibrato(string: 0, halfSteps: 0.5))
        _ = render(synth, seconds: 0.2)
        XCTAssertEqual(synth.activeVoiceCount, 1)
    }
}
