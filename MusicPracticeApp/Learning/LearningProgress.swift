import Foundation

/// What playing a lesson earned.
struct LessonReward: Equatable, Sendable {
    /// Stars for this run, and the lesson's best before it.
    var stars: Int
    var previousBest: Int
    var points: Int
    var levelBefore: Int
    var levelAfter: Int
    /// Days in a row with a finished daily challenge, for challenges.
    var streak: Int?
    /// This run was good enough for the lesson's crown.
    var crown = false
    /// The lesson didn't have its crown before.
    var isNewCrown = false
    /// Stars it takes to finish the lesson: 2 for a boss.
    var starsToPass = 1

    var isNewBest: Bool { stars > previousBest }
    var isPassed: Bool { stars >= starsToPass }
    var leveledUp: Bool { levelAfter > levelBefore }
    /// The tier this run opened, if it did.
    var openedTier: LessonTier? {
        guard leveledUp else { return nil }
        return LessonTier.allCases.first { $0.levels.lowerBound == levelAfter && $0 != .essentials }
    }
}

/// The player's progress through the course, saved between launches.
///
/// Stars come from the speed a lesson was played at: one at any speed, two from 75 %, three at
/// full speed. Beyond that there is a crown, for 110 % or for full speed from memory. Each lesson
/// unlocks the next (a boss only when it was played with two stars); finishing a level's lessons
/// moves the player up a level, and the daily challenge and generated riffs are pitched at that
/// level.
struct LearningProgress: Codable, Equatable, Sendable {
    /// Best stars per lesson ID.
    var lessonStars: [String: Int] = [:]
    /// Lessons up to this index are open even if the ones before aren't finished ("skip ahead").
    var skippedThrough: Int = -1
    var points: Int = 0
    /// Best stars per daily challenge, by day ("2026-12-21").
    var challengeStars: [String: Int] = [:]
    /// The level each day's challenge was set at, so it doesn't change during the day.
    var challengeLevels: [String: Int] = [:]
    /// Generated riffs that already earned points.
    var rewardedRiffs: [String] = []
    /// Lessons played faster than written, or from memory.
    var crowns: Set<String> = []

    init() {}

    // Saved progress must survive new fields being added, so every field is optional on disk.
    private enum CodingKeys: String, CodingKey {
        case lessonStars, skippedThrough, points, challengeStars, challengeLevels, rewardedRiffs, crowns
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        lessonStars = try values.decodeIfPresent([String: Int].self, forKey: .lessonStars) ?? [:]
        skippedThrough = try values.decodeIfPresent(Int.self, forKey: .skippedThrough) ?? -1
        points = try values.decodeIfPresent(Int.self, forKey: .points) ?? 0
        challengeStars = try values.decodeIfPresent([String: Int].self, forKey: .challengeStars) ?? [:]
        challengeLevels = try values.decodeIfPresent([String: Int].self, forKey: .challengeLevels) ?? [:]
        rewardedRiffs = try values.decodeIfPresent([String].self, forKey: .rewardedRiffs) ?? []
        crowns = try values.decodeIfPresent(Set<String>.self, forKey: .crowns) ?? []
    }

    static let levelBonus = 25
    static let bossBonus = 100
    static let crownPoints = 20
    /// The speed that earns a crown.
    static let crownSpeed = 1.1
    static let challengePoints = 20
    static let riffPoints = 5

    static func stars(forSpeed speed: Double) -> Int {
        if speed >= 0.999 { return 3 }
        if speed >= 0.749 { return 2 }
        return 1
    }

    static func earnsCrown(speed: Double, fromMemory: Bool) -> Bool {
        speed >= (fromMemory ? 1 : crownSpeed) - 0.001
    }

    func stars(for lessonID: String) -> Int { lessonStars[lessonID] ?? 0 }

    func hasCrown(_ lessonID: String) -> Bool { crowns.contains(lessonID) }

    func isComplete(_ lesson: Lesson) -> Bool { stars(for: lesson.id) >= lesson.starsToPass }

    /// Index of the furthest lesson the player may open.
    func unlockedThrough(_ lessons: [Lesson] = Curriculum.lessons) -> Int {
        var furthest = 0
        for (index, lesson) in lessons.enumerated() where isComplete(lesson) {
            furthest = max(furthest, index + 1)
        }
        return min(max(furthest, skippedThrough, 0), max(lessons.count - 1, 0))
    }

    func isUnlocked(_ lessonID: String, in lessons: [Lesson] = Curriculum.lessons) -> Bool {
        guard let index = lessons.firstIndex(where: { $0.id == lessonID }) else { return false }
        return index <= unlockedThrough(lessons)
    }

    /// The lesson to play next: the newest one unlocked if it isn't done, otherwise the first
    /// lesson not finished yet. Nil when everything is finished.
    func nextLesson(in lessons: [Lesson] = Curriculum.lessons) -> Lesson? {
        guard !lessons.isEmpty else { return nil }
        let frontier = lessons[unlockedThrough(lessons)]
        if !isComplete(frontier) { return frontier }
        return lessons.first { !isComplete($0) }
    }

    /// The level of the newest lesson unlocked; the last one once everything is finished.
    func level(in units: [LessonUnit] = Curriculum.units) -> Int {
        let lessons = units.flatMap(\.lessons)
        guard !lessons.isEmpty else { return 1 }
        if lessons.allSatisfy(isComplete) { return units.last?.level ?? 1 }
        let frontier = lessons[unlockedThrough(lessons)]
        return units.first { $0.lessons.contains(frontier) }?.level ?? 1
    }

    /// Lessons finished and in total in a level.
    func completion(of unit: LessonUnit) -> (done: Int, total: Int) {
        (unit.lessons.filter(isComplete).count, unit.lessons.count)
    }

    var totalStars: Int { lessonStars.values.reduce(0, +) + challengeStars.values.reduce(0, +) }

    // MARK: - Recording

    /// Records playing a course lesson through at `speed` (1 = full speed), with the notes hidden or
    /// not.
    mutating func recordLesson(_ lessonID: String, speed: Double, fromMemory: Bool = false,
                               units: [LessonUnit] = Curriculum.units) -> LessonReward {
        let levelBefore = level(in: units)
        let unit = units.first { $0.lessons.contains { $0.id == lessonID } }
        let lesson = unit?.lessons.first { $0.id == lessonID }
        let wasDone = lesson.map(isComplete) ?? false
        let earned = Self.stars(forSpeed: speed)
        let previous = stars(for: lessonID)
        var gained = 0
        if earned > previous {
            gained += (earned - previous) * (unit?.tier.pointsPerStar ?? LessonTier.essentials.pointsPerStar)
            lessonStars[lessonID] = earned
        }
        if let unit, let lesson, !wasDone, isComplete(lesson) {
            if lesson.kind == .boss { gained += Self.bossBonus }
            // Finishing the last lesson of a level is worth a bonus.
            if unit.lessons.allSatisfy(isComplete) { gained += Self.levelBonus }
        }
        let crown = Self.earnsCrown(speed: speed, fromMemory: fromMemory)
        let isNewCrown = crown && crowns.insert(lessonID).inserted
        if isNewCrown { gained += Self.crownPoints }
        points += gained
        return LessonReward(stars: earned, previousBest: previous, points: gained, levelBefore: levelBefore,
                            levelAfter: level(in: units), streak: nil, crown: crown, isNewCrown: isNewCrown,
                            starsToPass: lesson?.starsToPass ?? 1)
    }

    /// Opens every lesson up to and including `lessonID`.
    mutating func skipAhead(to lessonID: String, in lessons: [Lesson] = Curriculum.lessons) {
        guard let index = lessons.firstIndex(where: { $0.id == lessonID }) else { return }
        skippedThrough = max(skippedThrough, index)
    }

    /// The level of `day`'s challenge: fixed the first time it is asked for.
    mutating func challengeLevel(for day: String, units: [LessonUnit] = Curriculum.units) -> Int {
        if let level = challengeLevels[day] { return level }
        let level = self.level(in: units)
        challengeLevels[day] = level
        // Only the last few weeks matter.
        if challengeLevels.count > 60, let cutoff = DailyChallenge.shifted(day, by: -45) {
            challengeLevels = challengeLevels.filter { $0.key >= cutoff }
        }
        return level
    }

    /// Records playing `day`'s challenge through. Points come the first time each day, plus a
    /// bonus for every day of the streak (up to a week).
    mutating func recordChallenge(day: String, speed: Double, units: [LessonUnit] = Curriculum.units) -> LessonReward {
        let level = self.level(in: units)
        let earned = Self.stars(forSpeed: speed)
        let previous = challengeStars[day] ?? 0
        var gained = 0
        if earned > previous {
            challengeStars[day] = earned
            if previous == 0 {
                gained += Self.challengePoints + 5 * min(streak(through: day) - 1, 6)
            }
            gained += (earned - max(previous, 1)) * 5
        }
        points += gained
        return LessonReward(stars: earned, previousBest: previous, points: gained, levelBefore: level,
                            levelAfter: level, streak: streak(through: day))
    }

    /// Records playing a generated riff through.
    mutating func recordRiff(_ riffID: String, speed: Double, units: [LessonUnit] = Curriculum.units) -> LessonReward {
        let level = self.level(in: units)
        var gained = 0
        if !rewardedRiffs.contains(riffID) {
            gained = Self.riffPoints
            rewardedRiffs.append(riffID)
            if rewardedRiffs.count > 200 { rewardedRiffs.removeFirst(rewardedRiffs.count - 200) }
        }
        points += gained
        return LessonReward(stars: Self.stars(forSpeed: speed), previousBest: 0, points: gained,
                            levelBefore: level, levelAfter: level, streak: nil)
    }

    /// Days in a row, ending with `day`, with a finished challenge.
    func streak(through day: String) -> Int {
        var count = 0
        var cursor: String? = day
        while let key = cursor, (challengeStars[key] ?? 0) > 0 {
            count += 1
            cursor = DailyChallenge.dayKey(before: key)
        }
        return count
    }

    /// The streak as it stands today: it still counts while today's challenge is waiting.
    func currentStreak(today: String) -> Int {
        if (challengeStars[today] ?? 0) > 0 { return streak(through: today) }
        guard let yesterday = DailyChallenge.dayKey(before: today) else { return 0 }
        return streak(through: yesterday)
    }
}
