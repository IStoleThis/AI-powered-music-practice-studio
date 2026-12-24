import Foundation

/// A set of MIDI pitches, small and quick to compare.
struct PitchSet: Equatable, Sendable {
    private var low: UInt64 = 0
    private var high: UInt64 = 0

    init() {}

    init<Pitches: Sequence>(_ pitches: Pitches) where Pitches.Element == Int {
        for pitch in pitches where (0..<128).contains(pitch) {
            if pitch < 64 { low |= 1 << UInt64(pitch) } else { high |= 1 << UInt64(pitch - 64) }
        }
    }

    func isSubset(of other: PitchSet) -> Bool { low & ~other.low == 0 && high & ~other.high == 0 }
    func isDisjoint(with other: PitchSet) -> Bool { low & other.low == 0 && high & other.high == 0 }

    func union(_ other: PitchSet) -> PitchSet {
        var result = self
        result.low |= other.low
        result.high |= other.high
        return result
    }
}

/// The strums of a song on a grid of beats, every beat divided the way that fits best.
///
/// Everything that speaks against a way of writing the song adds to its cost, which counts like twice
/// a negative log likelihood: a strum 21 ms from its place costs 1, and so on. Changing a few strums
/// can be tried without working out the whole song again (`saving`).
struct WrittenRhythm {
    typealias Division = RhythmReader.Division

    /// What is written as one strum. It is one strum of the recording, or two that belong together.
    struct Entry {
        /// Which strums of the recording it is made of.
        var strums: [Int]
        /// The moments it may count from, earliest first.
        var moments: [Double]
        var pitches: PitchSet
    }

    /// How well the strums of a beat go with one way of dividing it.
    private struct Fit {
        var misfit = 0.0
        /// Some strum falls on a place that simpler divisions don't have.
        var isNeeded = false
    }

    private static let kinds = Division.allCases.count
    private static let nothing = [Fit](repeating: Fit(), count: kinds)
    /// Neighbouring beats rather divide alike: the cost of going from one division to another.
    private static let turn: [[Double]] = Division.allCases.map { from in
        Division.allCases.map { to in from == to ? 0 : 0.12 + (from.isTriple != to.isTriple ? 1.3 : 0) }
    }

    let grid: BeatGrid
    let swing: Double
    let inThrees: Bool
    /// Divisions that are out of the question.
    private(set) var banned: [Division]
    /// What it costs to need each division in a beat.
    private(set) var prices: [Double]
    private(set) var entries: [Entry] = []
    /// What the cheapest way of writing the song costs.
    private(set) var cost = 0.0

    /// Where the strums may go in a beat, for every division: in ticks and as played.
    private let ticks: [[Int]]
    private let places: [[Double]]
    /// For every entry: its moments, counted in beats, and the beat it is in.
    private var positions: [[Double]] = []
    private var beats: [Int] = []
    /// For every beat from `firstBeat` on: its entries, how they fit, what the divisions cost, and the best one.
    private var firstBeat = 0
    private var inside: [Range<Int>] = []
    private var fits: [[Fit]] = []
    private var costs: [[Double]] = []
    private var path: [Int] = []

    /// `entries` are in the order they are played, with at least one.
    init(_ entries: [Entry], on grid: BeatGrid, swing: Double, inThrees: Bool, without banned: [Division]) {
        self.grid = grid
        self.swing = swing
        self.inThrees = inThrees
        self.banned = banned
        prices = Division.allCases.map { $0.price(inThrees: inThrees) }
        ticks = Division.allCases.map { $0.ticks + [RhythmReader.ticksPerBeat] }
        places = zip(Division.allCases, ticks).map { division, ticks in
            ticks.map { tick in
                let place = Double(tick) / Double(RhythmReader.ticksPerBeat)
                return division.isTriple ? place : RhythmReader.played(place, swing: swing)
            }
        }
        write(entries)
    }

    // MARK: - Finding the cheapest way

    private mutating func write(_ entries: [Entry]) {
        self.entries = entries
        positions = entries.map { $0.moments.map(grid.position) }
        beats = positions.map { Int($0[$0.count - 1].rounded(.down)) }
        firstBeat = beats[0] - 1
        inside = []
        var next = 0
        for beat in firstBeat...(beats[beats.count - 1] + 1) {
            let from = next
            while next < beats.count, beats[next] == beat { next += 1 }
            inside.append(from..<next)
        }
        fits = inside.enumerated().map { fit(beat: firstBeat + $0.offset, $0.element, of: entries, at: positions) }
        decide()
    }

    /// How the strums of one beat go with every division of it.
    private func fit(beat: Int, _ inside: Range<Int>, of entries: [Entry], at positions: [[Double]]) -> [Fit] {
        guard let first = inside.first, let last = inside.last else { return Self.nothing }
        let length = grid.time(at: Double(beat + 1)) - grid.time(at: Double(beat))
        var closest = Double.infinity
        for k in stride(from: max(1, first), through: min(entries.count - 1, last + 1), by: 1) {
            closest = min(closest, positions[k][positions[k].count - 1] - positions[k - 1][positions[k - 1].count - 1])
        }
        if !closest.isFinite { closest = 1 }

        return Division.allCases.map { division in
            let d = division.rawValue
            var fit = Fit(), before = -1
            for index in inside {
                var miss = Double.infinity, nearest = 0
                for position in positions[index] {
                    for k in places[d].indices {
                        let distance = abs(places[d][k] - (position - Double(beat)))
                        if distance < miss {
                            miss = distance
                            nearest = k
                        }
                    }
                }
                miss *= length / 0.021
                fit.misfit += min(miss * miss, 16)
                let tick = ticks[d][nearest]
                if tick == before {
                    // Two different strums in one place, or the same strings noticed twice.
                    fit.misfit += entries[index].pitches.isSubset(of: entries[index - 1].pitches) ? 1.5 : 5
                }
                before = tick
                if tick % (division.isTriple ? 24 : 12) != 0 { fit.isNeeded = true }
            }
            // Such short notes are only written where two strums really come that close.
            if (division == .thirtySeconds && closest > 0.185) || (division == .sextuplets && closest > 0.235) { fit.misfit += 7 }
            return fit
        }
    }

    private func price(_ fits: [Fit], isEmpty: Bool) -> [Double] {
        guard !isEmpty else { return [Double](repeating: 0, count: Self.kinds) }
        return Division.allCases.map { division in
            let fit = fits[division.rawValue]
            guard fit.isNeeded || inThrees else { return fit.misfit + (division.isTriple ? 0.05 : 0) }
            if banned.contains(division) { return fit.misfit + 60 }
            let price = prices[division.rawValue]
            // Swung eighths leave no room for even sixteenths.
            return fit.misfit + (swing > 0 && (division == .sixteenths || division == .thirtySeconds) ? max(9, price) : price)
        }
    }

    /// Chooses how every beat is divided.
    private mutating func decide() {
        costs = zip(fits, inside).map { price($0, isEmpty: $1.isEmpty) }
        var score = costs[0], links: [[Int]] = []
        for cost in costs.dropFirst() {
            var next = cost, link = [Int](repeating: 0, count: Self.kinds)
            for to in 0..<Self.kinds {
                var best = Double.infinity
                for from in 0..<Self.kinds where score[from] + Self.turn[from][to] < best {
                    best = score[from] + Self.turn[from][to]
                    link[to] = from
                }
                next[to] += best
            }
            score = next
            links.append(link)
        }
        var state = 0
        for d in score.indices where score[d] < score[state] { state = d }
        cost = score[state]
        path = [state]
        for link in links.reversed() {
            state = link[state]
            path.append(state)
        }
        path.reverse()
    }

    /// The cheapest way through some beats, between the divisions chosen around them. `from` counts from
    /// the first beat.
    private func way(through costs: ArraySlice<[Double]>, from start: Int) -> Double {
        var score = [Double](repeating: 0, count: Self.kinds)
        for (number, cost) in costs.enumerated() {
            var next = cost
            for to in 0..<Self.kinds {
                if number > 0 {
                    next[to] += (0..<Self.kinds).reduce(Double.infinity) { min($0, score[$1] + Self.turn[$1][to]) }
                } else if start > 0 {
                    next[to] += Self.turn[path[start - 1]][to]
                }
            }
            score = next
        }
        let end = start + costs.count
        return (0..<Self.kinds).reduce(Double.infinity) { best, d in
            min(best, score[d] + (end < path.count ? Self.turn[d][path[end]] : 0))
        }
    }

    // MARK: - Trying changes

    func beat(of entry: Int) -> Int { beats[entry] }

    /// How much cheaper the song gets with `new` (or nothing) in place of some of its strums.
    func saving(replacing old: Range<Int>, with new: Entry?) -> Double {
        var touched = Array(beats[old])
        let newPositions = new.map { $0.moments.map(grid.position) }
        if let newPositions { touched.append(Int(newPositions[newPositions.count - 1].rounded(.down))) }
        let from = max(firstBeat, touched.min()! - 1), to = min(firstBeat + inside.count - 1, touched.max()! + 1)

        // The strums of those beats and one more on either side, with the change made.
        var lower = old.lowerBound, upper = old.upperBound
        while lower > 0, beats[lower - 1] >= from { lower -= 1 }
        while upper < entries.count, beats[upper] <= to { upper += 1 }
        lower = max(0, lower - 1)
        upper = min(entries.count, upper + 1)
        let added = new.map { [$0] } ?? [], addedPositions = newPositions.map { [$0] } ?? []
        let some = Array(entries[lower..<old.lowerBound]) + added + Array(entries[old.upperBound..<upper])
        let somePositions = Array(positions[lower..<old.lowerBound]) + addedPositions + Array(positions[old.upperBound..<upper])
        let someBeats = somePositions.map { Int($0[$0.count - 1].rounded(.down)) }

        var changed: [[Double]] = [], next = someBeats.firstIndex { $0 >= from } ?? someBeats.count
        for beat in from...to {
            let start = next
            while next < someBeats.count, someBeats[next] == beat { next += 1 }
            changed.append(price(fit(beat: beat, start..<next, of: some, at: somePositions), isEmpty: start == next))
        }
        let first = from - firstBeat
        return way(through: costs[first...(to - firstBeat)], from: first) - way(through: changed[...], from: first)
    }

    /// Writes the song again after replacing some strums. The ranges must not overlap.
    mutating func replace(_ changes: [(old: Range<Int>, new: Entry?)]) {
        var result: [Entry] = [], next = 0
        for change in changes.sorted(by: { $0.old.lowerBound < $1.old.lowerBound }) {
            result += entries[next..<change.old.lowerBound]
            if let new = change.new { result.append(new) }
            next = change.old.upperBound
        }
        result += entries[next...]
        if !result.isEmpty { write(result) }
    }

    // MARK: - Learning what the song does

    /// Most songs keep to a few ways of dividing a beat: straight eighths and sixteenths, say, and not a
    /// single triplet. This works out how often each is really used and prices them accordingly, so that
    /// one untidy strum in a straight song isn't taken for a triplet.
    mutating func learnPrices() {
        prices = Division.allCases.map { $0.price(inThrees: inThrees) }
        decide()
        let plain = (inThrees ? Division.triplets : .eighths).rawValue
        for _ in 0..<3 {
            var count = Division.allCases.map { $0.expected(inThrees: inThrees) }
            for (beat, chances) in chances().enumerated() where !inside[beat].isEmpty {
                for d in 0..<Self.kinds { count[fits[beat][d].isNeeded ? d : plain] += chances[d] }
            }
            let most = count.max()!
            prices = count.map { 2 * log(most / $0) }
            decide()
        }
    }

    /// How likely each division is in every beat, considering the whole song.
    private func chances() -> [[Double]] {
        func normalized(_ values: [Double]) -> [Double] {
            let sum = values.reduce(0, +)
            return values.map { $0 / sum }
        }
        let link = Self.turn.map { $0.map { exp(-$0 / 2) } }
        let own = costs.map { cost -> [Double] in
            let least = cost.min()!
            return cost.map { exp(-($0 - least) / 2) }
        }
        var before = [normalized(own[0])], after = [[Double]](repeating: [Double](repeating: 1, count: Self.kinds), count: own.count)
        for beat in 1..<own.count {
            before.append(normalized((0..<Self.kinds).map { to in
                (0..<Self.kinds).reduce(0) { $0 + before[beat - 1][$1] * link[$1][to] } * own[beat][to]
            }))
        }
        for beat in stride(from: own.count - 2, through: 0, by: -1) {
            after[beat] = normalized((0..<Self.kinds).map { from in
                (0..<Self.kinds).reduce(0) { $0 + link[from][$1] * own[beat + 1][$1] * after[beat + 1][$1] }
            })
        }
        return zip(before, after).map { normalized(zip($0, $1).map(*)) }
    }

    /// Rules out divisions of very short notes that only turn up once in a while: that is untidy playing.
    mutating func banRareDivisions() {
        var beatsWith = [Int](repeating: 0, count: Self.kinds), all = 0
        for (beat, d) in path.enumerated() where !inside[beat].isEmpty {
            all += 1
            if fits[beat][d].isNeeded { beatsWith[d] += 1 }
        }
        for division in [Division.thirtySeconds, .sextuplets]
        where Double(beatsWith[division.rawValue]) < max(3, 0.05 * Double(all)) && !banned.contains(division) {
            banned.append(division)
        }
        decide()
    }

    // MARK: - The result

    /// The tick every entry falls on, counted from the first beat of the grid.
    var writtenTicks: [Int] {
        var result: [Int] = []
        for (number, range) in inside.enumerated() {
            let beat = firstBeat + number, d = path[number]
            for index in range {
                var miss = Double.infinity, nearest = 0
                for position in positions[index] {
                    for k in places[d].indices where abs(places[d][k] - (position - Double(beat))) < miss {
                        miss = abs(places[d][k] - (position - Double(beat)))
                        nearest = k
                    }
                }
                result.append(beat * RhythmReader.ticksPerBeat + ticks[d][nearest])
            }
        }
        return result
    }

    /// When every entry was played and where that belongs on the pulse.
    var pulsePlaces: [EvenPulse.Place] {
        zip(entries, writtenTicks).map { entry, tick in
            let beat = RhythmReader.floorDivide(tick, RhythmReader.ticksPerBeat), rest = tick - beat * RhythmReader.ticksPerBeat
            var place = Double(rest) / Double(RhythmReader.ticksPerBeat)
            if rest % 6 == 0 { place = RhythmReader.played(place, swing: swing) }
            let due = grid.time(at: Double(beat) + place)
            let moment = entry.moments.min { abs($0 - due) < abs($1 - due) }!
            return EvenPulse.Place(time: moment, beat: beat, fraction: place)
        }
    }
}
