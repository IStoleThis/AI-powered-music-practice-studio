import XCTest
@testable import MusicPracticeCore

// What the app works out about a recorded song beyond its notes: beat and bars, chords, rhythm, how
// notes are played, chord shapes and tuning. Most tests make up what the models would say; the last
// one goes through everything with a real answer of the models to a short piece.

final class BeatReaderTests: XCTestCase {
    /// What the beat model says when beats are `gap` frames apart: 50 frames a second.
    private func votes(frames: Int, every gap: Double, from start: Double = 10, strength: Float = 5) -> [Float] {
        var result = [Float](repeating: -6, count: frames)
        var place = start
        while Int(place.rounded()) < frames {
            result[Int(place.rounded())] = strength
            place += gap
        }
        return result
    }

    private func gaps(_ values: [Double]) -> [Double] { zip(values.dropFirst(), values).map { $0 - $1 } }

    func testASpectrogramShowsATone() {
        let tone = (0..<22_050).map { Float(sin(2 * Double.pi * 440 * Double($0) / 22_050)) }
        let picture = BeatReader.spectrogram(tone)
        XCTAssertEqual(picture.count, 51 * 128, "50 frames a second")
        let row = Array(picture[(25 * 128)..<(26 * 128)])
        let loudest = row.indices.max { row[$0] < row[$1] }!
        // On the mel scale 440 Hz is 6.6, and 128 bands go from 0.45 (30 Hz) to 49.9 (11 kHz).
        XCTAssertEqual(Double(loudest), (6.6 - 0.45) / (49.9 - 0.45) * 129 - 1, accuracy: 1)
    }

    func testAListenJoinsItsStretches() throws {
        // A model that answers with the loudness of the lowest band must give that band back.
        let samples = (0..<(22_050 * 40)).map { Float(sin(Double($0) * Double($0) * 1e-6)) * 0.5 }
        let picture = BeatReader.spectrogram(samples), frames = picture.count / 128
        var sizes: [Int] = []
        let answers = try BeatReader.listen(to: samples, run: { input, count, beats, bars in
            sizes.append(count)
            for k in 0..<count {
                beats[k] = input[k * 128]
                bars[k] = -input[k * 128 + 5]
            }
        })
        XCTAssertGreaterThan(sizes.count, 2)
        XCTAssertLessThanOrEqual(sizes.max()!, BeatReader.chunk)
        XCTAssertEqual(answers.beats, (0..<frames).map { picture[$0 * 128] })
        XCTAssertEqual(answers.bars, (0..<frames).map { -picture[$0 * 128 + 5] })
    }

    func testThePulseIsSteadyWhereBeatsAreMissing() {
        var heard = votes(frames: 1500, every: 25)
        for missing in [160, 185, 210, 610, 1060] { heard[missing] = -6 }
        heard[347] = 1.5          // between two beats
        let beats = BeatReader.steadyBeats(heard)
        XCTAssertEqual(beats.count, 60)
        XCTAssertEqual(beats[0], 0.2, accuracy: 0.011)
        for gap in gaps(beats) { XCTAssertEqual(gap, 0.5, accuracy: 0.03) }
    }

    func testABeatOnASlopeStaysWhereItIs() {
        // The strongest frame near a beat may lie at the edge of where we look, next to a higher one.
        var heard = votes(frames: 1500, every: 25)
        heard.replaceSubrange(507..<514, with: [-4.5, -3, -1.5, 0, 1, 1.9, 2.7])
        for gap in gaps(BeatReader.steadyBeats(heard)) { XCTAssertEqual(gap, 0.5, accuracy: 0.07) }
    }

    func testFastSongsKeepTheirTempo() {
        // 230 beats a minute, as a jazz standard is counted.
        let beats = BeatReader.steadyBeats(votes(frames: 3000, every: 13.04))
        XCTAssertEqual(BeatGrid.tempoBPM(of: beats), 230, accuracy: 6)
        XCTAssertEqual(Double(beats.count), 2990 / 13.04, accuracy: 2)
    }

    func testBarsFollowTheVotes() {
        for (length, seconds) in [(3, 0.5), (4, 0.5), (5, 0.42), (7, 0.5)] {
            let gap = seconds * 50
            let outline = BeatReader.outline(BeatReader.Answers(beats: votes(frames: 3000, every: gap),
                                                                bars: votes(frames: 3000, every: gap * Double(length)))) { $0.map { _ in 0.4 } }
            XCTAssertEqual(Set(zip(outline.barStarts.dropFirst(), outline.barStarts).map { $0 - $1 }), [length])
            XCTAssertEqual(outline.barStarts.first, 0)
            XCTAssertEqual(outline.beatUnit, 4)
        }
    }

    func testHalfBarsBecomeWholeOnes() {
        // The model hears the start of a bar every two beats: written as 4/4, not 2/4.
        let answers = BeatReader.Answers(beats: votes(frames: 2000, every: 25), bars: votes(frames: 2000, every: 50))
        let starts = BeatReader.outline(answers) { $0.map { _ in 0.4 } }.barStarts
        XCTAssertEqual(Set(zip(starts.dropFirst(), starts).map { $0 - $1 }), [4])
    }

    func testFastBeatsAreEighthNotes() {
        // 7/8 is counted in eighth notes.
        let odd = BeatReader.outline(BeatReader.Answers(beats: votes(frames: 3000, every: 13), bars: votes(frames: 3000, every: 91))) {
            $0.map { _ in 0.4 }
        }
        XCTAssertEqual(odd.beatUnit, 8)
        XCTAssertEqual(Set(zip(odd.barStarts.dropFirst(), odd.barStarts).map { $0 - $1 }), [7])
        // 6/8 in two slow beats.
        let compound = BeatReader.outline(BeatReader.Answers(beats: votes(frames: 3000, every: 14), bars: votes(frames: 3000, every: 84))) {
            $0.map { _ in 0.4 }
        }
        XCTAssertEqual(compound.beatUnit, 4)
        XCTAssertEqual(BeatGrid.tempoBPM(of: compound.beats), 60 * 50 / 42.0, accuracy: 2)
    }
}

final class ChordReaderTests: XCTestCase {
    func testTheSpectrogramHasTwoBinsForEverySemitone() {
        let tone = (0..<44_100).map { Float(sin(2 * Double.pi * 110 * Double($0) / 22_050)) }
        let picture = ChordReader.spectrogram(tone)
        XCTAssertEqual(picture.count, (44_100 / 2048 + 1) * 144)
        let row = Array(picture[(10 * 144)..<(11 * 144)])
        // From C1 up to A2: 21 semitones.
        XCTAssertEqual(row.indices.max { row[$0] < row[$1] }, 42)
    }

    /// Votes for a list of chords, each for a number of frames.
    private func answers(_ parts: [(root: Int, quality: SongChord.Quality, frames: Int)]) -> ChordReader.Answers {
        var votes: [Float] = []
        for part in parts {
            var row = [Float](repeating: 0, count: 170)
            row[part.root * 14 + ChordReader.qualities.firstIndex(of: part.quality)!] = 8
            for _ in 0..<part.frames { votes += row }
        }
        return ChordReader.Answers(votes: votes)
    }

    func testChordsChangeOnBeats() {
        // C major for 43 frames (4 s), one stray answer, the rest of G minor seventh.
        let heard = answers([(0, .major, 20), (6, .augmented, 1), (0, .major, 22), (7, .minorSeventh, 43)])
        let beats = (0...16).map { Double($0) * 0.5 }
        let changes = ChordReader.change(at: beats, heard)
        XCTAssertEqual(changes.indices.max { changes[$0] < changes[$1] }, 8)
        let chords = ChordReader.chords(beats: beats, barStarts: [0, 4, 8, 12, 16], heard)
        XCTAssertEqual(chords.map { $0.name(in: MusicalKey(tonic: 0, mode: .major)) }, ["C", "Gm7"])
        XCTAssertEqual(chords.map(\.start), [0, 4])
        XCTAssertEqual(chords.map(\.end), [4, 8])
        XCTAssertEqual(SongChord.at(3.97, in: chords)?.root, 7, "a strum may come a little early")
        XCTAssertNil(SongChord.at(9, in: chords))
    }

    func testChordNamesFollowTheKey() {
        func names(_ roots: [Int], _ quality: SongChord.Quality, in key: MusicalKey) -> [String] {
            roots.map { SongChord(start: 0, end: 1, root: $0, quality: quality).name(in: key) }
        }
        XCTAssertEqual(names([3, 8, 10], .major, in: MusicalKey(tonic: 0, mode: .major)), ["E♭", "A♭", "B♭"], "borrowed from minor")
        XCTAssertEqual(names([1, 6, 8], .minor, in: MusicalKey(tonic: 4, mode: .major)), ["C♯m", "F♯m", "G♯m"])
        XCTAssertEqual(names([3, 10], .major, in: MusicalKey(tonic: 7, mode: .major)), ["E♭", "B♭"])
        XCTAssertEqual(names([8], .diminishedSeventh, in: MusicalKey(tonic: 9, mode: .minor)), ["G♯dim7"])
        XCTAssertEqual(names([10, 3], .major, in: MusicalKey(tonic: 5, mode: .major)), ["B♭", "E♭"])
        XCTAssertEqual(names([11], .halfDiminished, in: MusicalKey(tonic: 9, mode: .minor)), ["Bm7♭5"])
    }

    func testTheKeyComesFromTheChords() throws {
        func key(_ chords: [(Int, SongChord.Quality)]) throws -> MusicalKey {
            let list = chords.enumerated().map { SongChord(start: Double($0.offset) * 2, end: Double($0.offset + 1) * 2, root: $0.element.0, quality: $0.element.1) }
            return try XCTUnwrap(KeyDetector.estimate(chords: list)).key
        }
        XCTAssertEqual(try key([(0, .major), (7, .major), (9, .minor), (5, .major), (0, .major)]), MusicalKey(tonic: 0, mode: .major))
        XCTAssertEqual(try key([(9, .minor), (2, .minor), (4, .seventh), (9, .minor)]), MusicalKey(tonic: 9, mode: .minor))
        XCTAssertEqual(try key([(4, .minor), (0, .major), (7, .major), (2, .major), (4, .minor)]), MusicalKey(tonic: 4, mode: .minor))
        XCTAssertNil(KeyDetector.estimate(chords: []))
    }
}

final class RhythmReaderTests: XCTestCase {
    private let beats = (0..<24).map { 1 + Double($0) * 0.5 }

    /// Single notes at places in beats, played a little unevenly and `late` seconds behind the beat.
    private func played(_ places: [Double], late: Double = 0, uneven: Double = 0.006) -> [RhythmReader.Strum] {
        places.enumerated().map { index, place -> RhythmReader.Strum in
            let slip = index % 3 == 0 ? uneven : index % 3 == 1 ? -uneven : 0
            return strum(1 + place * 0.5 + late + slip, [50 + index % 5])
        }
    }

    private func strum(_ time: Double, _ pitches: [Int], certainty: Double = 0.95) -> RhythmReader.Strum {
        RhythmReader.Strum(moment: time, pitches: PitchSet(pitches), certainty: certainty, noteCount: pitches.count)
    }

    private func ticks(_ places: [Double]) -> [Int] { places.map { Int(($0 * 24).rounded()) } }

    /// The same places in every one of some beats.
    private func every(_ beats: Range<Int>, _ inside: [Double]) -> [Double] {
        var places: [Double] = []
        for beat in beats { places += inside.map { Double(beat) + $0 } }
        return places
    }

    private let eighths = [0, 0.5], thirds = [0, 1 / 3.0, 2 / 3.0]

    func testEighthsAndSixteenths() {
        let places = every(0..<8, eighths) + every(8..<12, [0, 0.25, 0.5, 0.75])
        // A guitarist who is 40 ms behind the beat still plays eighth notes.
        let reading = RhythmReader.read(played(places, late: 0.04), beats: beats)
        XCTAssertEqual(reading.ticks, ticks(places))
        XCTAssertEqual(reading.swing, 0)
        XCTAssertFalse(reading.isCompound)
        XCTAssertEqual(reading.beats[4], 3.04, accuracy: 0.02, "the pulse is lined up with the guitar")
    }

    func testTripletsAmongEighths() {
        let places = every(0..<9, eighths) + every(9..<10, thirds) + [10, 11]
        let reading = RhythmReader.read(played(places), beats: beats)
        XCTAssertEqual(reading.ticks, ticks(places))
        XCTAssertFalse(reading.isCompound)
    }

    func testSwungEighthsAreWrittenEven() {
        let written = every(0..<14, eighths), swung = every(0..<14, [0, 0.66])
        let reading = RhythmReader.read(played(swung), beats: beats)
        XCTAssertEqual(reading.ticks, ticks(written))
        XCTAssertEqual(reading.swing, 0.66, accuracy: 0.03)
    }

    func testBeatsThatAlwaysSplitInThree() {
        let places = every(0..<12, thirds)
        let reading = RhythmReader.read(played(places), beats: beats)
        XCTAssertTrue(reading.isCompound)
        XCTAssertEqual(reading.ticks, ticks(places))
        // Unless the player says it is 4/4: then they are triplets.
        let twos = RhythmReader.read(played(places), beats: beats, feel: .twos)
        XCTAssertFalse(twos.isCompound)
        XCTAssertEqual(twos.ticks, ticks(places))
    }

    func testStraightFeelHasNoTriplets() {
        let places = every(0..<12, thirds)
        XCTAssertTrue(RhythmReader.read(played(places), beats: beats, feel: .straight).ticks.allSatisfy { $0! % 3 == 0 })
    }

    func testVeryFewNotes() {
        XCTAssertEqual(RhythmReader.read([], beats: beats).ticks, [])
        XCTAssertEqual(RhythmReader.read([strum(1.5, [50]), strum(2.26, [50])], beats: beats).ticks, [24, 60])
        XCTAssertEqual(RhythmReader.read([strum(3, [50])], beats: []).ticks, [0])
    }

    // What a recording is full of: strums noticed twice, notes that aren't there, sloppy moments. Written
    // down as they are, the guitar would rush for a moment.

    private let song = (0..<20).flatMap { beat in [0, 0.5].map { Double(beat) + $0 } }

    func testAStrumHeardTwiceIsOneStrum() {
        let chord = [45, 52, 57]
        var strums = song.map { strum(1 + $0 * 0.5, chord) }
        // One comes again 80 ms later, and of another the high strings were noticed too early.
        strums.insert(strum(strums[9].moment + 0.08, [52], certainty: 0.6), at: 10)
        strums.insert(strum(strums[21].moment - 0.075, [64, 69], certainty: 0.6), at: 21)
        let reading = RhythmReader.read(strums, beats: beats)
        var written = ticks(song).map(Optional.some)
        written.insert(written[9], at: 10)
        written.insert(written[21], at: 21)
        XCTAssertEqual(reading.ticks, written)
    }

    func testFastNotesStay() {
        // Sixteenths, 125 ms apart, on one string: as close together as strums that are heard twice.
        let places = song.prefix(20) + every(10..<12, [0, 0.25, 0.5, 0.75]) + song.dropFirst(24)
        let strums = places.map { strum(1 + $0 * 0.5, [40]) }
        XCTAssertEqual(RhythmReader.read(strums, beats: beats).ticks, ticks(Array(places)))
    }

    func testASloppyMomentIsNoTriplet() {
        // In a straight song one off-beat comes 55 ms late, almost where the last third of a triplet would be.
        var strums = song.map { strum(1 + $0 * 0.5, [40, 47]) }
        strums[13].moment += 0.055
        XCTAssertEqual(RhythmReader.read(strums, beats: beats).ticks, ticks(song))
        // Real triplets, all three of them there, are still written as such.
        let places = song.prefix(20) + every(10..<12, thirds) + song.dropFirst(24)
        XCTAssertEqual(RhythmReader.read(places.map { strum(1 + $0 * 0.5, [40, 47]) }, beats: beats).ticks, ticks(Array(places)))
    }

    func testDoubtfulNotesAtOddMomentsAreLeftOut() {
        let quarters = (0..<20).map(Double.init)
        var strums = quarters.map { strum(1 + $0 * 0.5, [40, 47]) }
        strums.insert(strum(strums[7].moment + 0.17, [71], certainty: 0.42), at: 8)
        let reading = RhythmReader.read(strums, beats: beats)
        XCTAssertNil(reading.ticks[8])
        XCTAssertEqual(reading.ticks.compactMap { $0 }, ticks(quarters))
        // On the beat it may stay.
        let melody = quarters.map { strum(1 + $0 * 0.5, $0 == 7 ? [71] : [40, 47], certainty: $0 == 7 ? 0.42 : 0.95) }
        XCTAssertEqual(RhythmReader.read(melody, beats: beats).ticks, ticks(quarters))
    }

    func testStringsThatAreHammeredAreNotJoined() {
        var strums = song.map { strum(1 + $0 * 0.5, [57]) }
        var hammered = strum(strums[14].moment + 0.125, [59], certainty: 0.5)
        hammered.isPicked = false
        strums.insert(hammered, at: 15)
        XCTAssertEqual(RhythmReader.read(strums, beats: beats).ticks[15], 7 * 24 + 6)
    }

    func testManyNotesDontTakeLong() {
        // Five minutes of sixteenths at 120, somewhat untidy.
        let beats = (0..<600).map { 1 + Double($0) * 0.5 }
        let strums = (0..<2400).map { strum(1 + Double($0) * 0.125 + Double($0 * 7919 % 21 - 10) / 1000, [40 + $0 % 5], certainty: 0.7) }
        let started = Date()
        let reading = RhythmReader.read(strums, beats: beats)
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
        XCTAssertEqual(reading.ticks, (0..<2400).map { $0 * 6 })
    }
}

final class EvenPulseTests: XCTestCase {
    private func tempos(_ beats: [Double]) -> [Double] { zip(beats.dropFirst(), beats).map { 60 / ($0 - $1) } }

    func testUntidyBeatsGetOneTempo() {
        // 144 beats a minute, found in steps of 20 ms as the beat model does.
        let found = (0..<200).map { (beat: Int) -> Double in
            let exact = 0.7 + Double(beat) * 60 / 144
            return (exact * 50).rounded() / 50
        }
        XCTAssertGreaterThan(tempos(found).max()! - tempos(found).min()!, 5)
        let even = EvenPulse.level(found)
        for tempo in tempos(even) { XCTAssertEqual(tempo, 144, accuracy: 1) }
        for (a, b) in zip(even, found) { XCTAssertEqual(a, b, accuracy: 0.02) }
    }

    func testARealChangeOfTempoStays() {
        var beats = [1.0]
        for k in 1..<120 { beats.append(beats[k - 1] + (k < 60 ? 0.5 : 0.44)) }
        let even = EvenPulse.level(beats.enumerated().map { $0.element + ($0.offset % 2 == 0 ? 0.008 : -0.008) })
        for (a, b) in zip(even, beats) { XCTAssertEqual(a, b, accuracy: 0.015) }
        XCTAssertEqual(tempos(even)[40], 120, accuracy: 1)
        XCTAssertEqual(tempos(even)[80], 60 / 0.44, accuracy: 1.2)
    }

    func testAWildBeatIsPutInPlace() {
        var beats = (0..<60).map { 2 + Double($0) * 0.264 }
        beats[31] += 0.225          // almost on the next one
        let even = EvenPulse.level(beats)
        for (number, beat) in even.enumerated() { XCTAssertEqual(beat, 2 + Double(number) * 0.264, accuracy: 0.012) }
    }

    func testItLinesUpWithWhatIsPlayed() {
        let beats = (0..<40).map { 1 + Double($0) * 0.5 }
        let places = (0..<39).flatMap { beat in
            [0, 0.5].map { EvenPulse.Place(time: 1.03 + (Double(beat) + $0) * 0.5, beat: beat, fraction: $0) }
        }
        let even = EvenPulse.level(beats, places: places, trust: 0.5, pull: 0.5)
        XCTAssertEqual(even[20], 11.02, accuracy: 0.004)
        XCTAssertEqual(EvenPulse.level([1, 2]), [1, 2])
    }
}

final class StrumShapesTests: XCTestCase {
    private func choose(_ strums: [[Int]], tuning: Tuning = .standard, chords: [SongChord] = []) -> [StrumShapes.Choice?] {
        let heard = strums.enumerated().map { index, notes in
            StrumShapes.Strum(time: Double(index), heard: Dictionary(uniqueKeysWithValues: notes.map { ($0, 2) }))
        }
        return StrumShapes.choose(heard, tuning: tuning.midi, chords: chords, reaching: false) { _, _ in (-1.2, false) }
    }

    func testStrumsAreTheChordsFromTheLibrary() {
        let choices = choose([[43, 47, 50, 55, 59, 67], [48, 52, 55, 60, 64], [40, 47, 52, 55, 59, 64], [41, 48, 53, 57, 60, 65]])
        XCTAssertEqual(choices.map { $0?.shape.name }, ["G", "C", "Em", "F"])
        XCTAssertEqual(choices[0]?.shape.frets, [3, 2, 0, 0, 0, 3])
        XCTAssertEqual(choices[3]?.shape.fingers, [1, 3, 4, 2, 1, 1])
    }

    func testPartOfAChordKeepsItsShape() {
        // An upstroke only reaches the thin strings of the G it belongs to.
        let choices = choose([[43, 47, 50, 55, 59, 67], [55, 59, 67], [43, 47, 50, 55, 59, 67]])
        XCTAssertEqual(choices.map { $0?.shape.name }, ["G", "G", "G"])
        XCTAssertEqual(choices[1]?.strings, 3...5)
    }

    func testPowerChordsInDroppedTuning() {
        let choice = choose([[38, 45, 50], [41, 48, 53]], tuning: .dropD)
        XCTAssertEqual(choice.map { $0?.shape.frets.prefix(3).map { $0 ?? -1 } }, [[0, 0, 0], [3, 3, 3]], "one finger is enough")
        XCTAssertEqual(choice[1]?.shape.name, "F5")
    }

    func testAShapeIsNamedAfterItsSound() throws {
        let g = try XCTUnwrap(ChordShape.all.first { $0.name == "G" })
        XCTAssertEqual(g.name(shift: -1, in: MusicalKey(tonic: 6, mode: .major)), "F♯")
        let slash = try XCTUnwrap(ChordShape.all.first { $0.name == "D/F♯" })
        XCTAssertEqual(slash.name(shift: -2, in: MusicalKey(tonic: 5, mode: .major)), "C/E")
        XCTAssertEqual(slash.name(shift: 0, in: MusicalKey(tonic: 7, mode: .major)), "D/F♯")
    }

    func testAChordPickedStringByStringIsHeld() {
        // C major, one string after the other, all ringing on.
        let pitches = [48, 52, 55, 60, 64, 60, 55, 52]
        let groups = pitches.enumerated().map { index, midi in
            [StrumShapes.Picked(midi: midi, start: Double(index) * 0.25, end: Double(index) * 0.25 + 1, isFree: true)]
        }
        let chord = SongChord(start: 0, end: 2, root: 0, quality: .major)
        let held = StrumShapes.held(groups, chords: [chord], tuning: Tuning.standard.midi)
        XCTAssertEqual(held.map(\.string), [1, 2, 3, 4, 5, 4, 3, 2])
        XCTAssertEqual(Set(held.map(\.shape.name)), ["C"])
        // The same notes one by one are a melody.
        let melody = groups.map { [StrumShapes.Picked(midi: $0[0].midi, start: $0[0].start, end: $0[0].start + 0.24, isFree: true)] }
        XCTAssertTrue(StrumShapes.held(melody, chords: [chord], tuning: Tuning.standard.midi).isEmpty)
    }

    private final class Struck: StruckNote {
        let midi: Int, start: Double, isPicked: Bool
        var end: Double
        init(_ midi: Int, _ start: Double, isPicked: Bool = true) {
            self.midi = midi
            self.start = start
            self.isPicked = isPicked
            end = start + 0.4
        }
    }

    func testSlowStrumsAreOneStrum() {
        func groups(_ notes: [Struck]) -> [[Int]] { StrumShapes.struckTogether(notes).map { $0.map(\.midi) } }
        XCTAssertEqual(groups([Struck(40, 0), Struck(47, 0.02), Struck(52, 0.045), Struck(56, 0.07)]), [[40, 47, 52, 56]])
        // One string wasn't heard: the gap is longer, but it goes on in the same direction.
        XCTAssertEqual(groups([Struck(40, 0), Struck(47, 0.02), Struck(59, 0.1), Struck(64, 0.12)]), [[40, 47, 59, 64]])
        // The same strings noticed again a moment later.
        XCTAssertEqual(groups([Struck(40, 0), Struck(47, 0.01), Struck(52, 0.02), Struck(47, 0.1)]), [[40, 47, 52]])
        // Fast single notes, and a hammer-on.
        XCTAssertEqual(groups([Struck(40, 0), Struck(43, 0.09), Struck(45, 0.18)]), [[40], [43], [45]])
        XCTAssertEqual(groups([Struck(40, 0), Struck(42, 0.05, isPicked: false)]), [[40], [42]])
    }

    func testTuningsAreHeardFromTheLowestNotes() {
        func notes(_ pitches: [Int]) -> [NoteReader.Note] {
            pitches.enumerated().map { NoteReader.Note(midi: $0.element, startFrame: $0.offset * 40, endFrame: $0.offset * 40 + 38, amplitude: 0.8, certainty: 0.95) }
        }
        func find(_ pitches: [Int]) -> String { TuningFinder.find(notes(Array(repeating: pitches, count: 8).flatMap { $0 }), chords: []).name }
        XCTAssertEqual(find([40, 45, 47, 52]), "Standard")
        XCTAssertEqual(find([39, 44, 49, 46]), "Half step down")
        XCTAssertEqual(find([38, 45, 50, 41]), "Drop D")
        XCTAssertEqual(find([36, 43, 48, 39]), "Drop C")
        XCTAssertEqual(find([]), "Standard")
    }
}

final class FingeringDetailTests: XCTestCase {
    private typealias Playing = GuitarFingering.Playing

    private func line(_ pitches: [Int], _ playing: [Playing]) -> [GuitarFingering.ChordInput] {
        zip(pitches, playing).enumerated().map { index, note in
            GuitarFingering.ChordInput(pitches: [note.0], weights: [0.8], time: Double(index) * 0.25, playing: [note.1])
        }
    }

    func testAHammerOnStaysOnItsString() {
        // B3 to E4: apart, the second would be the open high string.
        let slurred = GuitarFingering.assign(line([59, 64], [Playing(), Playing(source: 0)])).compactMap { $0[0] }
        XCTAssertEqual(slurred[0].string, slurred[1].string)
    }

    func testBendsAreFretted() throws {
        let bent = try XCTUnwrap(GuitarFingering.assign(line([64], [Playing(bend: 2)]))[0][0])
        XCTAssertGreaterThan(bent.fret, 2)
        XCTAssertGreaterThan(bent.string, 1)
    }

    func testARingingStringIsLeftAlone() {
        // D3 rings on under F3: not on the same string.
        let positions = GuitarFingering.assign(line([50, 53], [Playing(), Playing(ringing: [0])])).compactMap { $0[0] }
        XCTAssertNotEqual(positions[0].string, positions[1].string)
    }

    func testOneFingerForEveryFret() {
        // A scale at the fifth fret on string 3 and 2, with a slide up to the ninth fret at the end.
        let places = [(3, 5), (3, 7), (4, 5), (4, 6), (4, 8), (3, 7), (3, 9)]
        let positions = places.map { [Optional(GuitarFingering.Position(string: $0.0, fret: $0.1))] }
        var playing = places.map { _ in Playing() }
        playing[6] = Playing(source: 0, isSlid: true)
        let inputs = line(places.map { GuitarFingering.standardTuning[$0.0] + $0.1 }, playing)
        let fingers = GuitarFingering.fingers(for: inputs, positions: positions, known: places.map { _ in [nil] }).map { $0[0] }
        XCTAssertEqual(fingers, [1, 3, 1, 2, 4, 3, 3], "the sliding finger goes along")
        // Open strings need no finger, and known fingers are kept.
        let open = [[Optional(GuitarFingering.Position(string: 0, fret: 0))], [Optional(GuitarFingering.Position(string: 0, fret: 3))]]
        XCTAssertEqual(GuitarFingering.fingers(for: line([40, 43], [Playing(), Playing()]), positions: open, known: [[nil], [2]]), [[nil], [2]])
    }
}

final class PitchGestureTests: XCTestCase {
    /// 86 frames a second.
    private func path(_ seconds: Double, _ pitch: (Double) -> Double) -> [Double] {
        (0..<Int(seconds * 86)).map { pitch(Double($0) / 86) }
    }

    func testBends() {
        /// From 0 to 1 within a tenth of a second.
        func rise(_ time: Double, from start: Double) -> Double { min(1, max(0, (time - start) / 0.1)) }
        let bend = PitchGesture.read(path(0.8) { 62 + 2 * rise($0, from: 0.05) }, midi: 62)
        XCTAssertEqual(bend.gesture.bend, 2)
        XCTAssertFalse(bend.gesture.isReleased)
        XCTAssertEqual(bend.fretted, 62)
        let half = PitchGesture.read(path(0.8) { 62 + rise($0, from: 0.05) }, midi: 62)
        XCTAssertEqual(half.gesture.bend, 1)
        let release = PitchGesture.read(path(1) { 62 + 2 * (rise($0, from: 0.05) - rise($0, from: 0.55)) }, midi: 62)
        XCTAssertEqual(release.gesture.bend, 2)
        XCTAssertTrue(release.gesture.isReleased)
    }

    func testVibratoAndPlainNotes() {
        let shaken = PitchGesture.read(path(1) { 64 + ($0 < 0.15 ? 0 : 0.35 * sin(2 * .pi * 5.5 * $0)) }, midi: 64)
        XCTAssertTrue(shaken.gesture.hasVibrato)
        XCTAssertEqual(shaken.gesture.bend, 0)
        let plain = PitchGesture.read(path(1) { _ in 64.04 }, midi: 64)
        XCTAssertEqual(plain.gesture, PitchGesture())
    }
}

final class DecisionTreesTests: XCTestCase {
    func testReadingAndVoting() throws {
        // One tree: is value 1 at most 0.5? Then 2, otherwise -1. On top of a base vote of 0.25.
        var bytes: [UInt8] = [1, 0, 1, 0]
        func add(_ value: Float) { withUnsafeBytes(of: value.bitPattern.littleEndian) { bytes += $0 } }
        add(0.25)
        bytes += [3, 0]
        bytes += [1, 2]; add(0.5)
        bytes += [255, 0]; add(2)
        bytes += [255, 0]; add(-1)
        let trees = try XCTUnwrap(DecisionTrees(base64: Data(bytes).base64EncodedString()))
        XCTAssertEqual(trees.votes([9, 0.5]), [2.25])
        XCTAssertEqual(trees.votes([9, 0.6]), [-0.75])
        XCTAssertEqual(trees.probability([9, 0.5]), 1 / (1 + exp(-2.25)), accuracy: 1e-9)
        XCTAssertNil(DecisionTrees(base64: Data(bytes.dropLast(3)).base64EncodedString()), "cut short")
        XCTAssertNil(DecisionTrees(base64: "not trees"))
    }

    func testTheTrainedOnesAreComplete() {
        XCTAssertEqual(TrainedTrees.noteJudge.classCount, 1)
        XCTAssertEqual(TrainedTrees.noteStarts.classCount, 4)
        XCTAssertEqual(TrainedTrees.palmMutes.classCount, 1)
        XCTAssertEqual(TrainedTrees.noteStarts.probabilities(Array(repeating: 1, count: 21)).reduce(0, +), 1, accuracy: 1e-9)
    }
}

/// Bars, signs and chord names of a song's score.
final class ScoreDetailTests: XCTestCase {
    /// Two beats a second from 1 s.
    private let beats = (0..<64).map { 1 + Double($0) * 0.5 }

    private func note(_ midi: Int, _ beat: Double, _ length: Double = 1, _ technique: [String]? = nil, amplitude: Double = 0.8) -> DetectedNote {
        DetectedNote(midi: midi, start: 1 + beat * 0.5, end: 1 + (beat + length) * 0.5 - 0.02, amplitude: amplitude, technique: technique)
    }

    private func song(_ notes: [DetectedNote], barStarts: [Int]? = Array(stride(from: 0, to: 64, by: 4)), chords: [SongChord]? = nil,
                      key: MusicalKey = MusicalKey(tonic: 7, mode: .major)) -> GuitarTranscription {
        var result = GuitarTranscription(sourceFileName: "guitar.wav", notes: notes, beats: beats, detectedKey: key, keyConfidence: 0.9,
                                         detectedBeatsPerBar: 4, detectedBarOffset: 0)
        result.barStarts = barStarts
        result.chords = chords
        result.detectedTuning = Tuning.standard.midi
        return result
    }

    private func build(_ transcription: GuitarTranscription) -> ScoreDocument {
        ScoreBuilder.build(transcription, title: "Test", songDuration: 40)
    }

    /// Every bar holds exactly what its time signature says, and time only goes forward.
    private func check(_ document: ScoreDocument, _ what: String = "", file: StaticString = #filePath, line: UInt = #line) {
        var last = -Double.infinity
        for (index, bar) in document.bars.enumerated() {
            let total = bar.beats.reduce(0.0) { sum, beat in
                let tuplet = beat.tuplet.map { Double($0[1]) / Double($0[0]) } ?? 1
                return sum + 4 / Double(beat.duration) * (beat.dots == 1 ? 1.5 : 1) * tuplet
            }
            let meter = bar.meter ?? [document.beatsPerBar, document.beatUnit]
            XCTAssertEqual(total, Double(meter[0]) * 4 / Double(meter[1]), accuracy: 1e-9, "\(what) bar \(index)", file: file, line: line)
            for beat in bar.beats {
                XCTAssertGreaterThan(beat.time, last, "\(what) bar \(index)", file: file, line: line)
                last = beat.time
                XCTAssertLessThan(beat.time, bar.end, file: file, line: line)
                XCTAssertEqual(Set(beat.notes.map(\.string)).count, beat.notes.count, "one note on a string", file: file, line: line)
            }
            XCTAssertEqual(bar.sync.first?.time, bar.start, file: file, line: line)
        }
    }

    func testBarsMayDiffer() {
        let document = build(song((0..<18).map { note(55 + $0 % 5, Double($0)) }, barStarts: [0, 4, 8, 10, 14, 17, 21]))
        XCTAssertEqual(document.bars.map { $0.meter ?? [] }, [[4, 4], [4, 4], [2, 4], [4, 4], [3, 4], [4, 4]])
        XCTAssertEqual([document.beatsPerBar, document.beatUnit], [4, 4])
        XCTAssertTrue(document.countingHints.contains { $0.contains("changes") })
        check(document)
    }

    func testSevenEight() {
        // The beats are eighth notes, a quarter of a second apart.
        var odd = song((0..<28).map { note(50 + $0 % 7, Double($0) * 0.5, 0.5) })
        odd.beats = (0..<60).map { 1 + Double($0) * 0.25 }
        odd.barStarts = [0, 7, 14, 21, 28]
        odd.beatUnit = 8
        let document = build(odd)
        XCTAssertEqual(document.bars.map { $0.meter ?? [] }, Array(repeating: [7, 8], count: 4))
        XCTAssertEqual(document.bars[0].groups, [2, 2, 3])
        XCTAssertEqual(document.bars[1].beats.map(\.duration), Array(repeating: 8, count: 7))
        XCTAssertEqual(document.bars[1].start, 1 + 7 * 0.25, accuracy: 1e-3)
        XCTAssertEqual(document.tempo, 120)
        XCTAssertEqual(document.countingHints, ["7/8: count the eighth notes in groups, ONE two, ONE two, ONE two three."])
        check(document)
        // Moving the bar lines goes by eighth notes.
        odd.settings.barOffset = 1
        XCTAssertEqual(build(odd).bars[1].start, 1.25, accuracy: 1e-3)
        check(build(odd))
    }

    func testTwelveEight() {
        var notes: [DetectedNote] = []
        for index in 0..<36 { notes.append(note(52 + index % 3 * 3, Double(index) / 3, 1 / 3.0)) }
        let document = build(song(notes))
        XCTAssertEqual(document.bars.map { $0.meter ?? [] }, Array(repeating: [12, 8], count: 3))
        XCTAssertEqual(document.bars[0].beats.map(\.duration), Array(repeating: 8, count: 12))
        XCTAssertNil(document.bars[0].beats[0].tuplet)
        XCTAssertEqual(document.tempo, 180, "in quarter notes")
        check(document)
        // The same as 4/4 has triplets.
        var common = song(notes)
        common.settings.meter = [4, 4]
        let triplets = build(common)
        XCTAssertEqual(triplets.bars[0].beats.map(\.tuplet), Array(repeating: [3, 2], count: 12))
        XCTAssertTrue(triplets.countingHints.contains { $0.contains("small 3") })
        check(triplets)
    }

    func testChordNamesStandWhereChordsBegin() {
        let chords = [SongChord(start: 0, end: 3, root: 7, quality: .major), SongChord(start: 3, end: 4, root: 4, quality: .minor),
                      SongChord(start: 4, end: 5, root: 4, quality: .minor), SongChord(start: 5, end: 7, root: 10, quality: .major)]
        let notes = (0..<12).map { note(55, Double($0)) }
        var transcription = song(notes, chords: chords)
        func names(_ document: ScoreDocument) -> [[String]] { document.bars.map { $0.beats.map { $0.chord ?? "" } } }
        XCTAssertEqual(names(build(transcription)), [["G", "", "", ""], ["Em", "", "", ""], ["B♭", "", "", ""]])
        transcription.settings.hidesChordNames = true
        XCTAssertEqual(Set(names(build(transcription)).joined()), [""])
    }

    func testSignsForHowNotesArePlayed() {
        let notes = [note(57, 0, 1), note(59, 1, 1, ["legato"]), note(62, 2, 1), note(64, 3, 1, ["slide"]),
                     note(67, 4, 2, ["bend", "vibrato"]), note(40, 6, 1, ["palmMute"]), note(40, 7, 6, ["palmMute"])]
        var transcription = song(notes)
        let document = build(transcription)
        let written = document.bars.flatMap { $0.beats.flatMap(\.notes) }
        XCTAssertEqual(written.prefix(7).map { $0.technique ?? [] }, [[], ["legato"], [], ["slide"], ["bend", "vibrato"], ["palmMute"], ["palmMute"]])
        XCTAssertEqual(written[0].string, written[1].string)
        XCTAssertEqual(written[2].string, written[3].string)
        XCTAssertGreaterThan(written[4].fret, 0)
        XCTAssertTrue(written.dropFirst(7).allSatisfy { $0.tied && $0.technique == ["palmMute"] }, "a long note keeps its sign")
        check(document)
        transcription.settings.hidesTechniques = true
        XCTAssertTrue(build(transcription).bars.allSatisfy { $0.beats.allSatisfy { $0.notes.allSatisfy { $0.technique == nil } } })
    }

    func testStrumsGetStrokesShapesAndFingers() throws {
        // Down on the beat, up in between: the strings are a hundredth of a second apart.
        var notes: [DetectedNote] = []
        for beat in 0..<8 {
            let chord = beat < 4 ? [43, 47, 50, 55, 59, 67] : [48, 52, 55, 60, 64]
            for (order, midi) in chord.enumerated() {
                notes.append(DetectedNote(midi: midi, start: 1 + Double(beat) * 0.5 + Double(order) * 0.01, end: 1.24 + Double(beat) * 0.5, amplitude: 0.8))
            }
            for (order, midi) in chord.suffix(3).reversed().enumerated() {
                notes.append(DetectedNote(midi: midi, start: 1.25 + Double(beat) * 0.5 + Double(order) * 0.01, end: 1.49 + Double(beat) * 0.5, amplitude: 0.6))
            }
        }
        let document = build(song(notes))
        XCTAssertEqual(document.bars[0].beats.map(\.pick), Array(repeating: ["down", "up"], count: 4).flatMap { $0 })
        XCTAssertEqual(document.shapes?.map(\.name), ["G", "C"])
        let first = document.bars[0].beats[0].notes.sorted { $0.string < $1.string }
        XCTAssertEqual(first.map(\.fret), [3, 2, 0, 0, 0, 3])
        XCTAssertEqual(first.map(\.finger), [2, 1, nil, nil, nil, 3])
        XCTAssertTrue(document.countingHints.contains { $0.contains("strum down") })
        check(document)
    }

    func testRingingNotesSaySo() {
        let picked = (0..<16).map { note([48, 55, 60, 64][$0 % 4], Double($0) * 0.5, 2) }
        let document = build(song(picked, chords: [SongChord(start: 1, end: 5, root: 0, quality: .major)]))
        let written = document.bars[0].beats.flatMap(\.notes)
        XCTAssertTrue(written.allSatisfy { $0.technique == ["letRing"] })
        XCTAssertEqual(written.prefix(4).map(\.fret), [3, 0, 1, 0], "the hand holds a C")
        check(document)
    }

    func testAnotherTuning() {
        let notes = (0..<8).map { note($0 % 2 == 0 ? 38 : 45, Double($0)) }
        var transcription = song(notes)
        transcription.detectedTuning = Tuning.dropD.midi
        let low = build(transcription)
        XCTAssertEqual(low.tuningName, "Drop D")
        XCTAssertEqual(low.tuning.last, 38)
        XCTAssertEqual(low.bars[0].beats[0].notes.map(\.fret), [0])
        // In standard tuning the low D can only be played an octave higher.
        transcription.settings.tuning = Tuning.standard.midi
        let standard = build(transcription)
        XCTAssertNil(standard.tuningName)
        XCTAssertEqual(standard.bars[0].beats[0].notes.map(\.midi), [50])
        XCTAssertEqual(standard.noteCount, 8)
    }

    func testTheLastNoteNeedsNoBarOfItsOwn() {
        // It rings an eighth note into the next bar.
        XCTAssertEqual(build(song([note(60, 0, 3), note(62, 3, 1.5)])).bars.count, 1)
        XCTAssertEqual(build(song([note(60, 0, 3), note(62, 3, 3)])).bars.count, 2)
    }

    func testHalfAndDoubleTime() {
        let notes = (0..<16).map { note(55, Double($0)) }
        for (multiplier, tempo, count) in [(0.5, 60, 2), (2.0, 240, 8)] {
            var transcription = song(notes, barStarts: [0, 4, 8, 12, 16])
            transcription.settings.tempoMultiplier = multiplier
            let document = build(transcription)
            XCTAssertEqual(document.tempo, tempo)
            XCTAssertEqual(document.bars.count, count)
            check(document)
        }
        // Half time keeps the beats that start bars.
        var shifted = song((0..<16).map { note(55, Double($0) + 1) }, barStarts: [1, 5, 9, 13, 17])
        shifted.settings.tempoMultiplier = 0.5
        XCTAssertEqual(build(shifted).bars.map(\.start), [1.5, 5.5])
    }

    /// The same numbers every time.
    private struct Dice: RandomNumberGenerator {
        var source: SeededRandom
        mutating func next() -> UInt64 { source.next() }
    }

    /// Whatever is played, in whatever time signature: the bars add up.
    func testAnythingFillsItsBars() {
        var random = Dice(source: SeededRandom(seed: 7))
        for round in 0..<120 {
            var notes: [DetectedNote] = [], place = Double.random(in: 0...2, using: &random)
            while place < 22 {
                let count = Int.random(in: 1...4, using: &random), length = Double.random(in: 0.1...3, using: &random)
                for _ in 0..<count { notes.append(note(Int.random(in: 36...84, using: &random), place, length)) }
                place += [0.25, 0.5, 1, 1 / 3.0, 2 / 3.0, 1.5, 2.2].randomElement(using: &random)!
            }
            var transcription = song(notes)
            var lines = [Int.random(in: 0...3, using: &random)]
            while lines[lines.count - 1] < 30 { lines.append(lines[lines.count - 1] + Int.random(in: 2...7, using: &random)) }
            transcription.barStarts = round % 3 == 0 ? nil : lines
            transcription.beatUnit = round % 4 == 1 ? 8 : nil
            transcription.settings.barOffset = Int.random(in: -3...3, using: &random)
            transcription.settings.tempoMultiplier = [1, 1, 1, 0.5, 2].randomElement(using: &random)!
            transcription.settings.meter = round % 2 == 0 ? ScoreSettings.meters.randomElement(using: &random) : nil
            transcription.detectedTuning = Tuning.common.randomElement(using: &random)!.midi
            check(build(transcription), "round \(round)")
        }
    }
}

final class SavedTranscriptionTests: XCTestCase {
    /// A file from before chords, bars and techniques were saved.
    private let old = """
        {"format":1,"createdAt":700000000,"sourceFileName":"g.wav","notes":[{"p":60,"s":1,"e":1.45,"a":0.5},{"p":62,"s":1.5,"e":1.95,"a":0.5}],
        "beats":[1,1.5,2,2.5,3,3.5,4,4.5],"detectedKey":{"tonic":0,"mode":"major"},"keyConfidence":0.5,"detectedBeatsPerBar":4,"detectedBarOffset":0,
        "settings":{"beatsPerBar":3,"barOffset":1,"tempoMultiplier":1}}
        """

    func testOldFilesStillOpen() throws {
        let transcription = try JSONDecoder().decode(GuitarTranscription.self, from: Data(old.utf8))
        XCTAssertTrue(transcription.isBasic)
        XCTAssertEqual(transcription.meterName, "3/4")
        XCTAssertEqual(transcription.tuning, .standard)
        let document = ScoreBuilder.build(transcription, title: "Old", songDuration: 5)
        XCTAssertEqual(document.bars.map(\.start), [0, 1.5])
        XCTAssertEqual([document.beatsPerBar, document.beatUnit], [3, 4])
    }

    func testFindingTheNotesAgainKeepsWhatWasChosen() throws {
        let before = try JSONDecoder().decode(GuitarTranscription.self, from: Data(old.utf8))
        var after = GuitarTranscription(sourceFileName: "g.wav", notes: [], beats: before.beats, detectedKey: before.detectedKey,
                                        keyConfidence: 1, detectedBeatsPerBar: 4, detectedBarOffset: 0)
        after.barStarts = [0, 4]
        after.adoptSettings(of: before, isSameGuitar: true)
        XCTAssertEqual(after.settings.meter, [3, 4])
        XCTAssertEqual(after.settings.barOffset, 0, "the old bar lines are gone")
        after.settings.barOffset = 2
        after.settings.tuning = Tuning.dropD.midi
        after.settings.hidesTechniques = true
        var again = after
        again.settings = ScoreSettings()
        again.adoptSettings(of: after, isSameGuitar: true)
        XCTAssertEqual(again.settings, after.settings)
        again.settings = ScoreSettings()
        again.adoptSettings(of: after, isSameGuitar: false)
        XCTAssertNil(again.settings.tuning, "another guitar may be tuned another way")
        XCTAssertEqual(again.settings.meter, [3, 4])
    }

    func testEverythingIsSaved() throws {
        var transcription = GuitarTranscription(sourceFileName: "g.wav", notes: [
            DetectedNote(midi: 60, start: 1, end: 2, amplitude: 0.5, technique: ["bend", "vibrato"])
        ], beats: [1, 2], detectedKey: MusicalKey(tonic: 0, mode: .major), keyConfidence: 1, detectedBeatsPerBar: 4, detectedBarOffset: 0)
        transcription.barStarts = [0]
        transcription.beatUnit = 8
        transcription.chords = [SongChord(start: 1, end: 2, root: 6, quality: .halfDiminished)]
        transcription.detectedTuning = Tuning.dropC.midi
        transcription.settings.meter = [7, 8]
        let data = try JSONEncoder().encode(transcription)
        XCTAssertEqual(try JSONDecoder().decode(GuitarTranscription.self, from: data), transcription)
        XCTAssertFalse(transcription.isBasic)
        XCTAssertEqual(transcription.tuning.name, "Drop C")
    }
}

/// How a song's score sounds with the app's guitar.
final class ScorePerformanceTests: XCTestCase {
    private func document(_ beats: [(time: Double, notes: [ScoreDocument.Note], pick: String?)], end: Double) -> ScoreDocument {
        let written = beats.map { ScoreDocument.Beat(duration: 4, dots: 0, rest: $0.notes.isEmpty, time: $0.time, notes: $0.notes, pick: $0.pick) }
        return ScoreDocument(title: "", tempo: 120, beatsPerBar: 4, beatUnit: 4, keyFifths: 0, keyMinor: false, keyName: "C major",
                             tuning: [64, 59, 55, 50, 45, 40],
                             bars: [ScoreDocument.Bar(beats: written, sync: [], start: beats[0].time, end: end)], duration: end, noteCount: 0)
    }

    private func note(_ string: Int, _ fret: Int, _ technique: [String]? = nil, tied: Bool = false) -> ScoreDocument.Note {
        ScoreDocument.Note(string: string, fret: fret, midi: GuitarFingering.standardTuning[string - 1] + fret, tied: tied, confidence: 1, technique: technique)
    }

    func testTechniquesReachTheSynth() {
        let steps = ScorePerformance.steps(for: document([
            (1, [note(4, 5)], nil), (1.5, [note(4, 7, ["legato"])], nil), (2, [note(5, 7, ["bendRelease"])], nil),
            (2.5, [note(1, 0, ["palmMute"])], nil), (3, [note(1, 0, ["palmMute"], tied: true)], nil)
        ], end: 3.5), firstID: 100)
        XCTAssertEqual(steps.map(\.time), steps.map(\.time).sorted())
        let commands = steps.map(\.command)
        XCTAssertTrue(commands.contains { if case .pluck(100, 60, 3, _) = $0 { return true } else { return false } })
        XCTAssertTrue(commands.contains { if case .slur(101, 62, 3, _) = $0 { return true } else { return false } })
        XCTAssertFalse(commands.contains(.release(id: 100)), "a hammer-on needs the note before it to ring")
        XCTAssertEqual(commands.filter { if case .bend(4, _, _) = $0 { return true } else { return false } }.count, 2, "up and back down")
        XCTAssertEqual(commands.filter { if case .play(_, 40, 0, _, .palmMuted) = $0 { return true } else { return false } }.count, 1, "tied notes are one")
        XCTAssertEqual(steps.last { $0.command == .release(id: 103) }?.time ?? 0, 3.5, accuracy: 1e-9)
    }

    func testStrumsGoBothWays() {
        let chord = [note(1, 3), note(2, 2), note(3, 0), note(4, 0), note(5, 0), note(6, 3)]
        let steps = ScorePerformance.steps(for: document([(1, chord, "down"), (2, chord, "up")], end: 3))
        let strings = steps.compactMap { step -> Int? in if case let .pluck(_, _, string, _) = step.command { return string } else { return nil } }
        XCTAssertEqual(strings, [0, 1, 2, 3, 4, 5, 5, 4, 3, 2, 1, 0])
    }
}

/// A short piece from its recording to its score: strummed G and C, a riff with hammer-ons, a bend that
/// comes back, vibrato, and palm mutes on the low string. It is played by the app's own guitar sound;
/// `Fixtures/song.bin` holds that recording and what the three models said about it with a band around it.
final class SongFixtureTests: XCTestCase {
    private struct Blocks {
        let data: Data
        var place = 0

        mutating func next() -> [UInt8] {
            let count = (0..<4).reduce(0) { $0 | Int(data[place + $1]) << (8 * $1) }
            defer { place += 4 + count }
            return [UInt8](data[(place + 4)..<(place + 4 + count)])
        }

        /// A zero is followed by how many more of them there are.
        static func unpack(_ bytes: [UInt8], width: Int = 1, _ value: ([UInt8]) -> Float, rest: Float) -> [Float] {
            var result: [Float] = [], index = 0
            while index < bytes.count {
                if bytes[index] == 0 {
                    result += Array(repeating: rest, count: Int(bytes[index + 1]) + 1)
                    index += 2
                } else {
                    result.append(value(Array(bytes[index..<(index + width)])))
                    index += width
                }
            }
            return result
        }
    }

    func testFromTheRecordingToTheScore() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/song.bin")
        var blocks = Blocks(data: try Data(contentsOf: file))
        let guitar = blocks.next().map { byte -> Float in
            let y = Double(Int8(bitPattern: byte)) / 127
            return Float((y < 0 ? -1.0 : 1.0) * (pow(256, abs(y)) - 1) / 255)
        }
        let quiet: Float = 26.0 / 255
        let notes = Blocks.unpack(blocks.next(), { Float($0[0]) / 255 }, rest: quiet)
        let onsets = Blocks.unpack(blocks.next(), width: 2, { Float(Int($0[0]) << 8 | Int($0[1])) / 65_535 }, rest: quiet)
        let contour = Blocks.unpack(blocks.next(), { Float($0[0]) / 255 }, rest: quiet)
        let beats = blocks.next().map { Float(Int8(bitPattern: $0)) / 8 }, bars = blocks.next().map { Float(Int8(bitPattern: $0)) / 8 }
        let chords = Blocks.unpack(blocks.next(), { (Float($0[0]) - 125) / 8 }, rest: -125 / 8)
        XCTAssertEqual(contour.count, notes.count * 3)

        let result = TranscriptionPipeline.transcribe(
            activations: TranscriptionPipeline.Activations(notes: notes, onsets: onsets, contour: contour, frameCount: notes.count / 88),
            guitar: guitar, song: nil, beats: BeatReader.Answers(beats: beats, bars: bars), chords: ChordReader.Answers(votes: chords),
            sourceFileName: "guitar.wav")
        XCTAssertEqual(result.tempoBPM, 112, accuracy: 2)
        XCTAssertEqual(result.key, MusicalKey(tonic: 7, mode: .major))
        XCTAssertEqual(result.tuning, .standard)
        XCTAssertEqual(result.meterName, "4/4")

        let score = ScoreBuilder.build(result, title: "Everything", songDuration: 12)
        XCTAssertEqual(score.bars.count, 5)
        XCTAssertEqual(score.bars.map { $0.beats.compactMap(\.chord) }, [["G"], ["C"], ["Am"], ["G"], ["Em"]])
        XCTAssertEqual(score.shapes?.prefix(2).map(\.name), ["G", "C"])
        func frets(_ beat: ScoreDocument.Beat) -> [Int: Int] { Dictionary(uniqueKeysWithValues: beat.notes.map { (7 - $0.string, $0.fret) }) }
        XCTAssertEqual(frets(score.bars[1].beats[0]), [5: 3, 4: 2, 3: 0, 2: 1, 1: 0])
        for bar in score.bars.prefix(2) { XCTAssertTrue(bar.beats.allSatisfy { $0.pick != nil }) }
        // The riff: A C D E D C around the fifth fret or the open strings, two of them hammered.
        let riff = score.bars[2].beats
        XCTAssertEqual(riff.map(\.duration), [8, 8, 8, 8, 4, 8, 8])
        XCTAssertEqual(riff.flatMap(\.notes).map(\.midi), [55, 57, 60, 62, 64, 62, 60])
        XCTAssertEqual(riff.map { $0.notes[0].technique ?? [] }.prefix(4), [[], ["legato"], [], ["legato"]])
        XCTAssertEqual(score.bars[3].beats.map { $0.notes[0].technique ?? [] }, [["bendRelease"], ["vibrato"]])
        let mutes = score.bars[4].beats.flatMap(\.notes)
        XCTAssertEqual(mutes.map(\.midi), [40, 40, 43, 40, 40, 45, 40, 43])
        XCTAssertGreaterThanOrEqual(mutes.filter { $0.technique == ["palmMute"] }.count, 6)
    }
}

/// The odd recording: silence, a scrap of sound, or models that say anything at all.
final class OddRecordingTests: XCTestCase {
    /// The way a recording goes through the app, with models that answer `answer()` everywhere.
    private func score(of samples: [Float], answer: () -> Float, vote: () -> Float) throws -> (GuitarTranscription, ScoreDocument) {
        let activations = try TranscriptionPipeline.activations(for: samples, runWindow: { _, notes, onsets, contour in
            for buffer in [notes, onsets, contour] { for k in buffer.indices { buffer[k] = answer() } }
        })
        let beats = try BeatReader.listen(to: samples, run: { _, _, beats, bars in
            for buffer in [beats, bars] { for k in buffer.indices { buffer[k] = vote() } }
        })
        let chords = try ChordReader.listen(to: samples, run: { _, votes in
            for k in votes.indices { votes[k] = vote() }
        })
        let song = TranscriptionPipeline.transcribe(activations: activations, guitar: samples, song: samples, beats: beats, chords: chords,
                                                    sourceFileName: "guitar.wav")
        return (song, ScoreBuilder.build(song, title: "Odd", songDuration: Double(samples.count) / 22_050))
    }

    func testSilenceAndScraps() throws {
        for seconds in [0, 0.01, 0.1, 1, 12] {
            let silence = [Float](repeating: 0, count: Int(seconds * 22_050))
            let (song, document) = try score(of: silence, answer: { 0 }, vote: { -10 })
            XCTAssertTrue(song.notes.isEmpty, "\(seconds) s")
            XCTAssertEqual(document.noteCount, 0)
            XCTAssertEqual(document.bars.count, 1)
            XCTAssertFalse(ScorePerformance.steps(for: document).contains { $0.command != .stopAll }, "nothing to play")
        }
    }

    /// Nothing sensible can come out, but bars still add up and time goes forward.
    func testNonsense() throws {
        var random = SeededRandom(seed: 5)
        for seconds in [0.4, 2, 5, 9] {
            let noise = (0..<Int(seconds * 22_050)).map { _ in Float(random.double() - 0.5) * 0.4 }
            let (song, document) = try score(of: noise, answer: { Float(pow(random.double(), 30)) }, vote: { Float(random.double() * 12 - 9) })
            XCTAssertTrue(zip(song.beats, song.beats.dropFirst()).allSatisfy { $0 < $1 })
            XCTAssertTrue(song.notes.allSatisfy { $0.end > $0.start && $0.midi >= 28 })
            var last = -Double.infinity
            for bar in document.bars {
                let total = bar.beats.reduce(0.0) { sum, beat in
                    let length = 4 / Double(beat.duration) * (beat.dots == 1 ? 1.5 : 1)
                    return sum + (beat.tuplet == nil ? length : length * 2 / 3)
                }
                let meter = bar.meter ?? [4, 4]
                XCTAssertEqual(total, Double(meter[0] * 4) / Double(meter[1]), accuracy: 1e-9, "\(seconds) s")
                for beat in bar.beats {
                    XCTAssertGreaterThan(beat.time, last, "\(seconds) s")
                    last = beat.time
                }
            }
        }
    }
}
