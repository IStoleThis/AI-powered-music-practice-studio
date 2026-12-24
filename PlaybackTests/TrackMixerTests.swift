import XCTest
import TrackPlayback

/// Tests for the mixer that plays a song's tracks: every track from the same place, at the right moment,
/// from one place to the next without a gap.
final class TrackMixerTests: XCTestCase {
    private let rate = 44_100.0

    /// A song whose every sample says where in the song it is. Even tracks are heard on the left, odd
    /// ones on the right.
    private final class Song {
        let mixer: OpaquePointer
        let tracks: Int
        let sound: (Int64) -> Float

        init(tracks: Int, sound: @escaping (Int64) -> Float = Song.sample) {
            self.tracks = tracks
            self.sound = sound
            mixer = track_mixer_create(44_100)
            XCTAssertTrue(track_mixer_set_tracks(mixer, Int32(tracks)))
        }

        deinit { track_mixer_destroy(mixer) }

        static func sample(_ frame: Int64) -> Float { 0.1 + Float(frame % 50_000) / 100_000 }

        /// Writes `count` more frames of the run that starts at `first` in the song.
        func write(_ run: Int32, first: Int64, count: Int) {
            var from: Int64 = 0
            XCTAssertGreaterThanOrEqual(Int(track_mixer_room(mixer, run, &from)), count)
            let sound = (0..<count).map { self.sound(first + from + Int64($0)) }
            let silence = [Float](repeating: 0, count: count)
            for track in 0..<tracks {
                let isLeft = track % 2 == 0
                track_mixer_write(mixer, run, Int32(track), from, isLeft ? sound : silence, isLeft ? silence : sound, Int32(count))
            }
            track_mixer_commit(mixer, run, from + Int64(count))
        }

        func play(from first: Int64, at moment: Double, ahead: Int = 8192, outlet: Int32 = 0) -> Int32 {
            let run = track_mixer_new_run(mixer)
            XCTAssertGreaterThanOrEqual(run, 0)
            write(run, first: first, count: ahead)
            track_mixer_start(mixer, outlet, run, moment)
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
                                               moment + Double(done) / 44_100 / speed, speed)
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
        track_mixer_end(song.mixer, 0, 1 + 5000 / rate)
        track_mixer_end(song.mixer, 2, 1 + 5000 / rate)
        let old = song.render(5000, at: 1 + 3000 / rate), new = song.render(5000, at: 1 + 3000 / rate, outlet: 1)
        XCTAssertTrue(song.render(5000, at: 1 + 3000 / rate, outlet: 2).left.allSatisfy { $0 == 0 })
        XCTAssertEqual(old.left[1999], Song.sample(4999), accuracy: 1e-6)
        XCTAssertTrue(old.left[2256...].allSatisfy { $0 == 0 })
        XCTAssertTrue(new.left[..<2000].allSatisfy { $0 == 0 })
        XCTAssertEqual(new.left[2100], Song.sample(5100), accuracy: 1e-6)
        var left = [Float](repeating: 1, count: 64), right = left
        XCTAssertFalse(track_mixer_render(song.mixer, 0, &left, &right, 64, 2, 1), "nothing leaves there any more")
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

    func testKnowsWhenThereIsNothingToHear() {
        let song = Song(tracks: 1)
        XCTAssertTrue(track_mixer_has_nothing(song.mixer, 1))
        _ = song.play(from: 0, at: 1.01, outlet: 1)
        XCTAssertFalse(track_mixer_has_nothing(song.mixer, 1), "something is in the mail")
        XCTAssertTrue(track_mixer_has_nothing(song.mixer, 0))
        _ = song.render(200, at: 1, outlet: 1)
        XCTAssertFalse(track_mixer_has_nothing(song.mixer, 1), "it waits")
        _ = song.render(1000, at: 1.01, outlet: 1)
        track_mixer_stop(song.mixer)
        _ = song.render(100, at: 1.04, outlet: 1)
        XCTAssertFalse(track_mixer_has_nothing(song.mixer, 1), "it fades out")
        _ = song.render(512, at: 1.05, outlet: 1)
        XCTAssertTrue(track_mixer_has_nothing(song.mixer, 1))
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
        XCTAssertFalse(track_mixer_render(song.mixer, 0, &left, &right, 64, 2, 1), "silent")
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
        XCTAssertGreaterThan(track_mixer_room(song.mixer, run, &from), 30_000)
        XCTAssertEqual(from, 3072, "reading goes on where the sound is now")
        song.write(run, first: 0, count: 2000)
        let after = song.render(512, at: 1 + 3072 / rate)
        XCTAssertEqual(after.left[300], Song.sample(3372), accuracy: 1e-6)
    }

    func testSlowedDownItStillStartsOnTime() {
        let song = Song(tracks: 2)
        // At half speed half as many samples go into the same time.
        _ = song.play(from: 0, at: 1.02)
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
            XCTAssertFalse(track_mixer_render(song.mixer, 0, &left, &right, 512, moment, 1))
            XCTAssertTrue(left.allSatisfy { $0 == 0 })
        }
        XCTAssertEqual(song.render(1000, at: 1).left.firstIndex { $0 != 0 }, 441)
        // Once it plays, a block without the time just goes on.
        XCTAssertTrue(track_mixer_render(song.mixer, 0, &left, &right, 512, .nan, 1))
        XCTAssertEqual(left[100], Song.sample(659), accuracy: 1e-6)
    }

    /// Plays a steady tone for `seconds`. Block `k` takes `take(k)` frames and lasts `last(k)` seconds. Returns
    /// how far the sound ever got from the clock, in frames, and its biggest step from one sample to the next,
    /// measured by the tone's own. The block after a gap doesn't count: there the sound fades in.
    private func wander(seconds: Double, speed: Double = 1, take: (Int) -> Int, last: (Int) -> Double,
                        gap: (block: Int, length: Double)? = nil) -> (furthest: Double, step: Double) {
        let turn = 2 * Double.pi * 440 / rate
        let song = Song(tracks: 2) { Float(0.2 * sin(turn * Double($0))) }
        let run = song.play(from: 0, at: 1)
        var moment = 1.0, k = 0, furthest = 0.0, step = 0.0, before: Double?
        while moment < 1 + seconds {
            var from: Int64 = 0
            while track_mixer_room(song.mixer, run, &from) >= 4096 { song.write(run, first: 0, count: 4096) }
            var left = [Float](repeating: 0, count: take(k)), right = left
            _ = track_mixer_render(song.mixer, 0, &left, &right, Int32(left.count), moment, speed)
            XCTAssertEqual(left, right)
            // How many frames of song each frame that is heard stands for.
            let pace = last(k) * rate * speed / Double(left.count), due = (moment - 1) * rate * speed
            if k == 0 || k == gap?.block { before = nil }
            for (i, x) in left.enumerated() where k > 0 && k != gap?.block {
                furthest = max(furthest, abs(Double(x) - 0.2 * sin(turn * (due + Double(i) * pace))) / (0.2 * turn))
                if let before { step = max(step, abs(Double(x) - before) / (0.2 * turn)) }
                before = Double(x)
            }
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
            XCTAssertLessThan(result.furthest, 6)
            XCTAssertLessThan(result.step, 1.05, "no clicks")
        }
        // The same at a speed for which the blocks don't come out even.
        let slow = wander(seconds: 60, speed: 0.9, take: { _ in 922 }, last: { _ in 1024 / 44_100 })
        XCTAssertLessThan(slow.furthest, 6)
        XCTAssertLessThan(slow.step, 1.05)
    }

    func testSoundThatIsLeftOutIsNotMadeUpForLater() {
        // A busy phone drops 50 ms: the song goes on where it would have been.
        let result = wander(seconds: 3, take: { _ in 512 }, last: { _ in 512 / 44_100 }, gap: (100, 0.05))
        XCTAssertLessThan(result.furthest, 6)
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
