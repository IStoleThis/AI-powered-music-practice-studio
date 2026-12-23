import XCTest
@testable import MusicPracticeCore

final class NoteTimelineTests: XCTestCase {
    private func note(_ midi: Int, _ start: Double, _ end: Double, string: Int = 1) -> NoteTimeline.Note {
        NoteTimeline.Note(midi: midi, string: string, fret: midi - 40, finger: nil, start: start, end: end)
    }

    func testFindsWhatIsSoundingAndWhatIsNext() {
        let timeline = NoteTimeline(notes: [note(45, 2, 3), note(40, 1, 2), note(47, 2, 4, string: 2)])
        XCTAssertEqual(timeline.notes.map(\.midi), [40, 45, 47], "in playing order")
        XCTAssertTrue(timeline.sounding(at: 0.5).isEmpty)
        XCTAssertEqual(timeline.next(after: 0.5)?.midi, 40)
        XCTAssertEqual(timeline.sounding(at: 1).map(\.midi), [40], "a note sounds from the moment it starts")
        XCTAssertEqual(timeline.sounding(at: 2).map(\.midi), [45, 47], "and no longer at the moment it ends")
        XCTAssertEqual(timeline.sounding(at: 3.5).map(\.midi), [47])
        XCTAssertNil(timeline.next(after: 2))
        XCTAssertTrue(timeline.sounding(at: 4).isEmpty)
    }

    func testNextChangeIsTheNextStartOrEnd() {
        let timeline = NoteTimeline(notes: [note(40, 1, 1.4), note(45, 2, 3), note(47, 2, 4, string: 2)])
        var changes: [Double] = []
        var time = 0.0
        while let change = timeline.nextChange(after: time) {
            XCTAssertGreaterThan(change, time)
            changes.append(change)
            time = change
        }
        XCTAssertEqual(changes, [1, 1.4, 2, 3, 4])
    }

    func testGetsReadyForTheStartOfWhatRepeats() throws {
        let timeline = NoteTimeline(notes: [note(40, 1, 1.5), note(41, 3, 3.5), note(42, 5, 5.5), note(43, 7, 7.5)])
        let plain = try XCTUnwrap(timeline.upcoming(at: 3.5))
        XCTAssertEqual(plain.note.midi, 42)
        XCTAssertEqual(plain.wait, 1.5, accuracy: 1e-9)

        let span = RepeatSpan(start: 3, end: 4.5)
        let inside = try XCTUnwrap(timeline.upcoming(at: 2, repeating: span))
        XCTAssertEqual(inside.note.midi, 41)
        XCTAssertEqual(inside.wait, 1, accuracy: 1e-9)
        let turning = try XCTUnwrap(timeline.upcoming(at: 3.5, repeating: span))
        XCTAssertEqual(turning.note.midi, 41, "back to the first note, not on to the next bar")
        XCTAssertEqual(turning.wait, 1, accuracy: 1e-9)

        let late = try XCTUnwrap(timeline.upcoming(at: 7.6, repeating: RepeatSpan(start: 0, end: 9)))
        XCTAssertEqual(late.note.midi, 40, "the whole song: after the last note comes the first")
        XCTAssertEqual(late.wait, 1.4 + 1, accuracy: 1e-9)

        let elsewhere = try XCTUnwrap(timeline.upcoming(at: 5.6, repeating: span))
        XCTAssertEqual(elsewhere.note.midi, 43, "the player went to a later part of the song")
        XCTAssertNil(timeline.upcoming(at: 3.6, repeating: RepeatSpan(start: 3.6, end: 4.5)), "only rests repeat")
    }

    func testNothingToPlay() {
        let empty = NoteTimeline(nil)
        XCTAssertTrue(empty.notes.isEmpty)
        XCTAssertTrue(empty.sounding(at: 1).isEmpty)
        XCTAssertNil(empty.next(after: 0))
        XCTAssertNil(empty.nextChange(after: 0))
    }

    /// The quick lookups must agree with simply going through every note, at any moment
    /// (including exactly on starts and ends), and nothing may change between two changes.
    func testAgreesWithGoingThroughEveryNote() {
        var random = Generator(state: 7)
        for _ in 0..<40 {
            var notes: [NoteTimeline.Note] = []
            for index in 0..<Int.random(in: 1...60, using: &random) {
                // Coarse times, so notes often start and end together like chords do.
                let start = Double(Int.random(in: 0...80, using: &random)) / 4
                let length = Double(Int.random(in: 1...24, using: &random)) / 4
                notes.append(note(40 + index % 20, start, start + length, string: index % 6 + 1))
            }
            let timeline = NoteTimeline(notes: notes)
            var moments = notes.flatMap { [$0.start, $0.end, $0.start + 0.01, $0.end - 0.01] }
            moments += (0..<40).map { _ in Double.random(in: -1...30, using: &random) }
            for time in moments {
                let sounding = timeline.notes.filter { $0.start <= time && $0.end > time }
                XCTAssertEqual(timeline.sounding(at: time), sounding)
                XCTAssertEqual(timeline.next(after: time), timeline.notes.first { $0.start > time })
                let expected = notes.flatMap { [$0.start, $0.end] }.filter { $0 > time }
                    .filter { edge in notes.contains { $0.start == edge } || sounding.contains { $0.end == edge } }.min()
                XCTAssertEqual(timeline.nextChange(after: time), expected)
                if let change = timeline.nextChange(after: time) {
                    XCTAssertEqual(timeline.sounding(at: (time + change) / 2), sounding, "nothing changes before the next change")
                }
            }
        }
    }

    func testTiedNotesAreOneLongNote() throws {
        // G4 from beat 3 of the first bar through beat 2 of the next, then a long rest, then A4.
        let beats = (0..<40).map { 1 + Double($0) * 0.5 }
        let transcription = GuitarTranscription(
            sourceFileName: "guitar.wav",
            notes: [DetectedNote(midi: 64, start: 1, end: 1.98, amplitude: 0.8),
                    DetectedNote(midi: 67, start: 2, end: 3.98, amplitude: 0.8),
                    DetectedNote(midi: 69, start: 7, end: 7.48, amplitude: 0.8)],
            beats: beats, detectedKey: MusicalKey(tonic: 7, mode: .major), keyConfidence: 0.8,
            detectedBeatsPerBar: 4, detectedBarOffset: 0)
        let timeline = NoteTimeline(ScoreBuilder.build(transcription, title: "Ties", songDuration: 20))
        XCTAssertEqual(timeline.notes.map(\.midi), [64, 67, 69])
        let tied = try XCTUnwrap(timeline.notes.dropFirst().first)
        XCTAssertEqual(tied.start, 2, accuracy: 1e-9)
        XCTAssertEqual(tied.end, 4, accuracy: 1e-9, "carries on across the bar line")
        XCTAssertTrue(timeline.sounding(at: 4.5).isEmpty)
        XCTAssertEqual(timeline.next(after: 4.5)?.midi, 69)
    }
}

/// Repeatable random numbers (SplitMix64).
private struct Generator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
