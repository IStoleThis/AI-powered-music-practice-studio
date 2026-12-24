import Foundation

extension WrittenRhythm {
    /// Joins strums that were heard twice and leaves out doubtful ones at odd moments, wherever the
    /// rhythm gets plainer by more than that costs.
    ///
    /// Note detection hears some strums twice, a tenth of a second apart, most of all where many notes
    /// come close together. Written down as they are, the guitar seems to rush for a moment. How likely
    /// that is depends on how close together the two are and on how well they fit the rhythm: a real run
    /// of sixteenths falls right on its places, a strum heard twice doesn't. `strums` are the ones the
    /// entries are made of.
    mutating func tidy(_ strums: [RhythmReader.Strum]) {
        struct Plan {
            var saving: Double
            var old: Range<Int>
            var new: Entry?
        }
        /// The beats where something has just changed. Nil: look everywhere.
        var changed: Set<Int>?

        for _ in 0..<8 {
            let heard = entries.map { Heard($0.strums.map { strums[$0] }) }
            var plans: [Plan] = []
            for index in entries.indices {
                if let changed, !(-2...2).contains(where: { changed.contains(beat(of: index) + $0) }) { continue }
                let entry = entries[index]
                if index + 1 < entries.count, heard[index].isPicked, heard[index + 1].isPicked {
                    let next = entries[index + 1], end = next.moments[next.moments.count - 1]
                    let gap = next.moments[0] - entry.moments[entry.moments.count - 1]
                    if gap >= 0, gap < 0.16, end - entry.moments[0] < 0.17 {
                        let chance = Heard.chanceOfOne(
                            heard[index], heard[index + 1], gap: max(gap, 0.02),
                            before: index > 0 ? entry.moments[0] - entries[index - 1].moments.last! : 9,
                            after: index + 2 < entries.count ? entries[index + 2].moments[0] - end : 9)
                        let cost = Heard.cost(of: chance)
                        if cost < 16 {
                            let both = Entry(strums: entry.strums + next.strums, moments: (entry.moments + next.moments).sorted(),
                                             pitches: entry.pitches.union(next.pitches))
                            let range = index..<(index + 2)
                            let saving = saving(replacing: range, with: both) - cost - 0.5
                            if saving > 0 { plans.append(Plan(saving: saving, old: range, new: both)) }
                        }
                    }
                }
                if heard[index].isPicked, entry.strums.count == 1, entries.count > 1 {
                    let cost = Heard.cost(of: heard[index].chanceOfNone)
                    if cost < 16 {
                        let range = index..<(index + 1)
                        // Leaving something out has to be well worth it.
                        let saving = saving(replacing: range, with: nil) - cost - 2
                        if saving > 0 { plans.append(Plan(saving: saving, old: range, new: nil)) }
                    }
                }
            }

            // The most worthwhile first; what touches the same beats waits for the next round.
            plans.sort { ($1.saving, $0.old.lowerBound, $0.old.count) < ($0.saving, $1.old.lowerBound, $1.old.count) }
            var taken = Set<Int>(), changes: [(old: Range<Int>, new: Entry?)] = [], touched = Set<Int>()
            for plan in plans {
                let around = Set(plan.old.flatMap { index in (-1...1).map { beat(of: index) + $0 } })
                guard taken.isDisjoint(with: around) else { continue }
                taken.formUnion(around.flatMap { [$0 - 1, $0, $0 + 1] })
                touched.formUnion(around)
                changes.append((plan.old, plan.new))
            }
            if changes.isEmpty { return }
            replace(changes)
            changed = touched
        }
    }
}

/// What is known about the strums of one entry, for judging whether they are real.
private struct Heard {
    var isPicked = true
    var loudness = 0.0
    /// How sure note detection was; nil when that wasn't saved.
    var certainty: Double? = 0
    var noteCount = 0
    var pitches = PitchSet()

    init(_ strums: [RhythmReader.Strum]) {
        for strum in strums {
            isPicked = isPicked && strum.isPicked
            loudness = max(loudness, strum.loudness)
            certainty = certainty.flatMap { sure in strum.certainty.map { max(sure, $0) } }
            noteCount += strum.noteCount
            pitches = pitches.union(strum.pitches)
        }
    }

    /// The price of assuming something with this chance.
    static func cost(of chance: Double) -> Double { -2 * log(chance / (1 - chance)) }

    /// How likely two strums `gap` seconds apart are really one, by the time between them, the space
    /// around them and what they consist of. Fitted to recordings whose strums are known.
    static func chanceOfOne(_ first: Heard, _ second: Heard, gap: Double, before: Double, after: Double) -> Double {
        let growth = log(min(2, max(0.5, second.loudness / max(first.loudness, 1e-6))))
        let hasSingleNote = min(first.noteCount, second.noteCount) == 1 ? 1.0 : 0
        let sharesPitch = first.pitches.isDisjoint(with: second.pitches) ? 0 : 1.0
        let notes = Double(min(first.noteCount + second.noteCount, 8))
        let before = min(3, before / gap), after = min(3, after / gap)
        var z: Double
        if let a = first.certainty, let b = second.certainty {
            z = 3.741 - 20.58 * gap - 22.95 * min(gap, 0.09)
            z += 0.399 * before + 0.556 * after - 0.154 * sharesPitch
            z += 1.427 * hasSingleNote + 0.466 * notes + 0.425 * growth
            z -= 4.481 * min(a, b) + 1.251 * max(a, b)
        } else {
            z = -0.668 - 22.73 * gap - 27.32 * min(gap, 0.09)
            z += 0.379 * before + 0.52 * after + 0.165 * sharesPitch
            z += 1.958 * hasSingleNote + 0.489 * notes + 0.303 * growth
        }
        return 1 / (1 + exp(-z))
    }

    /// How likely a strum was never played. Single notes are imagined far more often than chords.
    var chanceOfNone: Double {
        guard let certainty else { return noteCount > 1 ? 0.03 : 0.06 }
        return 1 / (1 + exp(-(2.359 - 6.53 * certainty - (noteCount > 1 ? 1.284 : 0))))
    }
}
