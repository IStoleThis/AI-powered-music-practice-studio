import XCTest
@testable import Synth

/// Temporary: the faster synth must give exactly the samples the old one gave.
final class SameSoundTests: XCTestCase {
    private struct Random { var s: UInt64
        mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
        mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) } }

    func testExactlyTheSameSamples() {
        var compared = 0
        for (seed, rate) in [(1, 48_000.0), (2, 44_100), (3, 48_000), (4, 44_100), (5, 48_000), (6, 24_000)] {
            var random = Random(s: UInt64(seed) &* 77)
            let old = OldGuitarSynth(sampleRate: rate, seed: UInt64(seed)), new = GuitarSynth(sampleRate: rate, seed: UInt64(seed))
            var a = [Float](repeating: 0, count: 2048), b = [Float](repeating: 9, count: 2048)
            var id = 0
            for block in 0..<2600 {
                for _ in 0..<random.below(3) {
                    id += 1
                    let midi = 36 + random.below(56), string: Int? = random.below(5) == 0 ? nil : random.below(6)
                    let velocity = Float(random.below(100)) / 100, delay = Int64(random.below(3000))
                    old.schedule(.pluck(id: id, midi: midi, string: string, velocity: velocity), at: old.sampleTime + delay)
                    new.schedule(.pluck(id: id, midi: midi, string: string, velocity: velocity), at: new.sampleTime + delay)
                    if random.below(2) == 0 {
                        let length = delay + Int64(random.below(40_000))
                        old.schedule(.release(id: id), at: old.sampleTime + length); new.schedule(.release(id: id), at: new.sampleTime + length)
                    }
                }
                if random.below(400) == 0 { old.schedule(.stopAll); new.schedule(.stopAll) }
                let quiet = block % 700 > 600   // stretches without new notes, so voices fade out by themselves
                if quiet { old.schedule(.stopAll); new.schedule(.stopAll) }
                let count = 1 + random.below(2048)
                a.withUnsafeMutableBufferPointer { old.render(into: $0.baseAddress!, count: count) }
                b.withUnsafeMutableBufferPointer { new.render(into: $0.baseAddress!, count: count) }
                for i in 0..<count where a[i].bitPattern != b[i].bitPattern { return XCTFail("seed \(seed) block \(block) sample \(i): \(a[i]) became \(b[i])") }
                XCTAssertEqual(old.activeVoiceCount, new.activeVoiceCount); XCTAssertEqual(old.isSilent, new.isSilent)
                compared += count
            }
        }
        print("SAME: \(compared) samples identical")
    }

    func testSpeed() {
        let rate = 48_000.0, seconds = 40.0
        func time(_ schedule: (Int, Int) -> Void, _ render: (UnsafeMutablePointer<Float>, Int) -> Void) -> Double {
            var buffer = [Float](repeating: 0, count: 512); let start = Date(); var rendered = 0, id = 0
            while Double(rendered) < seconds * rate {
                if rendered / 12_000 != (rendered - 512) / 12_000 { id += 1; schedule(id, id % 6) }   // four notes a second, ringing
                buffer.withUnsafeMutableBufferPointer { render($0.baseAddress!, 512) }; rendered += 512
            }
            return Date().timeIntervalSince(start) / seconds * 100
        }
        let old = OldGuitarSynth(sampleRate: rate), new = GuitarSynth(sampleRate: rate), open = [40, 45, 50, 55, 59, 64]
        for round in 1...3 {
            let a = time({ old.schedule(.pluck(id: $0, midi: open[$1], string: $1, velocity: 0.8)) }, { old.render(into: $0, count: $1) })
            let b = time({ new.schedule(.pluck(id: $0, midi: open[$1], string: $1, velocity: 0.8)) }, { new.render(into: $0, count: $1) })
            print(String(format: "SPEED round %d: old %.2f%% of a core, new %.2f%%, %.1f times faster", round, a, b, a / b))
        }
    }
}
