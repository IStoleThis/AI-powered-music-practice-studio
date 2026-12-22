import Foundation
import SwiftUI

/// Something to practise from the Learn tab: a course lesson, today's challenge or a generated
/// riff, and how to record playing it.
struct LessonSession: Identifiable, Equatable {
    enum Source: Equatable {
        case course(level: Int, number: Int, count: Int)
        case daily(day: String)
        case riff
    }

    let lesson: Lesson
    let source: Source

    var id: String { lesson.id }

    /// Course lessons can be crowned; riffs come and go.
    var hasCrown: Bool {
        if case .course = source { return true } else { return false }
    }

    /// "Level 2 · Lesson 3 of 4", "Today's challenge · Level 3"...
    var subtitle: String {
        switch source {
        case let .course(level, _, _) where lesson.kind == .boss: return "Level \(level) · Boss"
        case let .course(level, number, count): return "Level \(level) · Lesson \(number) of \(count)"
        case .daily: return "Today's challenge · \(lesson.tempo) BPM"
        case .riff: return "Generated riff · \(lesson.tempo) BPM"
        }
    }
}

/// The course, the player's progress and the riffs made for them. Progress is saved on this
/// device.
@MainActor
final class LearningStore: ObservableObject {
    @Published private(set) var progress: LearningProgress
    /// The last riff made with the generator.
    @Published private(set) var generatedRiff: GeneratedRiff?
    /// Today's challenge and its day ("2026-12-21"); see `refreshChallenge()`.
    @Published private(set) var challenge: GeneratedRiff?
    @Published private(set) var challengeDay: String?
    @Published var riffStyle: RiffStyle {
        didSet { defaults.set(riffStyle.rawValue, forKey: Keys.style) }
    }
    /// Level for generated riffs; nil follows the player's level.
    @Published var riffLevel: Int? {
        didSet { defaults.set(riffLevel ?? 0, forKey: Keys.riffLevel) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let progress = "learningProgress"
        static let style = "riffStyle"
        static let riffLevel = "riffLevel"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Keys.progress),
           let saved = try? JSONDecoder().decode(LearningProgress.self, from: data) {
            progress = saved
        } else {
            progress = LearningProgress()
        }
        riffStyle = RiffStyle(rawValue: defaults.string(forKey: Keys.style) ?? "") ?? .rock
        let level = defaults.integer(forKey: Keys.riffLevel)
        riffLevel = RiffGenerator.levels.contains(level) ? level : nil
        if DemoContent.isActive { loadDemoProgress() }
    }

    // MARK: - Course

    var units: [LessonUnit] { Curriculum.units }
    var level: Int { progress.level() }
    var currentUnit: LessonUnit { units[min(max(level - 1, 0), units.count - 1)] }
    var nextLesson: Lesson? { progress.nextLesson() }

    func stars(_ lesson: Lesson) -> Int { progress.stars(for: lesson.id) }
    func isUnlocked(_ lesson: Lesson) -> Bool { progress.isUnlocked(lesson.id) }
    func isComplete(_ lesson: Lesson) -> Bool { progress.isComplete(lesson) }
    func hasCrown(_ lesson: Lesson) -> Bool { progress.hasCrown(lesson.id) }

    /// Lessons finished and in total in a tier.
    func completion(of tier: LessonTier) -> (done: Int, total: Int) {
        Curriculum.units(in: tier).map(progress.completion(of:)).reduce((0, 0)) { ($0.0 + $1.done, $0.1 + $1.total) }
    }

    func session(for lesson: Lesson) -> LessonSession {
        let unit = Curriculum.unit(containing: lesson.id)
        let number = (unit?.lessons.firstIndex(of: lesson) ?? 0) + 1
        return LessonSession(lesson: lesson, source: .course(level: unit?.level ?? 1, number: number,
                                                             count: unit?.lessons.count ?? 1))
    }

    /// The course lesson after `lesson`, if it's open.
    func lesson(after lesson: Lesson) -> Lesson? {
        guard let index = Curriculum.index(of: lesson.id), index + 1 < Curriculum.lessons.count else { return nil }
        let next = Curriculum.lessons[index + 1]
        return isUnlocked(next) ? next : nil
    }

    func skipAhead(to lesson: Lesson) {
        progress.skipAhead(to: lesson.id)
        save()
    }

    // MARK: - Daily challenge

    var today: String { DailyChallenge.dayKey(for: Date()) }

    /// Makes the day's challenge the first time it's looked at each day, at the level the
    /// player had then, so it doesn't change during the day. Call when the Learn tab appears
    /// and every so often while it's open.
    func refreshChallenge(now: Date = Date()) {
        let day = DailyChallenge.dayKey(for: now)
        guard day != challengeDay else { return }
        let level = progress.challengeLevel(for: day)
        save()
        challenge = DailyChallenge.make(dayKey: day, level: level)
        challengeDay = day
    }

    var challengeSession: LessonSession? {
        guard let challenge, let challengeDay else { return nil }
        return LessonSession(lesson: challenge.lesson, source: .daily(day: challengeDay))
    }

    var challengeStars: Int { challengeDay.flatMap { progress.challengeStars[$0] } ?? 0 }
    var streak: Int { progress.currentStreak(today: today) }
    var nextChallengeDate: Date { DailyChallenge.nextRelease(after: Date()) }

    // MARK: - Riff generator

    var effectiveRiffLevel: Int { riffLevel ?? level }

    @discardableResult
    func generateRiff() -> GeneratedRiff {
        let riff = RiffGenerator.make(level: effectiveRiffLevel, style: riffStyle, seed: UInt64.random(in: 1...UInt64(1 << 40)))
        generatedRiff = riff
        return riff
    }

    func session(for riff: GeneratedRiff) -> LessonSession {
        LessonSession(lesson: riff.lesson, source: .riff)
    }

    // MARK: - Recording

    /// Records playing `session` all the way through.
    func recordPlay(_ session: LessonSession, run: LessonRun) -> LessonReward {
        let reward: LessonReward
        switch session.source {
        case .course: reward = progress.recordLesson(session.lesson.id, speed: run.speed, fromMemory: run.fromMemory)
        case let .daily(day): reward = progress.recordChallenge(day: day, speed: run.speed)
        case .riff: reward = progress.recordRiff(session.lesson.id, speed: run.speed)
        }
        save()
        return reward
    }

    private func save() {
        if let data = try? JSONEncoder().encode(progress) {
            defaults.set(data, forKey: Keys.progress)
        }
    }

    /// Sample progress for the screenshot run: partway through level 3 with a streak going, or up to
    /// the lesson the run asks for.
    func loadDemoProgress() {
        var demo = LearningProgress()
        if let wanted = DemoContent.lessonID, let index = Curriculum.index(of: wanted) {
            for (place, lesson) in Curriculum.lessons.prefix(index).enumerated() {
                _ = demo.recordLesson(lesson.id, speed: place % 7 == 3 ? 1.1 : place % 5 == 2 ? 0.8 : 1)
            }
        } else {
            for lesson in Curriculum.lessons.prefix(9) { _ = demo.recordLesson(lesson.id, speed: lesson.id.hasPrefix("1") ? 1 : 0.8) }
            _ = demo.recordLesson("3-1", speed: 1)
        }
        let day = today
        for offset in (1...3).reversed() {
            if let past = DailyChallenge.shifted(day, by: -offset) { _ = demo.recordChallenge(day: past, speed: 0.8) }
        }
        progress = demo
        riffStyle = .rock
        riffLevel = nil
        generatedRiff = RiffGenerator.make(level: demo.level(), style: .rock, seed: 7)
        challengeDay = nil
        refreshChallenge()
    }
}
