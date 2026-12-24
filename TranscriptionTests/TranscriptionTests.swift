import XCTest
@testable import MusicPracticeCore

/// Tests for the guitar transcription code. They use synthetic data only: the note model
/// itself runs in the app through ONNX Runtime and is checked against Spotify's Python
/// package separately (see MusicPracticeApp/BasicPitch/README.md).
final class BasicPitchWindowTests: XCTestCase {
    func testWindowGeometryMatchesBasicPitch() {
        XCTAssertEqual(BasicPitch.windowHop, 36_164)
        XCTAssertEqual(BasicPitch.keptFramesPerWindow, 142)
        XCTAssertEqual(BasicPitch.leadingPadding, 3_840)
        XCTAssertEqual(BasicPitch.keptFrameRange, 15..<157)
        XCTAssertEqual(BasicPitch.windowCount(sampleCount: 1), 1)
        XCTAssertEqual(BasicPitch.windowCount(sampleCount: 36_164 - 3_840), 1)
        XCTAssertEqual(BasicPitch.windowCount(sampleCount: 36_164 - 3_840 + 1), 2)
        // 153.3 s of audio, as measured against the Python package.
        XCTAssertEqual(BasicPitch.outputFrameCount(sampleCount: 3_381_248), 13_276)
    }

    func testFrameTimesStepBackAtWindowBoundaries() {
        XCTAssertEqual(BasicPitch.frameTime(0), 0)
        XCTAssertEqual(BasicPitch.frameTime(1), 256.0 / 22_050, accuracy: 1e-12)
        XCTAssertEqual(BasicPitch.frameTime(142), 36_164.0 / 22_050, accuracy: 1e-12)
        XCTAssertLessThan(BasicPitch.frameTime(142), BasicPitch.frameTime(141) + 256.0 / 22_050)
    }

    func testFillWindowPadsTheStartAndEnd() {
        let samples = (0..<50_000).map { Float($0) }
        var window = [Float](repeating: -1, count: BasicPitch.windowSamples)
        samples.withUnsafeBufferPointer { source in
            window.withUnsafeMutableBufferPointer { BasicPitch.fillWindow(0, from: source, into: $0) }
        }
        XCTAssertEqual(window[0], 0)
        XCTAssertEqual(window[3_839], 0)
        XCTAssertEqual(window[3_840], 0)            // first real sample (value 0)
        XCTAssertEqual(window[3_841], 1)
        samples.withUnsafeBufferPointer { source in
            window.withUnsafeMutableBufferPointer { BasicPitch.fillWindow(1, from: source, into: $0) }
        }
        XCTAssertEqual(window[0], Float(36_164 - 3_840))
        XCTAssertEqual(window[BasicPitch.windowSamples - 1], 0) // past the end of the audio
    }

    func testActivationsKeepTheMiddleFramesOfEachWindow() throws {
        let samples = [Float](repeating: 0, count: 80_000)
        var calls = 0
        let activations = try TranscriptionPipeline.activations(for: samples, runWindow: { _, notes, onsets, contour in
            // Encode the window and frame number in every value.
            for frame in 0..<BasicPitch.framesPerWindow {
                for pitch in 0..<BasicPitch.pitchCount {
                    notes[frame * 88 + pitch] = Float(calls * 1_000 + frame)
                    onsets[frame * 88 + pitch] = -Float(calls * 1_000 + frame)
                }
                for bin in 0..<264 { contour[frame * 264 + bin] = Float(calls * 1_000 + frame) }
            }
            calls += 1
        })
        XCTAssertEqual(calls, BasicPitch.windowCount(sampleCount: samples.count))
        XCTAssertEqual(activations.frameCount, BasicPitch.outputFrameCount(sampleCount: samples.count))
        XCTAssertEqual(activations.notes[0], 15)                       // window 0, frame 15
        XCTAssertEqual(activations.notes[141 * 88], 156)               // window 0, frame 156
        XCTAssertEqual(activations.notes[142 * 88 + 5], 1_015)         // window 1, frame 15
        XCTAssertEqual(activations.onsets[142 * 88], -1_015)
        XCTAssertEqual(activations.contour.count, activations.frameCount * 264)
        XCTAssertEqual(activations.contour[142 * 264 + 263], 1_015)
    }

    func testActivationsStopWhenCancelled() {
        let samples = [Float](repeating: 0, count: 200_000)
        var calls = 0
        XCTAssertThrowsError(try TranscriptionPipeline.activations(for: samples, runWindow: { _, _, _, _ in calls += 1 },
                                                                   isCancelled: { calls >= 2 })) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(calls, 2)
    }
}

final class NoteDecodingTests: XCTestCase {
    /// One clear note: onset at frame 20, sounding until frame 60, at E4 (MIDI 64).
    func testDecodesASingleSustainedNote() {
        let frameCount = 120
        var frames = [Float](repeating: 0, count: frameCount * 88)
        var onsets = [Float](repeating: 0, count: frameCount * 88)
        let pitch = 64 - BasicPitch.lowestMIDI
        for frame in 20..<60 { frames[frame * 88 + pitch] = 0.9 }
        onsets[20 * 88 + pitch] = 0.95
        let notes = BasicPitch.decodeNotes(frames: frames, onsets: onsets, frameCount: frameCount)
        XCTAssertEqual(notes.count, 1)
        let note = try? XCTUnwrap(notes.first)
        XCTAssertEqual(note?.midi, 64)
        XCTAssertEqual(note?.start ?? 0, BasicPitch.frameTime(20), accuracy: 1e-9)
        XCTAssertGreaterThan(note?.duration ?? 0, 0.4)
        XCTAssertGreaterThan(note?.amplitude ?? 0, 0.8)
    }

    func testMergesOverlappingSemitonePitchBendArtifacts() {
        // A sustained string bending upward is reported as overlapping adjacent MIDI pitches.
        let notes = [
            DetectedNote(midi: 64, start: 1.00, end: 1.48, amplitude: 0.72),
            DetectedNote(midi: 65, start: 1.08, end: 1.50, amplitude: 0.91),
            DetectedNote(midi: 66, start: 1.16, end: 1.52, amplitude: 0.80)
        ]
        let merged = BasicPitch.mergePitchBendArtifacts(notes)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].midi, 65)
        XCTAssertEqual(merged[0].start, 1.00, accuracy: 1e-9)
        XCTAssertEqual(merged[0].end, 1.52, accuracy: 1e-9)
    }

    func testKeepsRearticulatedAdjacentSemitoneNotesSeparate() {
        let notes = [
            DetectedNote(midi: 64, start: 1.00, end: 1.20, amplitude: 0.8),
            DetectedNote(midi: 65, start: 1.23, end: 1.45, amplitude: 0.9)
        ]
        XCTAssertEqual(BasicPitch.mergePitchBendArtifacts(notes).count, 2)
    }

    func testIgnoresNotesOutsideTheGuitarRange() {
        let frameCount = 80
        var frames = [Float](repeating: 0, count: frameCount * 88)
        var onsets = [Float](repeating: 0, count: frameCount * 88)
        let lowPitch = 30 - BasicPitch.lowestMIDI   // below a guitar's low E
        for frame in 10..<50 { frames[frame * 88 + lowPitch] = 0.9 }
        onsets[10 * 88 + lowPitch] = 0.95
        XCTAssertTrue(BasicPitch.decodeNotes(frames: frames, onsets: onsets, frameCount: frameCount).isEmpty)
    }

    func testDropsNotesShorterThanTheMinimum() {
        let frameCount = 80
        var frames = [Float](repeating: 0, count: frameCount * 88)
        var onsets = [Float](repeating: 0, count: frameCount * 88)
        let pitch = 60 - BasicPitch.lowestMIDI
        for frame in 10..<13 { frames[frame * 88 + pitch] = 0.9 }
        onsets[10 * 88 + pitch] = 0.95
        var options = BasicPitch.DecodingOptions.guitar
        options.melodiaTrick = false
        XCTAssertTrue(BasicPitch.decodeNotes(frames: frames, onsets: onsets, frameCount: frameCount, options: options).isEmpty)
    }
}

final class KeyTests: XCTestCase {
    private func notes(_ pitches: [Int], length: Double = 0.5) -> [DetectedNote] {
        pitches.enumerated().map { index, midi in
            DetectedNote(midi: midi, start: Double(index) * length, end: Double(index + 1) * length, amplitude: 0.8)
        }
    }

    func testFindsCMajor() {
        // C major scale with extra weight on the tonic triad.
        let melody = [60, 62, 64, 65, 67, 69, 71, 72, 67, 64, 60, 67, 64, 60]
        XCTAssertEqual(KeyDetector.estimate(notes(melody))?.key, MusicalKey(tonic: 0, mode: .major))
    }

    func testFindsAMinor() {
        let melody = [57, 59, 60, 62, 64, 65, 68, 69, 64, 60, 57, 64, 60, 57, 69, 57]
        XCTAssertEqual(KeyDetector.estimate(notes(melody))?.key, MusicalKey(tonic: 9, mode: .minor))
    }

    func testFindsFSharpMajor() {
        let melody = [54, 56, 58, 59, 61, 63, 65, 66, 61, 58, 54, 61, 58, 54]
        let estimate = KeyDetector.estimate(notes(melody))
        XCTAssertEqual(estimate?.key, MusicalKey(tonic: 6, mode: .major))
        XCTAssertEqual(estimate?.key.fifths, 6)
        XCTAssertEqual(estimate?.key.name, "F♯ major")
    }

    func testKeySignatures() {
        XCTAssertEqual(MusicalKey(tonic: 7, mode: .major).fifths, 1)    // G
        XCTAssertEqual(MusicalKey(tonic: 5, mode: .major).fifths, -1)   // F
        XCTAssertEqual(MusicalKey(tonic: 2, mode: .minor).fifths, -1)   // D minor
        XCTAssertEqual(MusicalKey(tonic: 4, mode: .minor).fifths, 1)    // E minor
        XCTAssertEqual(MusicalKey(tonic: 4, mode: .minor).name, "E minor")
        XCTAssertEqual(MusicalKey(tonic: 10, mode: .major).name, "B♭ major")
        XCTAssertEqual(MusicalKey(tonic: 9, mode: .minor).relative, MusicalKey(tonic: 0, mode: .major))
    }

    func testNoNotesGivesNoKey() {
        XCTAssertNil(KeyDetector.estimate([]))
    }
}

final class BeatTests: XCTestCase {
    /// A click track rendered as audio, run through the same envelope as the app.
    private func clickTrack(bpm: Double, seconds: Double, accentEvery: Int = 4) -> [Float] {
        let rate = 22_050.0
        var samples = [Float](repeating: 0, count: Int(seconds * rate))
        let period = 60 / bpm
        var beat = 0
        var time = 0.5
        while time < seconds - 0.1 {
            let start = Int(time * rate)
            let loud: Float = beat % accentEvery == 0 ? 0.9 : 0.5
            for i in 0..<min(2_000, samples.count - start) {
                let t = Double(i) / rate
                samples[start + i] += loud * Float(exp(-t * 60) * sin(2 * .pi * 1_000 * t))
            }
            beat += 1
            time += period
        }
        return samples
    }

    func testTracksASteadyClick() throws {
        let envelope = OnsetEnvelope.compute(samples: clickTrack(bpm: 100, seconds: 30), sampleRate: 22_050)
        let result = try XCTUnwrap(BeatTracker.track(envelope: envelope.values, frameRate: envelope.frameRate))
        XCTAssertEqual(result.tempoBPM, 100, accuracy: 2)
        let intervals = zip(result.beats.dropFirst(), result.beats).map { $0 - $1 }
        let median = intervals.sorted()[intervals.count / 2]
        XCTAssertEqual(median, 0.6, accuracy: 0.03)
        // Beats land on the clicks (0.5 s + n × 0.6 s), within a frame or two.
        for beat in result.beats.prefix(10) {
            let phase = (beat - 0.5).truncatingRemainder(dividingBy: 0.6)
            XCTAssertLessThan(min(phase, 0.6 - phase), 0.05, "beat at \(beat)")
        }
    }

    func testRescalesTheBeatGrid() {
        let beats = [0.0, 1, 2, 3, 4]
        XCTAssertEqual(BeatGrid.rescale(beats, multiplier: 2), [0, 0.5, 1, 1.5, 2, 2.5, 3, 3.5, 4])
        XCTAssertEqual(BeatGrid.rescale(beats, multiplier: 0.5), [0, 2, 4])
        XCTAssertEqual(BeatGrid.rescale(beats, multiplier: 1), beats)
        XCTAssertEqual(BeatGrid.tempoBPM(of: beats), 60, accuracy: 1e-9)
    }

    func testGridPositionsFollowTheBeats() {
        let grid = BeatGrid(beats: [1, 1.5, 2.25, 3])
        XCTAssertEqual(grid.position(of: 1.5), 1, accuracy: 1e-9)
        XCTAssertEqual(grid.position(of: 1.875), 1.5, accuracy: 1e-9)
        XCTAssertEqual(grid.time(at: 2.5), 2.625, accuracy: 1e-9)
        XCTAssertEqual(grid.time(at: grid.position(of: 2.9)), 2.9, accuracy: 1e-9)
    }

    func testTheGridGoesOnAtTheTempoItHasThere() {
        // The first half of the song is slower than the second.
        let grid = BeatGrid(beats: (0..<10).map { Double($0) } + (1...10).map { 9 + Double($0) * 0.5 })
        XCTAssertEqual(grid.time(at: -1), -1, accuracy: 1e-9)
        XCTAssertEqual(grid.time(at: 20), 14.5, accuracy: 1e-9)
        XCTAssertEqual(grid.position(of: 15), 21, accuracy: 1e-9)
    }
}

final class FingeringTests: XCTestCase {
    private func chord(_ pitches: [Int], at time: Double) -> GuitarFingering.ChordInput {
        GuitarFingering.ChordInput(pitches: pitches, weights: pitches.map { _ in 0.8 }, time: time)
    }

    func testOpenStringsAreUsedForOpenStringNotes() {
        let positions = GuitarFingering.assign([chord([40], at: 0), chord([45], at: 0.5), chord([50], at: 1)])
        XCTAssertEqual(positions.map { $0.first??.fret }, [0, 0, 0])
        XCTAssertEqual(positions.map { $0.first??.string }, [0, 1, 2])
    }

    func testChordsUseDistinctStringsWithinAHandSpan() throws {
        // C major (C3 E3 G3 C4 E4).
        let result = GuitarFingering.assign([chord([48, 52, 55, 60, 64], at: 0)])
        let positions = try XCTUnwrap(result.first).compactMap { $0 }
        XCTAssertEqual(positions.count, 5)
        XCTAssertEqual(Set(positions.map(\.string)).count, 5)
        let fretted = positions.map(\.fret).filter { $0 > 0 }
        XCTAssertLessThanOrEqual((fretted.max() ?? 0) - (fretted.min() ?? 0), GuitarFingering.maximumSpan)
        for (position, pitch) in zip(result[0], [48, 52, 55, 60, 64]) {
            let position = try XCTUnwrap(position)
            XCTAssertEqual(GuitarFingering.standardTuning[position.string] + position.fret, pitch)
        }
    }

    func testUnplayableNotesAreLeftOut() {
        // Seven notes cannot all be played on six strings.
        let result = GuitarFingering.assign([chord([40, 45, 50, 55, 59, 64, 69], at: 0)])
        XCTAssertEqual(result[0].compactMap { $0 }.count, 6)
    }
}

final class ScoreBuilderTests: XCTestCase {
    /// Beats every 0.5 s (120 BPM) from 1 s.
    private let beats = (0..<40).map { 1 + Double($0) * 0.5 }

    private func transcription(_ notes: [DetectedNote], offset: Int = 0) -> GuitarTranscription {
        GuitarTranscription(sourceFileName: "guitar.wav", notes: notes, beats: beats,
                            detectedKey: MusicalKey(tonic: 7, mode: .major), keyConfidence: 0.8,
                            detectedBeatsPerBar: 4, detectedBarOffset: offset)
    }

    private func note(_ midi: Int, beat: Double, beats length: Double) -> DetectedNote {
        let start = 1 + beat * 0.5
        return DetectedNote(midi: midi, start: start, end: start + length * 0.5 - 0.02, amplitude: 0.8)
    }

    /// Every bar must add up to the time signature.
    private func assertBarsAreFull(_ document: ScoreDocument, file: StaticString = #filePath, line: UInt = #line) {
        for (index, bar) in document.bars.enumerated() {
            let total = bar.beats.reduce(0.0) { sum, beat in
                let base = 4.0 / Double(beat.duration)
                return sum + base * (beat.dots == 1 ? 1.5 : 1)
            }
            XCTAssertEqual(total, Double(document.beatsPerBar), accuracy: 1e-9, "bar \(index)", file: file, line: line)
        }
    }

    func testQuarterNotesFillBars() {
        let notes = (0..<8).map { note(67, beat: Double($0), beats: 1) }
        let document = ScoreBuilder.build(transcription(notes), title: "Test", songDuration: 20)
        XCTAssertEqual(document.bars.count, 2)
        XCTAssertEqual(document.tempo, 120)
        XCTAssertEqual(document.keyFifths, 1)
        XCTAssertEqual(document.tuning, [64, 59, 55, 50, 45, 40])
        XCTAssertEqual(document.bars[0].beats.map(\.duration), [4, 4, 4, 4])
        XCTAssertTrue(document.bars[0].beats.allSatisfy { !$0.rest && $0.notes.count == 1 })
        XCTAssertEqual(document.bars[0].beats[1].time, 1.5, accuracy: 1e-9)
        XCTAssertEqual(document.bars[0].sync.map(\.ratio), [0, 0.25, 0.5, 0.75])
        XCTAssertEqual(document.bars[1].start, 3, accuracy: 1e-9)
        assertBarsAreFull(document)
    }

    func testLongNotesAreTiedAcrossTheBarLine() {
        // Starts on beat 3 and lasts four beats: half note tied to a half note.
        let notes = [note(64, beat: 0, beats: 2), note(67, beat: 2, beats: 4)]
        let document = ScoreBuilder.build(transcription(notes), title: "Test", songDuration: 20)
        XCTAssertEqual(document.bars.count, 2)
        let first = document.bars[0].beats.last
        let second = document.bars[1].beats.first
        XCTAssertEqual(first?.notes.first?.midi, 67)
        XCTAssertEqual(first?.notes.first?.tied, false)
        XCTAssertEqual(second?.notes.first?.midi, 67)
        XCTAssertEqual(second?.notes.first?.tied, true)
        assertBarsAreFull(document)
    }

    func testGapsBecomeRests() {
        let notes = [note(60, beat: 0, beats: 0.5), note(62, beat: 3, beats: 1)]
        let document = ScoreBuilder.build(transcription(notes), title: "Test", songDuration: 20)
        XCTAssertEqual(document.bars.count, 1)
        XCTAssertTrue(document.bars[0].beats.contains { $0.rest })
        XCTAssertEqual(document.bars[0].beats.last?.notes.first?.midi, 62)
        assertBarsAreFull(document)
    }

    func testOvertonesAreDropped() {
        // Earlier versions also saved overtones: a weak octave above a strong note starting with it.
        let notes = [
            DetectedNote(midi: 45, start: 1, end: 1.48, amplitude: 0.9),
            DetectedNote(midi: 57, start: 1, end: 1.48, amplitude: 0.3)
        ]
        var old = transcription(notes)
        old.format = 1
        XCTAssertEqual(ScoreBuilder.build(old, title: "Test", songDuration: 20).bars[0].beats[0].notes.map(\.midi), [45])
        // Now every note has been judged already.
        let document = ScoreBuilder.build(transcription(notes), title: "Test", songDuration: 20)
        XCTAssertEqual(document.bars[0].beats[0].notes.map(\.midi), [45, 57])
    }

    func testBarOffsetMovesTheBarLines() {
        let notes = (0..<8).map { note(67, beat: Double($0), beats: 1) }
        var shifted = transcription(notes)
        shifted.settings.barOffset = 1
        let document = ScoreBuilder.build(shifted, title: "Test", songDuration: 20)
        // The first downbeat is now the second tracked beat, so the first note sits alone at
        // the end of a pick-up bar.
        XCTAssertEqual(document.bars[1].start, 1.5, accuracy: 1e-9)
        XCTAssertEqual(document.bars[0].beats.last?.notes.first?.midi, 67)
        assertBarsAreFull(document)
    }

    func testThreeFourTime() {
        let notes = (0..<6).map { note(67, beat: Double($0), beats: 1) }
        var waltz = transcription(notes)
        waltz.settings.beatsPerBar = 3
        let document = ScoreBuilder.build(waltz, title: "Test", songDuration: 20)
        XCTAssertEqual(document.beatsPerBar, 3)
        XCTAssertEqual(document.bars.count, 2)
        assertBarsAreFull(document)
    }

    func testDocumentRoundTripsThroughJSON() throws {
        let notes = (0..<8).map { note(60 + $0, beat: Double($0) / 2, beats: 0.5) }
        let document = ScoreBuilder.build(transcription(notes), title: "Round trip", songDuration: 20)
        let decoded = try JSONDecoder().decode(ScoreDocument.self, from: Data(document.json.utf8))
        XCTAssertEqual(decoded, document)
    }

    /// ScoreWeb/score.js reads the document by these names; renaming one breaks the score page.
    func testJSONHasTheFieldsTheScorePageReads() throws {
        let notes = [note(64, beat: 0, beats: 2), note(67, beat: 2, beats: 4)]
        let document = ScoreBuilder.build(transcription(notes), title: "Fields", songDuration: 20)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(document.json.utf8)) as? [String: Any])
        for key in ["title", "tempo", "beatsPerBar", "beatUnit", "keyFifths", "keyMinor", "tuning", "duration", "bars"] {
            XCTAssertNotNil(root[key], "document.\(key)")
        }
        let bars = try XCTUnwrap(root["bars"] as? [[String: Any]])
        let tiedBar = try XCTUnwrap(bars.last)
        for key in ["beats", "sync", "start", "end"] { XCTAssertNotNil(tiedBar[key], "bar.\(key)") }
        let sync = try XCTUnwrap((tiedBar["sync"] as? [[String: Any]])?.first)
        XCTAssertNotNil(sync["ratio"] as? Double, "sync.ratio")
        XCTAssertNotNil(sync["time"] as? Double, "sync.time")
        let beat = try XCTUnwrap((tiedBar["beats"] as? [[String: Any]])?.first)
        for key in ["duration", "dots", "rest", "time", "notes"] { XCTAssertNotNil(beat[key], "beat.\(key)") }
        let tiedNote = try XCTUnwrap((beat["notes"] as? [[String: Any]])?.first)
        XCTAssertNotNil(tiedNote["string"] as? Int, "note.string")
        XCTAssertNotNil(tiedNote["fret"] as? Int, "note.fret")
        XCTAssertEqual(tiedNote["tied"] as? Bool, true, "note.tied")
    }

    func testWrittenPositionsAreKept() throws {
        // E4 written on string 2 (B), fret 5 with the little finger: the suggested fingering would
        // be the open high E string.
        var written = note(64, beat: 0, beats: 2)
        written.string = 4
        written.fret = 5
        written.finger = 4
        let suggested = note(64, beat: 2, beats: 2)
        let document = ScoreBuilder.build(transcription([written, suggested]), title: "Positions", songDuration: 20)
        let notes = document.bars[0].beats.flatMap(\.notes)
        XCTAssertEqual(notes.count, 2)
        XCTAssertEqual(notes[0].string, 5, "alphaTab counts strings from the lowest, starting at 1")
        XCTAssertEqual(notes[0].fret, 5)
        XCTAssertEqual(notes[0].finger, 4)
        XCTAssertEqual(notes[1].fret, 0)
        XCTAssertNil(notes[1].finger)
        // An octave written on purpose isn't dropped as an overtone.
        var low = note(52, beat: 0, beats: 1)
        low.string = 2
        low.fret = 2
        var high = note(64, beat: 0, beats: 1)
        high.amplitude = 0.3
        high.string = 5
        high.fret = 0
        let chord = ScoreBuilder.build(transcription([low, high]), title: "Octave", songDuration: 20)
        XCTAssertEqual(chord.bars[0].beats[0].notes.count, 2)
    }

    func testNotesWithoutPositionsStillDecode() throws {
        let old = try JSONDecoder().decode(DetectedNote.self, from: Data(#"{"p":60,"s":1,"e":2,"a":0.5}"#.utf8))
        XCTAssertNil(old.string)
        XCTAssertNil(old.finger)
        let written = DetectedNote(midi: 60, start: 1, end: 2, amplitude: 0.9, string: 4, fret: 1, finger: 1)
        let data = try JSONEncoder().encode(written)
        XCTAssertEqual(try JSONDecoder().decode(DetectedNote.self, from: data), written)
        let plain = String(data: try JSONEncoder().encode(old), encoding: .utf8) ?? ""
        XCTAssertFalse(plain.contains("\"g\""), "detected notes stay as small on disk as before")
    }

    func testNoNotesStillGivesOneEmptyBar() {
        let document = ScoreBuilder.build(transcription([]), title: "Empty", songDuration: 20)
        XCTAssertEqual(document.bars.count, 1)
        XCTAssertEqual(document.noteCount, 0)
        assertBarsAreFull(document)
    }
}

final class PipelineTests: XCTestCase {
    func testTranscriptionFromActivationsFindsNotesBeatAndKey() throws {
        // Synthetic activations: a G-major arpeggio on every half second for 20 seconds,
        // with a click track as the "song" for the beat.
        let seconds = 20.0
        let sampleCount = Int(seconds * 22_050)
        let frameCount = BasicPitch.outputFrameCount(sampleCount: sampleCount)
        var notes = [Float](repeating: 0, count: frameCount * 88)
        var onsets = [Float](repeating: 0, count: frameCount * 88)
        let arpeggio = [55, 59, 62, 67]
        var noteIndex = 0
        var frame = 0
        while frame < frameCount {
            let time = BasicPitch.frameTime(frame)
            let slot = Int((time - 0.5) / 0.5)
            if time >= 0.5, slot >= noteIndex {
                let pitch = arpeggio[noteIndex % arpeggio.count] - BasicPitch.lowestMIDI
                for f in frame..<min(frameCount, frame + 35) { notes[f * 88 + pitch] = 0.85 }
                onsets[frame * 88 + pitch] = 0.95
                noteIndex += 1
            }
            frame += 1
        }
        var song = [Float](repeating: 0, count: sampleCount)
        var click = 0.5
        while click < seconds - 0.1 {
            let start = Int(click * 22_050)
            for i in 0..<1_500 where start + i < song.count {
                let t = Double(i) / 22_050
                song[start + i] = Float(0.8 * exp(-t * 60) * sin(2 * .pi * 800 * t))
            }
            click += 0.5
        }
        let activations = TranscriptionPipeline.Activations(notes: notes, onsets: onsets, frameCount: frameCount)
        let result = TranscriptionPipeline.transcribe(activations: activations, guitar: song, song: song,
                                                      sourceFileName: "guitar.wav")
        XCTAssertGreaterThan(result.notes.count, 30)
        XCTAssertEqual(Set(result.notes.map(\.midi)), Set(arpeggio))
        XCTAssertEqual(result.tempoBPM, 120, accuracy: 3)
        XCTAssertEqual(result.key, MusicalKey(tonic: 7, mode: .major))
        XCTAssertEqual(result.sourceFileName, "guitar.wav")

        let document = ScoreBuilder.build(result, title: "Arpeggio", songDuration: seconds)
        XCTAssertGreaterThan(document.bars.count, 4)
        XCTAssertEqual(document.keyFifths, 1)
    }
}
