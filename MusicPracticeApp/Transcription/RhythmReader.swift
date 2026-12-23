import Foundation

/// Turns played times into written rhythm. Every beat is divided the way that fits what was played
/// there: in halves, quarters or eighths, or in three or six. The pulse is lined up with the guitar
/// first, and swung eighths and beats that always divide in three are recognized as such.
enum RhythmReader {
    /// Steps in a beat: enough for thirty-second notes and for sextuplets.
    static let ticksPerBeat = 24

    enum Division: Int, CaseIterable, Sendable {
        case eighths, sixteenths, thirtySeconds, triplets, sextuplets

        fileprivate var ticks: [Int] {
            switch self {
            case .eighths: return [0, 12]
            case .sixteenths: return [0, 6, 12, 18]
            case .thirtySeconds: return Array(stride(from: 0, to: 24, by: 3))
            case .triplets: return [0, 8, 16]
            case .sextuplets: return Array(stride(from: 0, to: 24, by: 4))
            }
        }

        var isTriple: Bool { self == .triplets || self == .sextuplets }

        /// How much better it has to fit than plain eighths, in a song that counts in twos and in one
        /// that counts in threes.
        fileprivate func cost(inThrees: Bool) -> Double {
            switch self {
            case .eighths: return inThrees ? 2.2 : 0
            case .sixteenths: return inThrees ? 3.4 : 0.7
            case .thirtySeconds: return inThrees ? 8 : 4.2
            case .triplets: return inThrees ? 0 : 0.9
            case .sextuplets: return inThrees ? 0.6 : 3.4
            }
        }
    }

    struct Reading: Sendable {
        /// The pulse, lined up with the guitar.
        var beats: [Double]
        /// Where a swung off-beat eighth falls in its beat (0.5 would be even), or 0 for no swing.
        var swing = 0.0
        /// Every beat divides in three, as in 6/8 and 12/8.
        var isCompound = false
        /// For every time, its place in ticks from the first beat.
        var ticks: [Int]
    }

    /// Where a place in a beat is played when eighths are swung.
    static func played(_ fraction: Double, swing: Double) -> Double {
        guard swing > 0 else { return fraction }
        return fraction <= 0.5 ? 2 * swing * fraction : swing + (fraction - 0.5) * 2 * (1 - swing)
    }

    /// What is known about the rhythm beforehand.
    enum Feel: Sendable {
        /// Nothing: whether beats go in twos or threes, and whether eighths swing, is worked out.
        case unknown
        /// Beats divide in two, evenly or swung.
        case twos
        /// Beats divide in three, as in 6/8.
        case threes
        /// Even eighths without any triplets, as in 7/8.
        case straight
    }

    /// The written place of every time.
    static func read(_ times: [Double], beats: [Double], feel: Feel = .unknown) -> Reading {
        let banned: [Division] = feel == .straight ? [.triplets, .sextuplets] : []
        guard times.count >= 4, beats.count >= 4 else {
            let grid = BeatGrid(beats: beats, fallbackStart: times.first ?? 0)
            let ticks = quantize(times, grid, inThrees: feel == .threes, without: [.thirtySeconds, .sextuplets] + banned).ticks
            return Reading(beats: grid.beats, isCompound: feel == .threes, ticks: ticks)
        }
        var isCompound = feel == .threes, swing = 0.0
        var best = fit(times, beats, inThrees: isCompound, without: banned)
        if feel == .unknown || feel == .twos, let lean = lean(of: times, beats: best.beats) {
            let swung = fit(times, beats, swing: lean)
            if swung.cost + 4 < best.cost {
                best = (swung.beats, swung.cost + 4)
                swing = lean
            }
        }
        if feel == .unknown {
            // Swung eighths are easier to read than threes, unless there really are triplets.
            let threes = fit(times, beats, inThrees: true)
            if threes.cost + (swing > 0 ? 7 : 5) < best.cost {
                best = threes
                swing = 0
                isCompound = true
            }
        }

        let grid = BeatGrid(beats: best.beats)
        var written = quantize(times, grid, swing: swing, inThrees: isCompound, without: banned)
        // Very short notes that turn up once in a while are untidy playing, not music.
        let rare = [Division.thirtySeconds, .sextuplets].filter { division in
            Double(written.divisions.values.filter { $0 == division }.count) < max(3, 0.08 * Double(written.divisions.count))
        }
        if !rare.isEmpty { written = quantize(times, grid, swing: swing, inThrees: isCompound, without: rare + banned) }
        return Reading(beats: best.beats, swing: swing, isCompound: isCompound, ticks: written.ticks)
    }

    /// How far off-beat eighths lean towards the next beat, when they do as in a shuffle.
    private static func lean(of times: [Double], beats: [Double]) -> Double? {
        let grid = BeatGrid(beats: beats)
        var places: [Int: [Double]] = [:]
        for time in times {
            let position = grid.position(of: time), beat = Int((position + 0.08).rounded(.down))
            places[beat, default: []].append(position - Double(beat))
        }
        // The one note between two beats.
        let late = places.values.compactMap { inside -> Double? in
            let between = inside.filter { $0 > 0.12 && $0 < 0.92 }
            guard between.count == 1, between[0] > 0.42, between[0] < 0.80 else { return nil }
            return between[0]
        }
        let leaning = late.filter { $0 > 0.53 }
        guard late.count >= 5, !leaning.isEmpty else { return nil }
        let lean = SoundPicture.median(leaning)
        return lean >= 0.57 && lean <= 0.73 ? lean : nil
    }

    // MARK: - Lining the pulse up

    /// Lines the pulse up with the guitar under one idea of the feel, and says how well it fits.
    private static func fit(_ times: [Double], _ beats: [Double], swing: Double = 0, inThrees: Bool = false,
                            without banned: [Division] = []) -> (beats: [Double], cost: Double) {
        func written(_ beats: [Double]) -> (ticks: [Int], divisions: [Int: Division], cost: Double) {
            quantize(times, BeatGrid(beats: beats), swing: swing, inThrees: inThrees, without: [.thirtySeconds] + banned)
        }
        var offset = 0.0, lowest = Double.infinity
        for step in -7...7 {
            let shift = Double(step) * 0.01
            let cost = written(beats.map { $0 + shift }).cost + pow(shift / 0.05, 2)
            if cost < lowest {
                lowest = cost
                offset = shift
            }
        }
        var aligned = beats.map { $0 + offset }
        for _ in 0..<3 { aligned = refine(aligned, times: times, ticks: written(aligned).ticks, swing: swing) }
        return (aligned, written(aligned).cost)
    }

    /// Moves the beats so that the notes sit on their written places, without bending the pulse more
    /// than that takes: a least-squares fit in which every beat also wants to stay near its old place
    /// and halfway between its neighbours.
    static func refine(_ beats: [Double], times: [Double], ticks: [Int], swing: Double) -> [Double] {
        let count = beats.count, trust = 0.35, stiffness = 6.0
        guard count >= 3 else { return beats }
        // The matrix is symmetric and only has five diagonals: 0, 1 and 2 to the right.
        var d0 = [Double](repeating: trust, count: count), d1 = [Double](repeating: 0, count: count), d2 = d1
        var right = beats.map { trust * $0 }
        for (time, tick) in zip(times, ticks) {
            let i = floorDivide(tick, ticksPerBeat), rest = tick - i * ticksPerBeat
            var place = Double(rest) / Double(ticksPerBeat)
            if swing > 0 && rest % 6 == 0 { place = played(place, swing: swing) }
            guard i >= 0, i < count - 1, abs(time - (beats[i] + place * (beats[i + 1] - beats[i]))) <= 0.07 else { continue }
            let a = 1 - place, b = place
            d0[i] += a * a
            d1[i] += a * b
            d0[i + 1] += b * b
            right[i] += a * time
            right[i + 1] += b * time
        }
        for i in 1..<(count - 1) {
            d0[i - 1] += stiffness
            d0[i] += 4 * stiffness
            d0[i + 1] += stiffness
            d1[i - 1] -= 2 * stiffness
            d1[i] -= 2 * stiffness
            d2[i - 1] += stiffness
        }
        var pivot = [Double](repeating: 0, count: count), l1 = pivot, l2 = pivot, z = pivot
        for i in 0..<count {
            var p = d0[i]
            if i > 0 { p -= l1[i - 1] * l1[i - 1] * pivot[i - 1] }
            if i > 1 { p -= l2[i - 2] * l2[i - 2] * pivot[i - 2] }
            pivot[i] = p
            if i + 1 < count { l1[i] = (d1[i] - (i > 0 ? l2[i - 1] * l1[i - 1] * pivot[i - 1] : 0)) / p }
            if i + 2 < count { l2[i] = d2[i] / p }
            z[i] = right[i]
            if i > 0 { z[i] -= l1[i - 1] * z[i - 1] }
            if i > 1 { z[i] -= l2[i - 2] * z[i - 2] }
        }
        var result = z
        for i in stride(from: count - 1, through: 0, by: -1) {
            result[i] = z[i] / pivot[i]
            if i + 1 < count { result[i] -= l1[i] * result[i + 1] }
            if i + 2 < count { result[i] -= l2[i] * result[i + 2] }
        }
        return result
    }

    // MARK: - Writing it down

    /// Chooses how every beat is divided, and the tick every time falls on. Neighbouring beats rather
    /// divide alike.
    static func quantize(_ times: [Double], _ grid: BeatGrid, swing: Double = 0, inThrees: Bool = false,
                         without banned: [Division] = []) -> (ticks: [Int], divisions: [Int: Division], cost: Double) {
        guard !times.isEmpty else { return ([], [:], 0) }
        let positions = times.map { grid.position(of: $0) }
        let firstBeat = Int(positions.min()!.rounded(.down)) - 1, lastBeat = Int(positions.max()!.rounded(.up)) + 1
        var inBeat = [[Int]](repeating: [], count: lastBeat - firstBeat + 1)
        for (index, position) in positions.enumerated() { inBeat[Int(position.rounded(.down)) - firstBeat].append(index) }

        let divisions = Division.allCases
        let ticks = divisions.map { $0.ticks + [ticksPerBeat] }
        let places = divisions.indices.map { d in
            ticks[d].map { tick -> Double in
                let place = Double(tick) / Double(ticksPerBeat)
                return divisions[d].isTriple ? place : played(place, swing: swing)
            }
        }
        var score: [Double] = [], back: [[Int]] = [], chosen: [[[Int]]] = []
        for (number, inside) in inBeat.enumerated() {
            let beat = Double(firstBeat + number)
            let length = grid.time(at: beat + 1) - grid.time(at: beat)
            var costs = [Double](repeating: 0, count: divisions.count), options: [[Int]] = []
            for (d, division) in divisions.enumerated() {
                var cost = 0.0, written: [Int] = []
                for index in inside {
                    let place = positions[index] - beat
                    var nearest = 0
                    for k in places[d].indices where abs(places[d][k] - place) < abs(places[d][nearest] - place) { nearest = k }
                    let miss = abs(places[d][nearest] - place) * length / 0.021
                    cost += min(miss * miss, 16)
                    // Two different strums on one place.
                    if written.last == ticks[d][nearest] { cost += 5 }
                    written.append(ticks[d][nearest])
                }
                if let first = inside.first, let last = inside.last {
                    if division == .thirtySeconds || division == .sextuplets {
                        // Such short notes are only written where two strums really come that close.
                        var closest = Double.infinity
                        for k in max(0, first - 1)..<min(positions.count - 1, last + 1) {
                            closest = min(closest, positions[k + 1] - positions[k])
                        }
                        if (closest.isFinite ? closest : 1) > (division == .thirtySeconds ? 0.185 : 0.235) { cost += 7 }
                    }
                    let isNeeded = written.contains { division.isTriple ? $0 % 24 != 0 : $0 % 12 != 0 }
                    if isNeeded || inThrees {
                        cost += banned.contains(division) ? 60
                            : swing > 0 && (division == .sixteenths || division == .thirtySeconds) ? 9
                            : division.cost(inThrees: inThrees)
                    } else if division.isTriple {
                        cost += 0.05
                    }
                }
                costs[d] = cost
                options.append(written)
            }
            chosen.append(options)
            if score.isEmpty {
                score = costs
                continue
            }
            var next = costs, links = [Int](repeating: 0, count: divisions.count)
            for d in divisions.indices {
                var best = Double.infinity
                for e in divisions.indices {
                    let change = (d == e ? 0 : 0.12) + (divisions[d].isTriple != divisions[e].isTriple ? 1.3 : 0)
                    if score[e] + change < best {
                        best = score[e] + change
                        links[d] = e
                    }
                }
                next[d] += best
            }
            score = next
            back.append(links)
        }

        var state = 0
        for d in score.indices where score[d] < score[state] { state = d }
        let cost = score[state]
        var path = [state]
        for links in back.reversed() {
            state = links[state]
            path.append(state)
        }
        path.reverse()
        var result = [Int](repeating: 0, count: times.count), used: [Int: Division] = [:]
        for (number, inside) in inBeat.enumerated() where !inside.isEmpty {
            for (index, tick) in zip(inside, chosen[number][path[number]]) {
                result[index] = (firstBeat + number) * ticksPerBeat + tick
            }
            used[firstBeat + number] = divisions[path[number]]
        }
        return (result, used, cost)
    }

    static func floorDivide(_ a: Int, _ b: Int) -> Int {
        let quotient = a / b
        return a % b != 0 && (a < 0) != (b < 0) ? quotient - 1 : quotient
    }
}
