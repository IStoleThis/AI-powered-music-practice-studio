import Foundation
import XCTest
@testable import Learning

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
    }

    // MARK: - The course

    func testEveryLessonIsPlayable() throws {
        XCTAssertEqual(Curriculum.units.map(\.level), Array(1...10))
        XCTAssertEqual(Set(Curriculum.lessons.map(\.id)).count, Curriculum.lessons.count, "lesson IDs are unique")
        for unit in Curriculum.units {
            XCTAssertTrue((3...6).contains(unit.lessons.count), "level \(unit.level) has \(unit.lessons.count) lessons")
            for lesson in unit.lessons {
                let piece = try lesson.piece()
                XCTAssertGreaterThan(piece.barCount, 0, lesson.id)
                XCTAssertTrue((50...130).contains(lesson.tempo), lesson.id)
                XCTAssertFalse(lesson.steps.isEmpty, lesson.id)
                for event in piece.events {
                    XCTAssertEqual(Set(event.notes.map(\.string)).count, event.notes.count, "\(lesson.id): one note per string")
                    for note in event.notes {
                        XCTAssertTrue((1...6).contains(note.string), lesson.id)
                        XCTAssertTrue((0...12).contains(note.fret), lesson.id)
                        if note.fret == 0 {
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
    }

    func testContentKeyChangesWithTheMusic() throws {
        let lesson = try XCTUnwrap(Curriculum.lesson(id: "1-1"))
        let changed = Lesson(id: lesson.id, title: lesson.title, summary: lesson.summary, kind: lesson.kind,
                             steps: lesson.steps, tempo: lesson.tempo + 5, tab: lesson.tab)
        XCTAssertNotEqual(lesson.contentKey, changed.contentKey)
        XCTAssertEqual(lesson.contentKey, try XCTUnwrap(Curriculum.lesson(id: "1-1")).contentKey)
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
                    XCTAssertTrue((2...4).contains(piece.barCount), label)
                    XCTAssertTrue((55...125).contains(lesson.tempo), label)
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
                        XCTAssertTrue(notes.allSatisfy { $0.fret <= 12 }, label)
                    }
                    if [1, 2, 3, 7, 9].contains(level) {
                        // Melodies come home: the last note is the key's root.
                        let last = try XCTUnwrap(piece.events.last { !$0.isRest }?.notes.first)
                        XCTAssertEqual(last.midi % 12, lesson.key.tonic, label)
                    }
                    for event in piece.events where !event.notes.isEmpty {
                        for note in event.notes where note.fret > 0 {
                            XCTAssertTrue((1...4).contains(note.finger ?? 0), label)
                        }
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
        XCTAssertEqual(RiffGenerator.make(level: 99, style: .folk, seed: 1).level, 10)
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
        XCTAssertEqual(progress.level(), 10)
        XCTAssertEqual(progress.points, Curriculum.lessons.count * 30 + Curriculum.units.count * LearningProgress.levelBonus)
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
    }
}
