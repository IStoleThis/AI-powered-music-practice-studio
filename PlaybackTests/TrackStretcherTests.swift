#if canImport(AudioToolbox)
import XCTest
import TrackPlayback

/// Tests for what plays a song at another speed: every note at its moment, also after minutes, whatever the audio
/// hardware asks for at a time. They run on a Mac, because Apple's time-pitch unit does the work.
final class TrackStretcherTests: XCTestCase {
    private static let rate = 44_100.0
    /// A second with two plucked notes, over and over.
    private static let second: [Float] = (0..<44_100).map { frame in
        let time = Double(frame % 22_050) / rate, pitch = frame < 22_050 ? 196.0 : 146.8
        let tone = (1...6).reduce(0.0) { $0 + exp(-time * 9 * Double($1).squareRoot()) * sin(2 * .pi * pitch * Double($1) * time) / Double($1) }
        return Float(0.3 * tone * min(1, time / 0.002))
    }

    private final class Player {
        let mixer: OpaquePointer, stretcher: OpaquePointer, speed: Double
        /// Everything that was heard, and the time on the clock.
        private(set) var heard: [Float] = []
        var now = 10.0
        private var runs: [(run: Int32, first: Int)] = []
        private var blocks = 0

        init(speed: Double) throws {
            self.speed = speed
            mixer = track_mixer_create(rate)
            track_mixer_set_tracks(mixer, 1)
            stretcher = try XCTUnwrap(track_stretcher_create(mixer, 1, rate))
            track_stretcher_set_speed(stretcher, speed)
        }

        deinit {
            track_stretcher_destroy(stretcher)
            track_mixer_destroy(mixer)
        }

        private func write() {
            runs.removeAll { !track_mixer_is_in_use(mixer, $0.run) }
            for (run, first) in runs {
                var from: Int64 = 0
                while track_mixer_room(mixer, run, &from) >= 4096 {
                    let piece = (0..<4096).map { second[(first + Int(from) + $0) % second.count] }
                    track_mixer_write(mixer, run, 0, from, piece, piece, 4096)
                    track_mixer_commit(mixer, run, from + 4096)
                }
            }
        }

        /// The song from `place` on is to be heard from `moment` on.
        func play(from place: Double, at moment: Double) {
            let run = track_mixer_new_run(mixer)
            XCTAssertGreaterThanOrEqual(run, 0)
            runs.append((run, Int(place * rate)))
            write()
            track_mixer_start(mixer, 1, run, moment - track_stretcher_delay(speed, rate))
        }

        /// The audio hardware asks for `block` frames at a time, which needn't be a whole number.
        func listen(until end: Double, block: Double) {
            while now < end {
                write()
                let count = Int(Double(blocks + 1) * block) - Int(Double(blocks) * block)
                blocks += 1
                var left = [Float](repeating: 0, count: count), right = left
                _ = track_stretcher_render(stretcher, &left, &right, Int32(count), now)
                heard += left
                now += Double(count) / rate
            }
        }

        /// How late a note comes that is due at `moment`, in seconds: where it gets louder the fastest.
        func lateness(_ moment: Double) -> Double {
            let hop = 44, first = Int((moment - 10 - 0.1) * rate) / hop
            let loudness = (first..<(first + 260)).map { k in heard[(k * hop)..<((k + 1) * hop)].reduce(0) { $0 + $1 * $1 } }
            func level(_ k: Int) -> Float { loudness[(k - 2)...(k + 2)].reduce(0, +).squareRoot() }
            let steepest = (8..<257).max { level($0) - level($0 - 6) < level($1) - level($1 - 6) }!
            return Double((first + steepest - 3) * hop) / rate - (moment - 10)
        }
    }

    private func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }

    func testEverySpeedKeepsTimeForMinutes() throws {
        // 48 kHz hardware asks for 940 or 941 of our frames at a time.
        for (speed, block) in [(0.5, 940.8), (0.6015625, 940.8), (0.75, 940.8), (0.8984375, 940.8), (0.8984375, 256), (1.25, 940.8), (1.5, 470.4)] {
            let player = try Player(speed: speed), start = 10.6
            player.play(from: 0.25, at: start)
            player.listen(until: start + 121, block: block)
            for from in [1.0, 60, 110] {
                // The notes are half a second of the song apart.
                let notes = Int(from * speed / 0.5)..<Int((from + 9) * speed / 0.5)
                let late = median(notes.map { player.lateness(start + (0.5 * Double($0) + 0.25) / speed) })
                XCTAssertEqual(late, 0, accuracy: 0.012, "at \(speed) after \(from) seconds, in blocks of \(block)")
            }
        }
    }

    func testLoopsKeepTime() throws {
        for speed in [0.5, 0.75, 1.25] {
            let player = try Player(speed: speed), length = 1.5 / speed
            for loop in 0..<20 {
                let moment = 10.6 + Double(loop) * length
                player.listen(until: moment - 0.08 - track_stretcher_delay(speed, 44_100) - track_stretcher_most_ahead(speed, 44_100), block: 940.8)
                player.play(from: 0.25, at: moment)
            }
            player.listen(until: 10.6 + 20 * length + 0.5, block: 940.8)
            let late = (1..<20).flatMap { loop in (0..<3).map { player.lateness(10.6 + Double(loop) * length + (0.25 + 0.5 * Double($0)) / speed) } }
            XCTAssertEqual(median(late), 0, accuracy: 0.012, "at \(speed)")
        }
    }

    func testLeavesOutWhatThePhoneLeftOut() throws {
        let player = try Player(speed: 0.75)
        player.play(from: 0.25, at: 10.6)
        player.listen(until: 16, block: 940.8)
        player.now += 0.1
        player.listen(until: 26, block: 940.8)
        let notes = (10..<20).map { player.lateness(10.6 + (0.5 * Double($0) + 0.25) / 0.75 - 0.1) }
        XCTAssertEqual(median(notes), 0, accuracy: 0.012)
    }

    func testRestsWhenNothingPlays() throws {
        let player = try Player(speed: 0.5)
        var left = [Float](repeating: 1, count: 512), right = left
        XCTAssertFalse(track_stretcher_render(player.stretcher, &left, &right, 512, 10))
        XCTAssertEqual(left, [Float](repeating: 0, count: 512))
        player.play(from: 0, at: 10.6)
        XCTAssertTrue(track_stretcher_render(player.stretcher, &left, &right, 512, 10.1))
        player.listen(until: 12, block: 1024)
        track_mixer_stop(player.mixer)
        player.listen(until: 13, block: 1024)
        XCTAssertFalse(track_stretcher_render(player.stretcher, &left, &right, 512, 13))
    }
}
#endif
