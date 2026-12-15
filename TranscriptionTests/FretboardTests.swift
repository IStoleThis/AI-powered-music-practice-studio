import XCTest
@testable import Transcription

/// Beats every 0.6 s (100 BPM) from 1 s, in the key of C unless told otherwise.
private func transcription(_ notes: [DetectedNote],
                           key: MusicalKey = MusicalKey(tonic: 0, mode: .major)) -> GuitarTranscription {
    GuitarTranscription(sourceFileName: "guitar.wav", notes: notes, beats: (0..<64).map { 1 + Double($0) * 0.6 },
                        detectedKey: key, keyConfidence: 0.8, detectedBeatsPerBar: 4, detectedBarOffset: 0)
}

/// Notes starting together, with times given in beats.
private func strum(_ pitches: [Int], beat: Double, beats length: Double, amplitude: Double = 0.7) -> [DetectedNote] {
    let start = 1 + beat * 0.6
    return pitches.map { DetectedNote(midi: $0, start: start, end: start + length * 0.6 - 0.02, amplitude: amplitude) }
}

final class ChordTrackTests: XCTestCase {
    private func names(_ track: ChordTrack, key: MusicalKey = MusicalKey(tonic: 0, mode: .major)) -> [String] {
        track.spans.map { $0.chord.symbol(in: key) }
    }

    func testFindsStrummedChords() {
        // Open Am, F, C and G, strummed once a beat. Some strums miss the string with the third.
        let shapes = [[45, 52, 57, 60, 64], [41, 48, 53, 57, 60, 65], [48, 52, 55, 60, 64], [43, 47, 50, 55, 59, 67]]
        var notes: [DetectedNote] = []
        for (bar, shape) in shapes.enumerated() {
            for beat in 0..<4 {
                let third = [60, 57, 52, 47][bar] % 12
                let played = beat == 2 ? shape.filter { $0 % 12 != third } : shape
                notes += strum(played, beat: Double(bar * 4 + beat), beats: 1)
            }
        }
        let track = ChordTrack.detect(in: transcription(notes))
        XCTAssertEqual(names(track), ["Am", "F", "C", "G"])
        XCTAssertEqual(track.spans[1].start, 1 + 4 * 0.6, accuracy: 1e-9)
        XCTAssertEqual(track.spans[1].end, 1 + 8 * 0.6, accuracy: 1e-9)
        XCTAssertEqual(track.span(at: 1.2)?.chord, GuitarChord(root: 9, quality: .minor))
        XCTAssertEqual(track.next(after: 1.2)?.chord, GuitarChord(root: 5, quality: .major))
        XCTAssertEqual(track.next(after: 0)?.chord, GuitarChord(root: 9, quality: .minor))
        XCTAssertNil(track.span(at: 0.5))
        XCTAssertNil(track.next(after: 60))
    }

    func testFindsPowerChords() {
        let notes = strum([40, 47, 52], beat: 0, beats: 4) + strum([43, 50, 55], beat: 4, beats: 2)
            + strum([45, 52, 57], beat: 6, beats: 2)
        XCTAssertEqual(names(ChordTrack.detect(in: transcription(notes))), ["E5", "G5", "A5"])
    }

    func testChordHoldsThroughAPassingNote() {
        var notes = strum([48, 52, 55, 60, 64], beat: 0, beats: 8)
        notes += strum([62], beat: 3, beats: 0.5) + strum([57], beat: 5.5, beats: 0.5)
        XCTAssertEqual(names(ChordTrack.detect(in: transcription(notes))), ["C"])
    }

    func testAScaleHasNoChord() {
        let scale = [60, 62, 64, 65, 67, 69, 71, 72]
        let notes = scale.enumerated().flatMap { strum([$0.element], beat: Double($0.offset) * 0.5, beats: 0.5) }
        XCTAssertEqual(ChordTrack.detect(in: transcription(notes)).spans, [])
    }

    func testWorksWithoutBeats() {
        var plain = transcription(strum([45, 52, 57, 60, 64], beat: 0, beats: 6))
        plain.beats = []
        XCTAssertEqual(names(ChordTrack.detect(in: plain)), ["Am"])
        XCTAssertEqual(ChordTrack.detect(in: transcription([])).spans, [])
    }

    func testNamesAreSpelledForTheKey() {
        let blackKeys = [1, 3, 6, 8, 10]
        func spelling(_ tonic: Int, _ mode: MusicalKey.Mode) -> [String] {
            blackKeys.map { MusicalKey(tonic: tonic, mode: mode).noteName($0) }
        }
        XCTAssertEqual(spelling(0, .major), ["C♯", "E♭", "F♯", "G♯", "B♭"])
        XCTAssertEqual(spelling(6, .major), ["C♯", "D♯", "F♯", "G♯", "A♯"])
        XCTAssertEqual(spelling(3, .major), ["D♭", "E♭", "G♭", "A♭", "B♭"])
        XCTAssertEqual(spelling(7, .minor), ["D♭", "E♭", "F♯", "A♭", "B♭"])      // F♯ leads to G
        XCTAssertEqual(MusicalKey(tonic: 4, mode: .minor).noteName(64), "E")
        let chord = GuitarChord(root: 10, quality: .minor)
        XCTAssertEqual(chord.symbol(in: MusicalKey(tonic: 5, mode: .major)), "B♭m")
        XCTAssertEqual(chord.title(in: MusicalKey(tonic: 6, mode: .major)), "A♯ minor")
        XCTAssertEqual(GuitarChord(root: 4, quality: .power).title(in: MusicalKey(tonic: 4, mode: .minor)), "E power chord")
    }
}

final class FretboardTimelineTests: XCTestCase {
    func testShowsTheSameFretsAsTheTab() {
        let riff = [40, 43, 45, 47, 50, 52, 55, 57, 59, 64]
        var notes = riff.enumerated().flatMap { strum([$0.element], beat: Double($0.offset) * 0.5, beats: 0.5) }
        notes += strum([48, 52, 55, 60, 64], beat: 5, beats: 2) + strum([43, 50, 55], beat: 7, beats: 1)
        let source = transcription(notes)
        let timeline = FretboardTimeline(source)
        let score = ScoreBuilder.build(source, title: "Test", songDuration: 20)
        let written = score.bars.flatMap(\.beats).compactMap { beat -> [String]? in
            let struck = beat.notes.filter { !$0.tied }
            return struck.isEmpty ? nil : struck.map { "\($0.string - 1):\($0.fret)" }.sorted()
        }
        XCTAssertEqual(timeline.steps.map { $0.notes.map { "\($0.string):\($0.fret)" } }, written)
        XCTAssertEqual(timeline.steps.count, 12)
    }

    func testNotesLightUpWhenTheyAreReallyPlayed() {
        // Strummed low to high, 30 ms apart: the tab writes one chord, the neck follows the strum.
        let notes = [40, 47, 52].enumerated().map {
            DetectedNote(midi: $0.element, start: 1.01 + Double($0.offset) * 0.03, end: 2, amplitude: 0.8)
        }
        let timeline = FretboardTimeline(transcription(notes))
        XCTAssertEqual(timeline.steps.count, 1)
        XCTAssertEqual(timeline.steps[0].start, 1.01, accuracy: 1e-9)
        XCTAssertEqual(timeline.steps[0].shape, "0 2 2 x x x")
        XCTAssertEqual(timeline.notes(at: 1.0).count, 0)
        XCTAssertEqual(timeline.notes(at: 1.02).map(\.midi), [40])
        XCTAssertEqual(timeline.notes(at: 1.05).map(\.midi), [40, 47])
        XCTAssertEqual(timeline.notes(at: 1.5).map(\.midi), [40, 47, 52])
        XCTAssertEqual(timeline.notes(at: 2.1), [])
        XCTAssertEqual(timeline.notes(at: 2.1, fade: 0.2).count, 3)
        XCTAssertNil(timeline.stepIndex(at: 1.0))
        XCTAssertEqual(timeline.stepIndex(at: 5), 0)
    }

    func testAStringSoundsOneNoteAtATime() {
        // Both notes are only comfortable on the low E string; the first is detected too long.
        let notes = [DetectedNote(midi: 41, start: 1, end: 3, amplitude: 0.8),
                     DetectedNote(midi: 43, start: 1.6, end: 2.4, amplitude: 0.8)]
        let timeline = FretboardTimeline(transcription(notes))
        XCTAssertEqual(timeline.notes(at: 1.5).map(\.midi), [41])
        XCTAssertEqual(timeline.notes(at: 1.7).map(\.midi), [43])
    }

    func testOpenStringsRingOnButAHandCannotBeInTwoPlaces() {
        // An open low E and a fretted C ring while the hand jumps to the twelfth fret.
        let notes = [DetectedNote(midi: 40, start: 1, end: 4, amplitude: 0.8),
                     DetectedNote(midi: 48, start: 1, end: 4, amplitude: 0.8),
                     DetectedNote(midi: 76, start: 2.2, end: 4, amplitude: 0.8)]
        let timeline = FretboardTimeline(transcription(notes))
        XCTAssertEqual(timeline.notes(at: 2).map(\.midi), [40, 48])
        XCTAssertEqual(timeline.notes(at: 2.5).map(\.midi), [40, 76])
    }

    func testVeryShortNotesStayVisible() {
        let notes = [DetectedNote(midi: 45, start: 1, end: 1.03, amplitude: 0.8)]
        XCTAssertEqual(FretboardTimeline(transcription(notes)).notes(at: 1.1).count, 1)
    }

    func testNeckStaysPutForAStrayHighNote() {
        var notes = (0..<24).flatMap { strum([[40, 43, 45, 47][$0 % 4]], beat: Double($0) * 0.5, beats: 0.5) }
        notes += strum([81], beat: 12, beats: 0.5)          // seventeenth fret, half a beat
        notes += (25..<40).flatMap { strum([[40, 43, 45, 47][$0 % 4]], beat: Double($0) * 0.5, beats: 0.5) }
        let timeline = FretboardTimeline(transcription(notes))
        XCTAssertTrue(stride(from: 0.0, to: 14, by: 0.05).allSatisfy { timeline.firstFret(at: $0) == 1 })
    }

    func testNeckFollowsAHighPassage() {
        let low = (0..<16).flatMap { strum([[40, 43, 45, 47][$0 % 4]], beat: Double($0) * 0.5, beats: 0.5) }
        let solo = (16..<40).flatMap { strum([[79, 81, 83, 81][$0 % 4]], beat: Double($0) * 0.5, beats: 0.5) }
        let end = (40..<56).flatMap { strum([[40, 43, 45, 47][$0 % 4]], beat: Double($0) * 0.5, beats: 0.5) }
        let timeline = FretboardTimeline(transcription(low + solo + end))
        XCTAssertEqual(timeline.firstFret(at: 2), 1)
        // In place for the first high note (beat 8 = 5.8 s), and every high note is in view.
        let first = timeline.firstFret(at: 5.8)
        XCTAssertGreaterThan(first, 1)
        XCTAssertEqual(first, first.rounded())
        let frets = timeline.steps[16..<40].flatMap { $0.notes.map { Double($0.fret) } }
        XCTAssertTrue(frets.allSatisfy { $0 >= first && $0 < first + Double(FretboardTimeline.visibleFrets) })
        // On the way there it is in between.
        let sliding = timeline.firstFret(at: 5.7)
        XCTAssertGreaterThan(sliding, 1)
        XCTAssertLessThan(sliding, first)
        XCTAssertEqual(timeline.firstFret(at: 17), 1)
    }

    func testNoNotes() {
        let timeline = FretboardTimeline(transcription([]))
        XCTAssertTrue(timeline.steps.isEmpty)
        XCTAssertNil(timeline.stepIndex(at: 3))
        XCTAssertEqual(timeline.notes(at: 3), [])
        XCTAssertEqual(timeline.firstFret(at: 3), 1)
    }
}
