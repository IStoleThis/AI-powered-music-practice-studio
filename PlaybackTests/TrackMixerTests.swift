import XCTest
import TrackMixer

/// Tests for the mixer that plays a song's tracks: every track from the same place, at the right moment,
/// from one place to the next without a gap.
final class TrackMixerTests: XCTestCase {
    private let rate = 44_100.0

    /// A song whose every sample says where in the song it is. Even tracks are heard on the left, odd
    /// ones on the right.
    private final class Song {
        let mixer: OpaquePointer
        let tracks: Int

        init(tracks: Int) {
            self.tracks = tracks
            mixer = track_mixer_create(44_100)
            XCTAssertTrue(track_mixer_set_tracks(mixer, Int32(tracks)))
        }

        deinit { track_mixer_destroy(mixer) }

        static func sample(_ frame: Int64) -> Float { 0.1 + Float(frame % 50_000) / 100_000 }

        /// Writes `count` more frames of the run that starts at `first` in the song.
        func write(_ run: Int32, first: Int64, count: Int) {
            var from: Int64 = 0
            XCTAssertGreaterThanOrEqual(Int(track_mixer_room(mixer, run, &from)), count)
            let sound = (0..<count).map { Self.sample(first + from + Int64($0)) }
            let silence = [Float](repeating: 0, count: count)
            for track in 0..<tracks {
                let isLeft = track % 2 == 0
                track_mixer_write(mixer, run, Int32(track), from, isLeft ? sound : silence, isLeft ? silence : sound, Int32(count))
            }
            track_mixer_commit(mixer, run, from + Int64(count))
        }

        func play(from first: Int64, at moment: Double, speed: Double = 1, ahead: Int = 8192, outlet: Int32 = 0) -> Int32 {
            let run = track_mixer_new_run(mixer)
            XCTAssertGreaterThanOrEqual(run, 0)
            write(run, first: first, count: ahead)
            track_mixer_start(mixer, outlet, run, moment, speed)
            return run
        }

        /// The next frames, in blocks as they come from the audio hardware.
        func render(_ count: Int, at moment: Double, block: Int = 512, speed: Double = 1, outlet: Int32 = 0) -> (left: [Float], right: [Float]) {
            var left = [Float](repeating: 9, count: count), right = left
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    var done = 0
                    while done < count {
                        let n = min(block, count - done)
                        _ = track_mixer_render(mixer, outlet, l.baseAddress! + done, r.baseAddress! + done, Int32(n),
                                               moment + Double(done) / 44_100 / speed)
                        done += n
                    }
                }
            }
            return (left, right)
        }
    }

    func testARunStartsOnItsSample() {
        for block in [64, 512, 1024, 3000] {
            let song = Song(tracks: 2)
            _ = song.play(from: 20_000, at: 5 + 1000 / rate)
            let sound = song.render(3000, at: 5, block: block)
            XCTAssertEqual(sound.left.firstIndex { $0 != 0 }, 1000, "blocks of \(block)")
            XCTAssertEqual(sound.left, sound.right, "both tracks are in step")
            for i in stride(from: 1064, to: 3000, by: 7) {
                XCTAssertEqual(sound.left[i], Song.sample(20_000 + Int64(i) - 1000), accuracy: 1e-6)
            }
            // A short fade instead of a click.
            XCTAssertLessThan(sound.left[1000], 0.01)
            XCTAssertLessThan(sound.left[1030], sound.left[1064])
        }
    }

    func testALateRunLeavesOutWhatIsLate() {
        let song = Song(tracks: 4)
        _ = song.play(from: 0, at: 5 - 700 / rate)
        let sound = song.render(2000, at: 5)
        XCTAssertEqual(sound.left[100], 2 * Song.sample(800), accuracy: 1e-5, "two tracks on each side")
        XCTAssertEqual(sound.left, sound.right)
    }

    func testAJumpHasNoGap() {
        // The new place takes over in the middle of a block, near its end and right at it.
        for (turn, block) in [(5500, 512), (5516, 512), (5536, 512), (5500, 100), (5500, 4000)] {
            let song = Song(tracks: 2)
            let old = song.play(from: 0, at: 1, ahead: 16_384)
            _ = song.render(4000, at: 1)
            _ = song.play(from: 30_000, at: 1 + Double(turn) / rate)
            let sound = song.render(4000, at: 1 + 4000 / rate, block: block), at = turn - 4000
            XCTAssertEqual(sound.left[1000], Song.sample(5000), accuracy: 1e-6, "the old place goes on until then")
            XCTAssertEqual(sound.left[at - 1], Song.sample(Int64(turn) - 1), accuracy: 1e-6)
            XCTAssertEqual(sound.left[at + 300], Song.sample(30_300), accuracy: 1e-6, "and the new one is on time")
            for i in at..<(at + 256) {
                // The one fades out while the other fades in: neither silent nor much louder, and no click.
                XCTAssertGreaterThan(sound.left[i], 0.15)
                XCTAssertLessThan(abs(sound.left[i] - sound.left[i - 1]), 0.01, "at \(i - at) of \(turn), \(block)")
            }
            XCTAssertEqual(sound.left, sound.right)
            XCTAssertEqual(track_mixer_new_run(song.mixer), old, "the old run can be used again")
        }
    }

    func testAnotherOutletTakesOver() {
        // The song goes on at another speed: it ends at one outlet and begins at the other.
        let song = Song(tracks: 2)
        _ = song.play(from: 0, at: 1, ahead: 16_384)
        _ = song.render(3000, at: 1)
        XCTAssertTrue(song.render(3000, at: 1, outlet: 1).left.allSatisfy { $0 == 0 })
        _ = song.play(from: 5000, at: 1 + 5000 / rate, outlet: 1)
        track_mixer_end(song.mixer, 0, 1 + 5000 / rate, 1)
        track_mixer_end(song.mixer, 2, 1 + 5000 / rate, 1)
        let old = song.render(5000, at: 1 + 3000 / rate), new = song.render(5000, at: 1 + 3000 / rate, outlet: 1)
        XCTAssertTrue(song.render(5000, at: 1 + 3000 / rate, outlet: 2).left.allSatisfy { $0 == 0 })
        XCTAssertEqual(old.left[1999], Song.sample(4999), accuracy: 1e-6)
        XCTAssertTrue(old.left[2256...].allSatisfy { $0 == 0 })
        XCTAssertTrue(new.left[..<2000].allSatisfy { $0 == 0 })
        XCTAssertEqual(new.left[2100], Song.sample(5100), accuracy: 1e-6)
        var left = [Float](repeating: 1, count: 64), right = left
        XCTAssertFalse(track_mixer_render(song.mixer, 0, &left, &right, 64, 2), "nothing leaves there any more")
    }

    func testTheNewestJumpCounts() {
        let song = Song(tracks: 2)
        _ = song.play(from: 0, at: 1)
        _ = song.render(512, at: 1)
        // Somebody drags the slider: many jumps before the audio hardware asks again, and some after.
        for jump in 0..<40 {
            _ = song.play(from: Int64(1000 * jump), at: 1.05)
            if jump % 7 == 0 { _ = song.render(64, at: 1.012 + Double(jump) * 0.0002) }
        }
        let sound = song.render(4096, at: 1.05)
        XCTAssertEqual(sound.left[500], Song.sample(39_500), accuracy: 1e-6)
    }

    func testStoppingFadesOut() {
        let song = Song(tracks: 2)
        let run = song.play(from: 0, at: 1)
        _ = song.render(2048, at: 1)
        track_mixer_stop(song.mixer)
        let sound = song.render(1024, at: 1 + 2048 / rate, block: 100)
        XCTAssertGreaterThan(sound.left[10], 0.05)
        XCTAssertLessThan(sound.left[200], sound.left[10])
        XCTAssertTrue(sound.left[256...].allSatisfy { $0 == 0 })
        XCTAssertEqual(track_mixer_new_run(song.mixer), run)
        var left = [Float](repeating: 1, count: 64), right = left
        XCTAssertFalse(track_mixer_render(song.mixer, 0, &left, &right, 64, 2), "silent")
        XCTAssertEqual(left, [Float](repeating: 0, count: 64))
    }

    func testLevelsGlide() {
        let song = Song(tracks: 2)
        track_mixer_set_gain(song.mixer, 1, 0)
        _ = song.play(from: 0, at: 1, ahead: 16_384)
        let first = song.render(2048, at: 1)
        XCTAssertTrue(first.right.allSatisfy { $0 == 0 }, "a muted track is silent from the start")
        track_mixer_set_gain(song.mixer, 0, 0.5)
        track_mixer_set_gain(song.mixer, 1, 1)
        let then = song.render(2048, at: 1 + 2048 / rate)
        XCTAssertEqual(then.left[1500], 0.5 * Song.sample(3548), accuracy: 1e-5)
        XCTAssertEqual(then.right[1500], Song.sample(3548), accuracy: 1e-5)
        for i in 1..<2048 { XCTAssertLessThan(abs(then.right[i] - then.right[i - 1]), 0.02, "no jump at \(i)") }
    }

    func testTimePassesWhenTheReaderIsLate() {
        let song = Song(tracks: 2)
        let run = song.play(from: 0, at: 1, ahead: 1000)
        let sound = song.render(3072, at: 1)
        XCTAssertTrue(sound.left[1000...].allSatisfy { $0 == 0 })
        var from: Int64 = 0
        XCTAssertEqual(track_mixer_room(song.mixer, run, &from), 32_768)
        XCTAssertEqual(from, 3072, "reading goes on where the sound is now")
        song.write(run, first: 0, count: 2000)
        let after = song.render(512, at: 1 + 3072 / rate)
        XCTAssertEqual(after.left[300], Song.sample(3372), accuracy: 1e-6)
    }

    func testSlowedDownItStillStartsOnTime() {
        let song = Song(tracks: 2)
        // At half speed the time-pitch unit takes half as many samples in the same time.
        _ = song.play(from: 0, at: 1.02, speed: 0.5)
        let sound = song.render(2000, at: 1, speed: 0.5)
        XCTAssertEqual(sound.left.firstIndex { $0 != 0 }, 441)
    }

    func testAWholeSongComesOutAsItWentIn() {
        let song = Song(tracks: 6)
        let run = song.play(from: 123, at: 1)
        var played = 0, worst: Float = 0
        while played < 400_000 {
            var from: Int64 = 0
            while track_mixer_room(song.mixer, run, &from) >= 4096 { song.write(run, first: 123, count: 4096) }
            let sound = song.render(9000, at: 1 + Double(played) / rate, block: 471)
            for i in 0..<9000 where played + i >= 64 {
                worst = max(worst, abs(sound.left[i] - 3 * Song.sample(123 + Int64(played + i))), abs(sound.left[i] - sound.right[i]))
            }
            played += 9000
        }
        XCTAssertLessThan(worst, 1e-5)
    }

    func testWaitsForTheClock() {
        let song = Song(tracks: 1)
        _ = song.play(from: 0, at: 1.01)
        var left = [Float](repeating: 9, count: 512), right = left
        for moment in [Double.nan, 0] {
            XCTAssertFalse(track_mixer_render(song.mixer, 0, &left, &right, 512, moment))
            XCTAssertTrue(left.allSatisfy { $0 == 0 })
        }
        XCTAssertEqual(song.render(1000, at: 1).left.firstIndex { $0 != 0 }, 441)
        // Once it plays, a block without the time just goes on.
        XCTAssertTrue(track_mixer_render(song.mixer, 0, &left, &right, 512, .nan))
        XCTAssertEqual(left[100], Song.sample(659), accuracy: 1e-6)
    }

    /// Plays for `seconds`. Block `k` takes `take(k)` frames and lasts `last(k)` seconds. Returns how far the
    /// sound ever got from the clock, in frames, and its biggest step from one sample to the next.
    private func wander(seconds: Double, speed: Double = 1, take: (Int) -> Int, last: (Int) -> Double,
                        gap: (block: Int, length: Double)? = nil) -> (furthest: Double, step: Float) {
        let song = Song(tracks: 2), run = song.play(from: 0, at: 1, speed: speed)
        var moment = 1.0, k = 0, furthest = 0.0, step: Float = 0, before: Float?
        while moment < 1 + seconds {
            var from: Int64 = 0
            while track_mixer_room(song.mixer, run, &from) >= 4096 { song.write(run, first: 0, count: 4096) }
            var left = [Float](repeating: 0, count: take(k)), right = left
            _ = track_mixer_render(song.mixer, 0, &left, &right, Int32(left.count), moment)
            let due = (moment - 1) * rate * speed
            for (i, x) in left.enumerated() where k > 0 && i % 5 == 0 {
                // The sample says which frame it is, but for whole rounds of 50,000.
                let heard = Double((x - 0.1) * 100_000), wanted = due + Double(i)
                let off = (heard - wanted).truncatingRemainder(dividingBy: 50_000)
                let distance = min(abs(off), 50_000 - abs(off))
                // Where a round begins anew the curve can't be read, and after a gap the sound fades in.
                if distance < 25_000, heard > 10, heard < 49_990, moment != gap.map({ 1 + Double($0.block) * last(0) + $0.length }) {
                    furthest = max(furthest, distance)
                }
            }
            for x in left where k > 0 {
                if let before, x > 0.1005, before > 0.1005, x < 0.5995, before < 0.5995 { step = max(step, abs(x - before)) }
                before = x
            }
            XCTAssertEqual(left, right)
            moment += last(k)
            k += 1
            if let gap, k == gap.block { moment += gap.length }
        }
        return (furthest, step)
    }

    func testKeepsToTheClock() {
        // Audio hardware that runs 0.01% fast or slow, for two minutes: a hundredth of a second in the end.
        for error in [1e-4, -1e-4] {
            let result = wander(seconds: 120, take: { _ in 1024 }, last: { _ in 1024 / 44_100 * (1 + error) })
            XCTAssertLessThan(result.furthest, 8)
            XCTAssertLessThan(result.step, 0.0001, "no clicks")
        }
        // The time-pitch unit takes whole frames only: at 0.9 it is 922 instead of 921.6.
        let slow = wander(seconds: 60, speed: 0.9, take: { _ in 922 }, last: { _ in 1024 / 44_100 })
        XCTAssertLessThan(slow.furthest, 8)
        XCTAssertLessThan(slow.step, 0.0001)
    }

    func testSoundThatIsLeftOutIsNotMadeUpForLater() {
        // A busy phone drops 50 ms: the song goes on where it would have been.
        let result = wander(seconds: 3, take: { _ in 512 }, last: { _ in 512 / 44_100 }, gap: (100, 0.05))
        XCTAssertLessThan(result.furthest, 8)
    }

    func testANewSongForgetsTheOld() {
        let song = Song(tracks: 3)
        _ = song.play(from: 0, at: 1)
        _ = song.render(512, at: 1)
        XCTAssertTrue(track_mixer_set_tracks(song.mixer, 2))
        XCTAssertTrue(song.render(512, at: 1.01).left.allSatisfy { $0 == 0 })
        XCTAssertFalse(track_mixer_set_tracks(song.mixer, 99))
        XCTAssertTrue(track_mixer_set_tracks(song.mixer, 0))
        XCTAssertEqual(track_mixer_new_run(song.mixer), -1, "nothing plays without tracks")
    }
}
