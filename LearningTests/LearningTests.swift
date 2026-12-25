import Foundation
import XCTest
@testable import MusicPracticeCore

/// Tests for the course: the lesson notation, the built-in lessons, the riff generator, the
/// daily challenge and the progress rules.
final class LearningTests: XCTestCase {
    // MARK: - Notation

    func testNotesAndLengths() throws {
        let piece = try TabScript.parse("6:3h. 6:0 | [6:0 5:2]q. -e {Em^}e {Em}e 1:0")
        XCTAssertEqual(piece.barCount, 2)
        XCTAssertEqual(piece.events.map(\.length), [3, 1, 1.5, 0.5, 0.5, 0.5, 1])
        XCTAssertEqual(piece.events[0].notes, [FrettedNote(string: 6, fret: 3, finger: 3)])
        XCTAssertEqual(piece.events[0].notes[0].midi, 43)
        XCTAssertEqual(piece.events[2].notes.map(\.midi), [40, 47])
        XCTAssertTrue(piece.events[3].isRest)
        XCTAssertEqual(piece.events[4].kind, .strumUp)
        XCTAssertTrue(piece.events[4].notes.allSatisfy { $0.string <= 4 }, "up-strums play the thinner strings")
        XCTAssertEqual(piece.events[5].kind, .strumDown)
        XCTAssertEqual(piece.events[5].notes.count, 6)
        XCTAssertEqual(piece.events[5].chord, "Em")
        XCTAssertEqual(piece.events[6].beat, 7)
        XCTAssertEqual(piece.chordNames, ["Em"])
    }

    func testStandardTuning() {
        XCTAssertEqual(FrettedNote(string: 6, fret: 0).midi, 40)
        XCTAssertEqual(FrettedNote(string: 5, fret: 0).midi, 45)
        XCTAssertEqual(FrettedNote(string: 2, fret: 1).midi, 60)
        XCTAssertEqual(FrettedNote(string: 1, fret: 0).midi, 64)
    }

    func testFingersFollowTheHand() throws {
        let piece = try TabScript.parse("@5 6:5 6:7 6:8 @1 6:3")
        XCTAssertEqual(piece.events.map { $0.notes[0].finger }, [1, 3, 4, 3])
        XCTAssertNil(try TabScript.parse("5:0 5:0 5:0 5:0").events[0].notes[0].finger, "open strings need no finger")
        let em = try TabScript.parse("{Em}w")
        XCTAssertEqual(em.events[0].notes.compactMap(\.finger), [2, 3], "chords use their usual fingering")
    }

    func testBadMusicIsRejected() {
        XCTAssertThrowsError(try TabScript.parse("6:0 6:0 6:0 | 6:0 6:0 6:0 6:0"), "a short bar")
        XCTAssertThrowsError(try TabScript.parse("6:0w 6:0"), "a long last bar")
        XCTAssertThrowsError(try TabScript.parse("{Xm7b9}w"), "an unknown chord")
        XCTAssertThrowsError(try TabScript.parse("7:0w"), "a seventh string")
        XCTAssertThrowsError(try TabScript.parse("[5:0 5:2]w"), "two notes on one string")
        XCTAssertThrowsError(try TabScript.parse(""), "nothing")
        XCTAssertThrowsError(try TabScript.parse("6:0 6:0 6:0", beatsPerBar: 1))
        XCTAssertThrowsError(try TabScript.parse("7/8 6:0 6:0 6:0 6:0"), "four beats don't fit in 7/8")
        XCTAssertThrowsError(try TabScript.parse("6:0 7/8 6:0 6:0 6:0"), "a time signature in the middle of a bar")
        XCTAssertThrowsError(try TabScript.parse("7/9 6:0"), "no such time signature")
        XCTAssertThrowsError(try TabScript.parse("7/8=2+2+2 6:0h."), "groups that don't add up")
        XCTAssertThrowsError(try TabScript.parse("6:0e4 6:0e4 6:0e4 6:0e4 6:0h"), "no such tuplet")
        XCTAssertThrowsError(try TabScript.parse("z6:0w"), "an unknown technique")
        XCTAssertThrowsError(try TabScript.parse("n6:1w"), "no harmonic rings there")
        XCTAssertThrowsError(try TabScript.parse("6:3/5w"), "nobody has a fifth finger there")
        XCTAssertThrowsError(try TabScript.parse("6:w"))
        XCTAssertThrowsError(try TabScript.parse("6:3k"))
    }

    func testOddTime() throws {
        let piece = try TabScript.parse("7/8 6:0e 6:0e 6:0e 6:0e 6:0e 6:0e 6:0e | 4/4 6:0w | 13/16 6:0q 6:0q 6:0q 6:0s | 7/8=3+2+2 6:0h. 6:0e")
        XCTAssertEqual(piece.bars.map(\.meter.name), ["7/8", "4/4", "13/16", "7/8"])
        XCTAssertEqual(piece.bars.map(\.start), [0, 3.5, 7.5, 10.75])
        XCTAssertEqual(piece.totalBeats, 14.25)
        XCTAssertEqual(piece.bars[0].meter.groups, [2, 2, 3])
        XCTAssertEqual(piece.bars[0].meter.grouping, "2+2+3")
        XCTAssertNil(piece.bars[1].meter.grouping)
        XCTAssertEqual(piece.bars[2].meter.groups, [4, 4, 3, 2])
        XCTAssertEqual(piece.bars[3].meter.groupStarts, [0, 1.5, 2.5])
        XCTAssertEqual(piece.meters.map(\.name), ["7/8", "4/4", "13/16"])
        XCTAssertEqual(piece.events.map(\.bar), [0, 0, 0, 0, 0, 0, 0, 1, 2, 2, 2, 2, 3, 3])
        for count in 1...24 {
            for unit in [4, 8, 16] {
                let meter = try XCTUnwrap(Meter(count: count, unit: unit))
                XCTAssertEqual(meter.groups.reduce(0, +), count, meter.name)
            }
        }
    }

    func testTuplets() throws {
        let piece = try TabScript.parse("6:0e3 6:0e3 6:0e3 6:0s5 6:0s5 6:0s5 6:0s5 6:0s5 6:0s6 6:0s6 6:0s6 6:0s6 6:0s6 6:0s6 6:0q3 6:0e3 | 6:0q7 6:0q7 6:0q7 6:0q7 6:0q7 6:0q7 6:0q7")
        XCTAssertEqual(piece.barCount, 2)
        XCTAssertEqual(piece.events[0].length, 1.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(piece.events[3].beat, 1, accuracy: 1e-9)
        XCTAssertEqual(piece.events[3].length, 0.2, accuracy: 1e-9)
        XCTAssertEqual(piece.events[8].beat, 2, accuracy: 1e-9)
        XCTAssertEqual(piece.events[14].value, TabEvent.Value(duration: 4, dots: 0, tuplet: 3))
        XCTAssertEqual(piece.events[16].beat, 4, "the next bar starts exactly on the beat")
    }

    func testTechniques() throws {
        let piece = try TabScript.parse("5:5 h5:7 av5:7/3 s5:9/1 | t1:12 n1:12 n4:7 mx6:0 | a[6:0 l5:2]q d{Em} o{Em} u-", position: 5)
        let notes = piece.events.map(\.notes)
        XCTAssertEqual(notes[1][0].techniques, [.legato])
        XCTAssertEqual(notes[2][0].techniques, [.accent, .vibrato])
        XCTAssertEqual(notes[2][0].finger, 3)
        XCTAssertEqual(notes[3][0].finger, 1)
        XCTAssertNil(notes[4][0].finger, "a tap is the picking hand's")
        XCTAssertEqual(notes[4][0].midi, 76)
        XCTAssertEqual(notes[5][0].midi, 76, "the harmonic at fret 12 is an octave up")
        XCTAssertEqual(notes[6][0].midi, 50 + 19, "at fret 7 an octave and a fifth")
        XCTAssertEqual(notes[7][0].techniques, [.palmMute, .dead])
        XCTAssertEqual(notes[8].map(\.techniques), [[.accent], [.accent, .letRing]])
        XCTAssertEqual(piece.events[9].pick, .down)
        XCTAssertTrue(notes[10].allSatisfy(\.isTied))
        XCTAssertEqual(piece.techniques, [.legato, .slide, .tap, .vibrato, .palmMute, .dead, .harmonic, .accent, .letRing])
        for technique in Technique.allCases {
            XCTAssertFalse(technique.title.isEmpty)
            XCTAssertFalse(technique.instruction.isEmpty)
        }
    }

    func testTunings() throws {
        let piece = try TabScript.parse("6:0 5:0 4:0 3:0", tuning: .dropD)
        XCTAssertEqual(piece.events.map { $0.notes[0].midi }, [38, 45, 50, 55])
        XCTAssertTrue(Tuning.standard.changes.isEmpty)
        XCTAssertEqual(Tuning.dropD.changes, [Tuning.Change(string: 6, midi: 38, halfSteps: -2)])
        XCTAssertEqual(Tuning.facgce.midi.map(Tuning.noteName).joined(), "FACGCE")
        XCTAssertEqual(Tuning.facgce.changes.map(\.halfSteps), [1, -2, 1])
        XCTAssertEqual(Tuning.facgce.changes.map(\.string), [6, 4, 2])
        XCTAssertTrue(Tuning.all.allSatisfy { $0.midi.count == 6 })
    }

    // MARK: - From tab to score and sound

    private func lesson(_ tab: String, tempo: Int = 60, beatsPerBar: Int = 4, repeats: Int = 1, tuning: Tuning = .standard) -> Lesson {
        Lesson(id: "test", title: "Test", summary: "", kind: .riff, steps: ["Play it."], tempo: tempo, beatsPerBar: beatsPerBar,
               tab: tab, repeats: repeats, tuning: tuning)
    }

    func testTheScoreIsWrittenAsTheTabSays() throws {
        let score = try LessonScore.document(for: lesson("7/8 t1:12e3 h1:5e3 h1:8e3 6:0e 6:0e 6:0e 6:0e 6:0e | 4/4 u6:0h. o6:0", repeats: 2, tuning: .dropD))
        XCTAssertEqual(score.bars.count, 4)
        XCTAssertEqual(score.bars.map { $0.meter ?? [] }, [[7, 8], [4, 4], [7, 8], [4, 4]])
        XCTAssertEqual([score.beatsPerBar, score.beatUnit], [7, 8])
        XCTAssertEqual(score.tuning, [64, 59, 55, 50, 45, 38])
        XCTAssertEqual(score.tuningName, "Drop D")
        let first = score.bars[0]
        XCTAssertEqual(first.start, 3.5, accuracy: 1e-9, "one bar of 7/8 to count in")
        XCTAssertEqual(first.end, 7, accuracy: 1e-9)
        XCTAssertEqual(first.beats[0].tuplet, [3, 2])
        XCTAssertEqual(first.beats[0].notes[0].technique, ["tap"])
        XCTAssertEqual(first.beats[0].notes[0].string, 6, "alphaTab counts strings from the lowest")
        XCTAssertEqual(first.beats[1].notes[0].technique, ["legato"])
        XCTAssertNil(first.beats[3].tuplet)
        XCTAssertNil(first.beats[3].notes[0].technique)
        XCTAssertEqual(score.bars.map { $0.groups ?? [] }, [[2, 2, 3], [], [2, 2, 3], []])
        XCTAssertEqual(first.sync.map(\.ratio), [0, 2.0 / 7, 4.0 / 7])
        XCTAssertEqual(first.sync.map(\.time), [3.5, 4.5, 5.5])
        XCTAssertEqual(score.bars[1].beats[0].pick, "up")
        XCTAssertEqual(score.bars[1].beats[0].dots, 1)
        XCTAssertTrue(score.bars[1].beats[1].notes[0].tied)
        XCTAssertEqual(score.bars[2].start, score.bars[1].end, accuracy: 1e-9)
        XCTAssertEqual(score.bars.map(\.lastCount), [0.5, 1, 0.5, 1])
        XCTAssertEqual(try LessonScore.document(for: lesson("13/16 6:0h. 6:0s")).bars[0].lastCount, 0.5, "two sixteenths")
        // Songs' scores don't change: nothing about techniques in what the page gets.
        XCTAssertFalse(try LessonScore.document(for: lesson("6:0w")).json.contains("technique"))
    }

    func testTheClickFollowsTheTimeSignature() throws {
        func clicks(_ tab: String, beatsPerBar: Int = 4) throws -> [LessonTimeline.Click] {
            let lesson = self.lesson(tab, beatsPerBar: beatsPerBar)
            return LessonTimeline(lesson: lesson, piece: try lesson.piece()).clicks
        }
        let plain = try clicks("6:0w | 6:0w")
        XCTAssertEqual(plain.map(\.time), (0..<12).map(Double.init))
        XCTAssertEqual(plain.map { $0.weight == .bar }, (0..<12).map { $0 % 4 == 0 })
        let odd = try clicks("7/8 6:0h. 6:0e")
        XCTAssertEqual(odd.map(\.time), (0..<14).map { Double($0) / 2 })
        XCTAssertEqual(odd.prefix(7).map(\.weight), [.bar, .light, .beat, .light, .beat, .light, .light])
        XCTAssertEqual(try clicks("13/16 6:0h. 6:0s").prefix(4).map(\.time), [0, 1, 2, 2.75], "only the groups in x/16")
        XCTAssertEqual(try clicks("5/4=3+2 6:0w 6:0").prefix(5).map(\.weight), [.bar, .light, .light, .beat, .light], "every beat in x/4")
        let short = try clicks("2/4 6:0h")
        XCTAssertEqual(short.count, 6, "a very short bar is counted in twice")
        XCTAssertEqual(LessonTimeline(lesson: lesson("2/4 6:0h"), piece: try lesson("2/4 6:0h").piece()).time(ofBeat: 0, pass: 0), 4)
    }

    private func steps(_ tab: String, repeats: Int = 1) throws -> [LessonPerformance.Step] {
        let lesson = self.lesson(tab, repeats: repeats)
        return LessonPerformance.steps(for: LessonTimeline(lesson: lesson, piece: try lesson.piece()))
    }

    func testPlainNotesArePluckedAndDamped() throws {
        let steps = try self.steps("6:3h 5:0h")
        XCTAssertEqual(steps.map { ($0.time * 100).rounded() }, [400, 592, 600, 792])
        XCTAssertEqual(steps[0].command, .pluck(id: 1, midi: 43, string: 0, velocity: 0.82))
        XCTAssertEqual(steps[1].command, .release(id: 1))
        XCTAssertEqual(steps[2].command, .pluck(id: 2, midi: 45, string: 1, velocity: 0.74))
    }

    func testSlursKeepTheStringRinging() throws {
        let steps = try self.steps("5:5 h5:7 s5:10 5:5")
        // The first two notes are never damped: the string carries on into the next note.
        XCTAssertEqual(steps.compactMap { step -> Int? in
            if case let .release(id) = step.command { return id } else { return nil }
        }, [3, 4])
        guard case let .slur(_, midi, string, velocity) = steps[1].command else { return XCTFail("a hammer-on") }
        XCTAssertEqual(steps[1].time, 5)
        XCTAssertEqual([midi, string], [52, 1])
        XCTAssertGreaterThan(velocity, 0)
        // The slide passes the frets in between and lands on the beat.
        let slide = steps.filter { if case .slur(3, _, _, _) = $0.command { return true } else { return false } }
        XCTAssertEqual(slide.count, 3)
        XCTAssertEqual(slide.last?.time, 6)
        XCTAssertTrue(slide.dropLast().allSatisfy { $0.time > 5.8 && $0.time < 6 })
    }

    func testTiedNotesArePlayedOnce() throws {
        let steps = try self.steps("6:0h. 5:2 | o5:2h 6:0h")
        XCTAssertEqual(steps.count, 6)
        XCTAssertEqual(steps.first { $0.command == .release(id: 2) }?.time ?? 0, 9.92, accuracy: 1e-9)
    }

    func testBendsMutesAndHarmonics() throws {
        let steps = try self.steps("b3:7h rv2:8h | m6:0 x6:0 n1:12h")
        let bends = steps.filter { if case .bend = $0.command { return true } else { return false } }
        XCTAssertEqual(bends.count, 3, "up, and up and down")
        XCTAssertTrue(steps.contains { if case .vibrato(4, _) = $0.command { return true } else { return false } })
        XCTAssertTrue(steps.contains { if case .play(_, 40, 0, _, .palmMuted) = $0.command { return true } else { return false } })
        XCTAssertTrue(steps.contains { if case .play(_, 40, 0, _, .dead) = $0.command { return true } else { return false } })
        XCTAssertTrue(steps.contains { if case .play(_, 76, 5, _, .harmonic) = $0.command { return true } else { return false } })
        XCTAssertEqual(steps.map(\.time), steps.map(\.time).sorted())
    }

    // MARK: - Chords

    func testEveryChordInTheLibrarySpellsItsName() throws {
        let intervals: [String: Set<Int>] = [
            "": [0, 4, 7], "m": [0, 3, 7], "5": [0, 7], "7": [0, 4, 7, 10], "maj7": [0, 4, 7, 11], "m7": [0, 3, 7, 10],
            "sus2": [0, 2, 7], "sus4": [0, 5, 7], "7sus4": [0, 5, 7, 10], "add9": [0, 2, 4, 7], "m(add9)": [0, 2, 3, 7],
            "6": [0, 4, 7, 9], "m6": [0, 3, 7, 9], "9": [0, 2, 4, 7, 10], "maj9": [0, 2, 4, 7, 11], "m9": [0, 2, 3, 7, 10],
            "13": [0, 4, 7, 9, 10], "7♯9": [0, 3, 4, 7, 10], "dim": [0, 3, 6], "dim7": [0, 3, 6, 9], "m7♭5": [0, 3, 6, 10],
            "aug": [0, 4, 8],
        ]
        let letters = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        func pitchClass(_ note: Substring) -> Int {
            (letters[String(note.prefix(1))]! + (note.contains("♯") ? 1 : 0) + (note.contains("♭") ? 11 : 0)) % 12
        }
        XCTAssertGreaterThanOrEqual(ChordLibrary.chords.count, 80)
        XCTAssertEqual(Set(ChordLibrary.chords.map(\.id)).count, ChordLibrary.chords.count, "no shape twice")
        for chord in ChordLibrary.chords {
            let halves = chord.name.split(separator: "/")
            let rootLength = halves[0].dropFirst().hasPrefix("♯") || halves[0].dropFirst().hasPrefix("♭") ? 2 : 1
            let root = pitchClass(halves[0].prefix(rootLength))
            var expected = try XCTUnwrap(intervals[String(halves[0].dropFirst(rootLength))], chord.name)
            let sounded = Set(chord.notes.map { ($0.midi - root + 120) % 12 })
            if halves.count > 1 { expected.insert((pitchClass(halves[1]) - root + 12) % 12) }
            XCTAssertTrue(sounded.isSubset(of: expected), "\(chord.id): \(sounded)")
            // The fifth may be left out of a big chord, nothing else.
            XCTAssertTrue(expected.subtracting(sounded).isSubset(of: [7]), "\(chord.id): \(sounded)")
            XCTAssertEqual(chord.notes.map(\.midi).min()! % 12, halves.count > 1 ? pitchClass(halves[1]) : root, "\(chord.id): bass")
            XCTAssertFalse(chord.fullName.isEmpty)
        }
        XCTAssertEqual(ChordLibrary.chord(named: "F♯m7")?.fullName, "F♯ minor seventh")
        XCTAssertEqual(ChordLibrary.chord(named: "D/F♯")?.fullName, "D major with F♯ in the bass")
    }

    func testEveryChordFitsAHand() {
        for chord in ChordLibrary.chords {
            XCTAssertEqual(chord.frets.count, 6, chord.id)
            XCTAssertEqual(chord.fingers.count, 6, chord.id)
            let pressed = chord.notes.filter { $0.fret > 0 }
            XCTAssertTrue(pressed.allSatisfy { (1...4).contains($0.finger ?? 0) }, "\(chord.id): every fretted note has a finger")
            XCTAssertTrue(chord.notes.filter { $0.fret == 0 }.allSatisfy { $0.finger == nil }, chord.id)
            let frets = pressed.map(\.fret)
            XCTAssertLessThanOrEqual((frets.max() ?? 0) - (frets.min() ?? 0), 3, chord.id)
            for (_, held) in Dictionary(grouping: pressed, by: \.finger) {
                XCTAssertEqual(Set(held.map(\.fret)).count, 1, "\(chord.id): a finger holds one fret")
            }
            XCTAssertTrue(pressed.allSatisfy { (chord.firstFret...(chord.firstFret + 4)).contains($0.fret) }, "\(chord.id): fits the diagram")
        }
        XCTAssertEqual(ChordLibrary.chord(named: "Bm")?.barre?.fret, 2)
        XCTAssertNil(ChordLibrary.chord(named: "C")?.barre)
        XCTAssertEqual(ChordLibrary.chord(withFrets: [1: 3, 2: 2, 3: 0, 4: 1, 5: 0])?.name, "C")
        XCTAssertNil(ChordLibrary.chord(withFrets: [0: 9]))
    }

    func testChordNotesAreSpelledLikeTheChord() {
        func spelled(_ name: String) -> String {
            let chord = ChordLibrary.chord(named: name)!
            return GuitarChord.noteNames(chord.notes.map(\.midi), in: name).joined(separator: " ")
        }
        XCTAssertEqual(spelled("Cm"), "C G C E♭ G")
        XCTAssertEqual(spelled("F♯m"), "F♯ C♯ F♯ A C♯ F♯")
        XCTAssertEqual(spelled("Fm"), "F C F A♭ C F")
        XCTAssertEqual(spelled("C♯"), "C♯ G♯ C♯ E♯ G♯")
        XCTAssertEqual(spelled("Bdim7"), "B F A♭ D")
        XCTAssertEqual(spelled("Caug"), "C E G♯ C E")
        XCTAssertEqual(spelled("E7♯9"), "E G♯ D G")
        XCTAssertEqual(spelled("Am/G"), "G A E A C E")
        // Every name is the note that sounds.
        let naturals: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        for chord in ChordLibrary.chords {
            let midis = chord.notes.map(\.midi)
            for (midi, name) in zip(midis, GuitarChord.noteNames(midis, in: chord.name)) {
                let sign = name.dropFirst()
                let pitch = naturals[name.first!]! + (sign == "♯" ? 1 : sign == "♭" ? -1 : 0)
                XCTAssertEqual((midi - pitch) % 12, 0, "\(chord.name): \(name)")
                XCTAssertLessThanOrEqual(sign.count, 1, "\(chord.name): \(name)")
            }
        }
    }

    func testSearchingChords() {
        func names(_ text: String) -> [String] { ChordLibrary.matching(text).map(\.name) }
        XCTAssertEqual(names("").count, ChordLibrary.chords.count)
        XCTAssertEqual(names("am7"), ["Am7"])
        XCTAssertTrue(names("F#").contains("F♯m") && names("F#").allSatisfy { $0.hasPrefix("F♯") })
        XCTAssertTrue(names("bb").contains("B♭m"))
        XCTAssertTrue(names("sus4").contains("Dsus4"))
        XCTAssertTrue(names("diminished").contains("Bdim"))
        XCTAssertTrue(names("H").isEmpty)
    }

    // MARK: - The course

    func testEveryLessonIsPlayable() throws {
        XCTAssertEqual(Curriculum.units.map(\.level), Array(1...25))
        XCTAssertEqual(Set(Curriculum.lessons.map(\.id)).count, Curriculum.lessons.count, "lesson IDs are unique")
        for unit in Curriculum.units {
            XCTAssertTrue((3...6).contains(unit.lessons.count), "level \(unit.level) has \(unit.lessons.count) lessons")
            for lesson in unit.lessons {
                let piece = try lesson.piece()
                XCTAssertGreaterThan(piece.barCount, 0, lesson.id)
                XCTAssertTrue((50...(unit.tier == .essentials ? 130 : 140)).contains(lesson.tempo), lesson.id)
                XCTAssertFalse(lesson.steps.isEmpty, lesson.id)
                for event in piece.events {
                    XCTAssertEqual(Set(event.notes.map(\.string)).count, event.notes.count, "\(lesson.id): one note per string")
                    for note in event.notes {
                        XCTAssertTrue((1...6).contains(note.string), lesson.id)
                        XCTAssertTrue((0...(unit.tier == .essentials ? 12 : 20)).contains(note.fret), lesson.id)
                        if note.fret == 0 || !note.techniques.isDisjoint(with: [.tap, .harmonic]) {
                            XCTAssertNil(note.finger, lesson.id)
                        } else {
                            XCTAssertTrue((1...4).contains(note.finger ?? 0), "\(lesson.id) fret \(note.fret)")
                        }
                    }
                }
                XCTAssertFalse(piece.events.allSatisfy(\.isRest), lesson.id)
            }
        }
    }

    func testTiersCoverTheCourse() {
        XCTAssertEqual(LessonTier.allCases.flatMap { Array($0.levels) }, Curriculum.units.map(\.level))
        for tier in LessonTier.allCases {
            let units = Curriculum.units(in: tier)
            XCTAssertEqual(units.map(\.level), Array(tier.levels))
            // Every tier after the first ends with its boss, and there are no others.
            let bosses = units.flatMap(\.lessons).filter { $0.kind == .boss }
            XCTAssertEqual(bosses.map(\.id), tier == .essentials ? [] : [units.last?.lessons.last?.id])
        }
    }

    func testSlursStartFromANote() throws {
        for lesson in Curriculum.lessons {
            // The last note on each string and when it ends.
            var last: [Int: (note: FrettedNote, end: Double)] = [:]
            for event in try lesson.piece().events {
                for note in event.notes {
                    let label = "\(lesson.id), bar \(event.bar + 1): \(note.string):\(note.fret)"
                    if !note.techniques.isDisjoint(with: [.legato, .slide]) {
                        if let before = last[note.string] {
                            XCTAssertNotEqual(before.note.fret, note.fret, label)
                            let rings = !before.note.techniques.isDisjoint(with: [.letRing, .tap, .hammer])
                            XCTAssertTrue(rings || event.beat - before.end < 0.01, "\(label) slurs across a gap")
                        } else {
                            XCTFail("\(label) has nothing to slur from")
                        }
                    }
                    if note.isTied { XCTAssertEqual(last[note.string]?.note.fret, note.fret, label) }
                }
                for note in event.notes { last[note.string] = (note, event.beat + event.length) }
            }
        }
    }

    func testNewLevelsTeachWhatTheyPromise() throws {
        func pieces(_ level: Int) throws -> [TabPiece] { try Curriculum.units[level - 1].lessons.map { try $0.piece() } }
        func uses(_ technique: Technique, _ level: Int) throws -> Bool { try pieces(level).contains { $0.techniques.contains(technique) } }
        XCTAssertTrue(try uses(.legato, 11) && uses(.slide, 11))
        XCTAssertTrue(try uses(.bend, 12) && uses(.bendRelease, 12) && uses(.halfBend, 12) && uses(.vibrato, 12))
        XCTAssertTrue(try pieces(14).allSatisfy { $0.meters.contains { $0.name != "4/4" } }, "level 14 is all odd time")
        XCTAssertTrue(try uses(.harmonic, 15) && uses(.palmMute, 15))
        XCTAssertTrue(try pieces(16).allSatisfy { $0.techniques.contains(.tap) })
        XCTAssertEqual(Set(Curriculum.units[16].lessons.map(\.tuning)), [.facgce, .standard])
        XCTAssertTrue(try pieces(18).allSatisfy { $0.events.contains { $0.pick == .down } && $0.events.contains { $0.pick == .up } })
        XCTAssertTrue(try pieces(19).contains { $0.events.contains { $0.value.tuplet == 5 } }, "quintuplets")
        XCTAssertTrue(try pieces(22).contains { $0.meters.contains { $0.name == "13/16" } })
        XCTAssertTrue(try uses(.hammer, 23))
        // Faster and faster: the most notes a second in any lesson of a tier.
        func speed(_ tier: LessonTier) throws -> Double {
            try Curriculum.units(in: tier).flatMap(\.lessons).map { lesson in
                let piece = try lesson.piece()
                return Double(piece.events.filter { !$0.isRest }.count) / piece.totalBeats * Double(lesson.tempo) / 60
            }.max() ?? 0
        }
        XCTAssertLessThan(try speed(.essentials), try speed(.advanced))
        XCTAssertLessThan(try speed(.advanced), try speed(.master))
        XCTAssertLessThan(try speed(.master), try speed(.god))
    }

    func testLessonsOnlyUseWhatTheyTeach() throws {
        func notes(_ level: Int) throws -> [FrettedNote] {
            try Curriculum.units[level - 1].lessons.flatMap { try $0.piece().events.flatMap(\.notes) }
        }
        XCTAssertTrue(try notes(1).allSatisfy { $0.fret == 0 }, "level 1 is open strings only")
        XCTAssertTrue(try notes(2).allSatisfy { $0.fret <= 3 }, "level 2 stays in the first frets")
        XCTAssertTrue(try notes(3).allSatisfy { $0.fret <= 3 }, "level 3 stays in the first frets")
        let firstChords = Set(["Em", "Am", "C", "G", "D", "A"])
        for lesson in Curriculum.units[3].lessons {
            XCTAssertTrue(try Set(lesson.piece().chordNames).isSubset(of: firstChords), lesson.id)
        }
        for lesson in Curriculum.units[6].lessons {
            XCTAssertTrue(try lesson.piece().events.flatMap(\.notes).allSatisfy { (5...8).contains($0.fret) },
                          "\(lesson.id) stays in the box")
        }
    }

    func testSongsStartAndEndOnTheRightNotes() throws {
        func melody(_ id: String) throws -> [Int] {
            try XCTUnwrap(Curriculum.lesson(id: id)).piece().events.filter { !$0.isRest }.map { $0.notes[0].midi }
        }
        XCTAssertEqual(try melody("3-2").prefix(4), [64, 62, 60, 62], "Mary had a little...")
        XCTAssertEqual(try melody("3-2").last, 60)
        XCTAssertEqual(try melody("3-3").prefix(6), [55, 55, 62, 62, 64, 64], "Twinkle, twinkle, little...")
        XCTAssertEqual(try melody("3-4").prefix(4), [64, 64, 65, 67], "Ode to Joy")
        XCTAssertEqual(try melody("3-5").prefix(3), [64, 64, 64], "Jingle bells")
        XCTAssertEqual(try melody("9-3").prefix(5), [64, 63, 64, 63, 64], "Für Elise")
        XCTAssertEqual(try melody("9-2").last, 57, "Greensleeves ends on A")
        XCTAssertEqual(try melody("9-4").first, 62, "Minuet in G starts on D")
        XCTAssertEqual(try melody("13-3").prefix(11), [59, 59, 59, 59, 59, 59, 59, 59, 64, 66, 68], "William Tell")
        XCTAssertEqual(try melody("13-5").prefix(13), [47, 49, 50, 52, 54, 50, 54, 53, 49, 53, 52, 48, 52], "Mountain King")
        XCTAssertEqual(try melody("15-1").prefix(8), [48, 52, 55, 60, 64, 55, 60, 64], "Prelude in C")
        XCTAssertEqual(try melody("20-1").prefix(14), [81, 78, 79, 81, 78, 79, 81, 69, 71, 73, 74, 76, 78, 79], "Canon in D")
        XCTAssertEqual(try melody("20-2").prefix(8), [43, 50, 59, 57, 59, 50, 59, 50], "Cello Suite No. 1")
        XCTAssertEqual(try melody("20-3").prefix(9), [69, 67, 69, 67, 65, 64, 62, 61, 62], "Toccata")
        XCTAssertEqual(try melody("24-1").prefix(9), [59, 57, 56, 57, 60, 62, 60, 59, 60], "Turkish March")
        XCTAssertEqual(try melody("24-2").prefix(12), [69, 69, 69, 72, 71, 69, 76, 64, 64, 68, 66, 64], "Caprice No. 24")
        XCTAssertEqual(try melody("24-3").prefix(8), [56, 61, 64, 68, 61, 64, 68, 73], "Moonlight, third movement")
        XCTAssertEqual(try melody("24-4").prefix(16), [64, 63, 62, 61, 60, 65, 64, 63, 64, 63, 62, 61, 60, 61, 62, 63], "Bumblebee")
        // Tapped with the right hand, the minuet's melody is the one from level 9, an octave higher.
        let minuet = try XCTUnwrap(Curriculum.lesson(id: "23-3")).piece().events.compactMap { event in
            event.notes.first { $0.techniques.contains(.tap) }?.midi
        }
        let original = try melody("9-4")
        XCTAssertEqual(minuet.prefix(12).map { $0 - 12 }, Array(original.prefix(12)))
    }

    func testContentKeyChangesWithTheMusic() throws {
        let lesson = try XCTUnwrap(Curriculum.lesson(id: "1-1"))
        let changed = Lesson(id: lesson.id, title: lesson.title, summary: lesson.summary, kind: lesson.kind,
                             steps: lesson.steps, tempo: lesson.tempo + 5, tab: lesson.tab)
        XCTAssertNotEqual(lesson.contentKey, changed.contentKey)
        XCTAssertEqual(lesson.contentKey, try XCTUnwrap(Curriculum.lesson(id: "1-1")).contentKey)
        XCTAssertNotEqual(self.lesson("6:0w").contentKey, self.lesson("6:0w", tuning: .dropD).contentKey)
    }

    // MARK: - Generated riffs

    func testGeneratedRiffsArePlayableAtEveryLevel() throws {
        let firstChords = Set(["Em", "Am", "C", "G", "D", "A", "E"])
        for level in RiffGenerator.levels {
            for style in RiffStyle.allCases {
                for seed in UInt64(0)..<30 {
                    let riff = RiffGenerator.make(level: level, style: style, seed: seed)
                    let lesson = riff.lesson
                    let piece: TabPiece
                    do {
                        piece = try lesson.piece()
                    } catch {
                        XCTFail("level \(level) \(style) seed \(seed): \(error)\n\(lesson.tab)")
                        continue
                    }
                    let label = "level \(level) \(style) seed \(seed): \(lesson.tab)"
                    let notes = piece.events.flatMap(\.notes)
                    XCTAssertFalse(notes.isEmpty, label)
                    XCTAssertTrue((2...8).contains(piece.barCount), label)
                    XCTAssertTrue((55...132).contains(lesson.tempo), label)
                    if style == .math || [14, 17, 22].contains(level) {
                        XCTAssertTrue(piece.meters.contains { $0.name != "4/4" }, label)
                    }
                    XCTAssertFalse(lesson.title.isEmpty)
                    switch level {
                    case 1:
                        XCTAssertTrue(notes.allSatisfy { $0.fret == 0 }, label)
                    case 2, 3:
                        XCTAssertTrue(notes.allSatisfy { $0.fret <= 3 }, label)
                    case 4, 5:
                        XCTAssertTrue(piece.events.allSatisfy { $0.isRest || $0.kind != .picked }, label)
                        XCTAssertTrue(Set(piece.chordNames).isSubset(of: firstChords), label)
                    case 7:
                        XCTAssertTrue(notes.allSatisfy { (5...8).contains($0.fret) }, label)
                    default:
                        XCTAssertTrue(notes.allSatisfy { $0.fret <= (level > 10 ? 19 : 12) }, label)
                    }
                    if [1, 2, 3, 7, 9].contains(level) {
                        // Melodies come home: the last note is the key's root.
                        let last = try XCTUnwrap(piece.events.last { !$0.isRest }?.notes.first)
                        XCTAssertEqual(last.midi % 12, lesson.key.tonic, label)
                    }
                    for note in notes where note.fret > 0 && note.techniques.isDisjoint(with: [.tap, .harmonic]) {
                        XCTAssertTrue((1...4).contains(note.finger ?? 0), label)
                    }
                }
            }
        }
    }

    func testGeneratedRiffsRepeatExactlyForTheSameSeed() {
        for level in RiffGenerator.levels {
            let a = RiffGenerator.make(level: level, style: .rock, seed: 42)
            let b = RiffGenerator.make(level: level, style: .rock, seed: 42)
            XCTAssertEqual(a, b)
            let variety = Set((0..<30).map { RiffGenerator.make(level: level, style: .rock, seed: UInt64($0)).lesson.tab })
            XCTAssertGreaterThan(variety.count, 10, "level \(level) riffs vary")
        }
        XCTAssertEqual(RiffGenerator.make(level: 0, style: .folk, seed: 1).level, 1)
        XCTAssertEqual(RiffGenerator.make(level: 99, style: .folk, seed: 1).level, 25)
    }

    func testLevel25UsesDistinctGenreNotePatterns() throws {
        let signatures = try RiffStyle.allCases.map { style -> String in
            let riff = RiffGenerator.make(level: 25, style: style, seed: 20261224)
            let piece = try riff.lesson.piece()
            return piece.events.flatMap { $0.notes.map(\\.midi) }.map(String.init).joined(separator: ",")
        }
        XCTAssertEqual(Set(signatures).count, RiffStyle.allCases.count,
                       "level 25 should compose a different note pattern for every genre")
    }

    func testLevel25ChangesItsNotePatternForNewSeeds() throws {
        let signatures = try (1...40).map { seed -> String in
            let riff = RiffGenerator.make(level: 25, style: .rock, seed: UInt64(seed))
            let piece = try riff.lesson.piece()
            return piece.events.flatMap { $0.notes.map(\\.midi) }.map(String.init).joined(separator: ",")
        }
        XCTAssertGreaterThan(Set(signatures).count, 35,
                             "new generations should produce genuinely different note sequences")
    }

    // MARK: - Daily challenge

    func testTheDailyChallengeChangesOncePerDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 6, minute: 37))!
        let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 23, minute: 59))!
        let tomorrow = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 0, minute: 1))!
        let today = DailyChallenge.dayKey(for: morning, calendar: calendar)
        XCTAssertEqual(today, "2026-12-21")
        XCTAssertEqual(DailyChallenge.dayKey(for: evening, calendar: calendar), today)
        XCTAssertEqual(DailyChallenge.dayKey(for: tomorrow, calendar: calendar), "2026-12-22")
        XCTAssertEqual(DailyChallenge.make(dayKey: today, level: 3), DailyChallenge.make(dayKey: today, level: 3))
        XCTAssertNotEqual(DailyChallenge.make(dayKey: today, level: 3).lesson.tab,
                          DailyChallenge.make(dayKey: "2026-12-22", level: 3).lesson.tab)
        XCTAssertEqual(DailyChallenge.make(dayKey: today, level: 3).level, 3)
        let release = DailyChallenge.nextRelease(after: morning, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.day, .hour, .minute], from: release),
                       DateComponents(day: 22, hour: 0, minute: 0))
        XCTAssertEqual(DailyChallenge.dayKey(before: "2027-01-01"), "2026-12-31")
        XCTAssertEqual(DailyChallenge.dayKey(before: "2024-03-01"), "2024-02-29")
        XCTAssertNil(DailyChallenge.dayKey(before: "yesterday"))
        // A different style each day, over a week.
        let styles = Set((1...7).compactMap { DailyChallenge.shifted(today, by: $0) }.map { DailyChallenge.make(dayKey: $0, level: 5).style })
        XCTAssertGreaterThan(styles.count, 1)
        // Odd time only once the course has taught it.
        func stylesInAYear(_ level: Int) -> Set<RiffStyle> {
            Set((1...365).compactMap { DailyChallenge.shifted(today, by: $0) }.map { DailyChallenge.make(dayKey: $0, level: level).style })
        }
        XCTAssertFalse(stylesInAYear(13).contains(.math))
        XCTAssertEqual(stylesInAYear(14), Set(RiffStyle.allCases))
    }

    // MARK: - Progress

    func testStarsUnlockTheNextLesson() {
        var progress = LearningProgress()
        let lessons = Curriculum.lessons
        XCTAssertTrue(progress.isUnlocked(lessons[0].id))
        XCTAssertFalse(progress.isUnlocked(lessons[1].id))
        XCTAssertEqual(progress.nextLesson()?.id, lessons[0].id)
        XCTAssertEqual(progress.level(), 1)

        let slow = progress.recordLesson(lessons[0].id, speed: 0.6)
        XCTAssertEqual(slow.stars, 1)
        XCTAssertEqual(slow.points, 10)
        XCTAssertTrue(progress.isUnlocked(lessons[1].id))
        XCTAssertEqual(progress.nextLesson()?.id, lessons[1].id)

        let full = progress.recordLesson(lessons[0].id, speed: 1)
        XCTAssertEqual(full.stars, 3)
        XCTAssertEqual(full.previousBest, 1)
        XCTAssertEqual(full.points, 20)
        let again = progress.recordLesson(lessons[0].id, speed: 0.75)
        XCTAssertEqual(again.stars, 2)
        XCTAssertEqual(again.points, 0, "a worse run doesn't lower the best")
        XCTAssertEqual(progress.stars(for: lessons[0].id), 3)
        XCTAssertEqual(LearningProgress.stars(forSpeed: 0.75), 2)
        XCTAssertEqual(LearningProgress.stars(forSpeed: 0.5), 1)
    }

    func testFinishingALevelMovesUp() {
        var progress = LearningProgress()
        let level1 = Curriculum.units[0].lessons
        var last = LessonReward(stars: 0, previousBest: 0, points: 0, levelBefore: 1, levelAfter: 1, streak: nil)
        for lesson in level1 {
            XCTAssertFalse(last.leveledUp)
            last = progress.recordLesson(lesson.id, speed: 1)
        }
        XCTAssertTrue(last.leveledUp)
        XCTAssertEqual(last.levelAfter, 2)
        XCTAssertEqual(last.points, 30 + LearningProgress.levelBonus)
        XCTAssertEqual(progress.level(), 2)
        XCTAssertEqual(progress.completion(of: Curriculum.units[0]).done, level1.count)
        XCTAssertEqual(progress.nextLesson()?.id, Curriculum.units[1].lessons[0].id)
    }

    func testSkippingAhead() {
        var progress = LearningProgress()
        progress.skipAhead(to: "4-1")
        XCTAssertEqual(progress.level(), 4)
        XCTAssertEqual(progress.nextLesson()?.id, "4-1")
        XCTAssertTrue(progress.isUnlocked("2-3"))
        XCTAssertFalse(progress.isUnlocked("4-2"))
        _ = progress.recordLesson("4-1", speed: 1)
        XCTAssertTrue(progress.isUnlocked("4-2"))
        XCTAssertEqual(progress.nextLesson()?.id, "4-2")
    }

    func testEverythingFinished() {
        var progress = LearningProgress()
        for lesson in Curriculum.lessons { _ = progress.recordLesson(lesson.id, speed: 1) }
        XCTAssertNil(progress.nextLesson())
        XCTAssertEqual(progress.level(), 25)
        let stars = Curriculum.units.reduce(0) { $0 + $1.lessons.count * 3 * $1.tier.pointsPerStar }
        XCTAssertEqual(progress.points, stars + Curriculum.units.count * LearningProgress.levelBonus + 3 * LearningProgress.bossBonus)
    }

    func testWhoeverFinishedTheOldCourseGoesOn() {
        var progress = LearningProgress()
        for lesson in Curriculum.units(in: .essentials).flatMap(\.lessons) { _ = progress.recordLesson(lesson.id, speed: 0.8) }
        XCTAssertEqual(progress.level(), 11)
        XCTAssertEqual(progress.nextLesson()?.id, "11-1")
    }

    func testABossHasToBeBeaten() throws {
        var progress = LearningProgress()
        let boss = try XCTUnwrap(Curriculum.units[14].lessons.last)
        progress.skipAhead(to: boss.id)
        let slow = progress.recordLesson(boss.id, speed: 0.6)
        XCTAssertEqual(slow.stars, 1)
        XCTAssertFalse(slow.isPassed)
        XCTAssertFalse(slow.leveledUp)
        XCTAssertFalse(progress.isUnlocked("16-1"), "0.75× opens the next tier, not 0.6×")
        XCTAssertEqual(progress.nextLesson()?.id, boss.id)
        let beaten = progress.recordLesson(boss.id, speed: 0.75)
        XCTAssertTrue(beaten.isPassed)
        XCTAssertEqual(beaten.openedTier, .master)
        XCTAssertEqual(beaten.points, LessonTier.advanced.pointsPerStar + LearningProgress.bossBonus)
        XCTAssertEqual(progress.level(), 16)
        // An ordinary level doesn't open a tier.
        var other = LearningProgress()
        for lesson in Curriculum.units[0].lessons { XCTAssertNil(other.recordLesson(lesson.id, speed: 1).openedTier) }
    }

    func testCrowns() {
        var progress = LearningProgress()
        XCTAssertFalse(progress.recordLesson("1-1", speed: 1).crown)
        let fast = progress.recordLesson("1-1", speed: 1.1)
        XCTAssertTrue(fast.crown && fast.isNewCrown)
        XCTAssertEqual(fast.points, LearningProgress.crownPoints)
        XCTAssertTrue(progress.hasCrown("1-1"))
        let again = progress.recordLesson("1-1", speed: 1.25)
        XCTAssertTrue(again.crown)
        XCTAssertFalse(again.isNewCrown)
        XCTAssertEqual(again.points, 0)
        XCTAssertFalse(progress.recordLesson("1-2", speed: 0.9, fromMemory: true).crown, "from memory it takes full speed")
        XCTAssertTrue(progress.recordLesson("1-2", speed: 1, fromMemory: true).crown)
        XCTAssertEqual(progress.crowns, ["1-1", "1-2"])
    }

    func testDailyStreaks() {
        var progress = LearningProgress()
        let first = progress.recordChallenge(day: "2026-12-19", speed: 1)
        XCTAssertEqual(first.streak, 1)
        XCTAssertEqual(first.points, LearningProgress.challengePoints + 10)
        XCTAssertEqual(progress.recordChallenge(day: "2026-12-20", speed: 0.6).streak, 2)
        let third = progress.recordChallenge(day: "2026-12-21", speed: 0.6)
        XCTAssertEqual(third.streak, 3)
        XCTAssertEqual(third.points, LearningProgress.challengePoints + 10, "the streak adds 5 points a day")
        XCTAssertEqual(progress.recordChallenge(day: "2026-12-21", speed: 0.6).points, 0, "once a day")
        XCTAssertEqual(progress.currentStreak(today: "2026-12-22"), 3, "today's challenge is still waiting")
        XCTAssertEqual(progress.currentStreak(today: "2026-12-23"), 0, "a missed day ends the streak")
        XCTAssertEqual(progress.recordChallenge(day: "2026-12-23", speed: 1).streak, 1)
    }

    func testTheDayKeepsItsChallengeLevel() {
        var progress = LearningProgress()
        XCTAssertEqual(progress.challengeLevel(for: "2026-12-21"), 1)
        progress.skipAhead(to: "6-1")
        XCTAssertEqual(progress.challengeLevel(for: "2026-12-21"), 1, "the same all day")
        XCTAssertEqual(progress.challengeLevel(for: "2026-12-22"), 6)
    }

    func testGeneratedRiffsEarnPointsOnce() {
        var progress = LearningProgress()
        XCTAssertEqual(progress.recordRiff("riff-3-rock-7", speed: 1).points, LearningProgress.riffPoints)
        XCTAssertEqual(progress.recordRiff("riff-3-rock-7", speed: 1).points, 0)
        XCTAssertEqual(progress.points, LearningProgress.riffPoints)
    }

    func testProgressIsSavedAndRead() throws {
        var progress = LearningProgress()
        _ = progress.recordLesson("1-1", speed: 1)
        _ = progress.recordChallenge(day: "2026-12-21", speed: 0.8)
        progress.skipAhead(to: "2-2")
        let data = try JSONEncoder().encode(progress)
        XCTAssertEqual(try JSONDecoder().decode(LearningProgress.self, from: data), progress)
        // Older or newer saves with missing fields still load.
        XCTAssertEqual(try JSONDecoder().decode(LearningProgress.self, from: Data("{}".utf8)), LearningProgress())
        let partial = try JSONDecoder().decode(LearningProgress.self, from: Data(#"{"points": 40}"#.utf8))
        XCTAssertEqual(partial.points, 40)
        XCTAssertTrue(partial.crowns.isEmpty)
        _ = progress.recordLesson("1-1", speed: 1.5)
        XCTAssertEqual(try JSONDecoder().decode(LearningProgress.self, from: JSONEncoder().encode(progress)).crowns, ["1-1"])
    }
}
