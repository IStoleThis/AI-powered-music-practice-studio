import Foundation

/// Chooses a string and fret for every note so the part is comfortable to play: notes that
/// sound together go on different strings within a hand's reach, the hand stays in one
/// place where it can, and lower positions and open strings are slightly preferred. What is heard
/// of the playing counts as well: a hammer-on or slide stays on its string, a bend needs a fretted
/// one, a ringing note keeps its string to itself, and lead lines are rather played up the neck.
/// Audio alone cannot tell which string was really used, so this is a playable suggestion.
enum GuitarFingering {
    /// Standard tuning, lowest string first: E2 A2 D3 G3 B3 E4.
    static let standardTuning = [40, 45, 50, 55, 59, 64]
    static let maximumFret = 24
    /// Frets the hand can cover without a stretch.
    static let comfortableSpan = 4
    static let maximumSpan = 5

    struct Position: Equatable, Sendable {
        /// 0 = lowest (thickest) string.
        var string: Int
        var fret: Int
    }

    struct ChordInput: Sendable {
        /// MIDI pitches sounding together.
        var pitches: [Int]
        /// Detection confidence for each pitch; the weakest are dropped if the chord can't be played.
        var weights: [Double]
        /// Start time in seconds, used to relax hand-movement costs across rests.
        var time: Double
        /// A position for every pitch when the fingering is already known: used as is. Where only some
        /// are known, they are kept if the rest can be played with them.
        var fixed: [Position?]? = nil
        /// How each pitch is played, when that is known.
        var playing: [Playing]? = nil
    }

    /// What the way a note is played says about the string it is on.
    struct Playing: Sendable {
        /// The pitch of the chord before that it is hammered, pulled or slid from.
        var source: Int?
        var isSlid = false
        /// Half steps it is bent.
        var bend = 0
        var hasVibrato = false
        /// Pitches of the chord before that still ring.
        var ringing: [Int] = []
    }

    /// For every chord, one position per pitch (nil where a note had to be left out).
    static func assign(_ chords: [ChordInput], tuning: [Int] = standardTuning) -> [[Position?]] {
        guard !chords.isEmpty else { return [] }

        struct Candidate {
            var positions: [Position?]
            var cost: Double
            /// Fret where the index finger sits, or nil when only open strings are used.
            var hand: Double?
        }

        let leads = leadLines(chords)
        let candidates: [[Candidate]] = chords.enumerated().map { number, chord in
            let fixed = chord.fixed.flatMap { $0.count == chord.pitches.count ? $0 : nil }
            if let fixed, fixed.allSatisfy({ $0 != nil }) {
                return [Candidate(positions: fixed, cost: 0, hand: handPosition(fixed.compactMap { $0 }))]
            }
            let pitches = chord.pitches, playing = chord.playing
            var active = Array(pitches.indices)
            while true {
                let options = enumerate(pitches: active.map { pitches[$0] }, tuning: tuning)
                if !options.isEmpty || active.isEmpty {
                    let scored = options.map { option -> Candidate in
                        var positions = [Position?](repeating: nil, count: pitches.count)
                        var cost = localCost(option) + Double(pitches.count - active.count) * 4
                        for (slot, index) in active.enumerated() {
                            let position = option[slot]
                            positions[index] = position
                            if let known = fixed?[index], known != position { cost += 3 }
                            if leads[number] { cost += leadCost(position) }
                            if let playing { cost += touchCost(position, playing[index]) }
                        }
                        return Candidate(positions: positions, cost: cost, hand: handPosition(option))
                    }
                    let best = scored.sorted { $0.cost < $1.cost }.prefix(48)
                    return best.isEmpty ? [Candidate(positions: pitches.map { _ in nil }, cost: 0, hand: nil)] : Array(best)
                }
                // Leave out the least certain note and try again.
                let weakest = active.min { chord.weights[$0] < chord.weights[$1] }!
                active.removeAll { $0 == weakest }
            }
        }

        // Viterbi over the chord sequence.
        var cost = candidates[0].map(\.cost)
        var hands = candidates[0].map(\.hand)
        var back: [[Int]] = [Array(repeating: -1, count: candidates[0].count)]
        for i in 1..<max(1, candidates.count) {
            let gap = chords[i].time - chords[i - 1].time
            let movementWeight = gap > 2 ? 0.15 : (gap > 1 ? 0.3 : 0.6)
            let playing = chords[i].playing
            var newCost = [Double](repeating: .infinity, count: candidates[i].count)
            var newHands = [Double?](repeating: nil, count: candidates[i].count)
            var links = [Int](repeating: 0, count: candidates[i].count)
            for (j, candidate) in candidates[i].enumerated() {
                for (k, previousCost) in cost.enumerated() {
                    var total = previousCost + candidate.cost
                    // Open-only chords leave the hand where it was.
                    let previousHand = hands[k]
                    if let hand = candidate.hand, let previousHand {
                        total += movementWeight * abs(hand - previousHand)
                    }
                    if let playing {
                        let before = candidates[i - 1][k].positions
                        for (position, how) in zip(candidate.positions, playing) {
                            if let position { total += linkCost(position, how, after: before) }
                        }
                    }
                    if total < newCost[j] {
                        newCost[j] = total
                        links[j] = k
                        newHands[j] = candidate.hand ?? previousHand
                    }
                }
            }
            cost = newCost
            hands = newHands
            back.append(links)
        }

        var choice = cost.indices.min { cost[$0] < cost[$1] } ?? 0
        var result = [[Position?]](repeating: [], count: candidates.count)
        for i in stride(from: candidates.count - 1, through: 0, by: -1) {
            result[i] = candidates[i][choice].positions
            choice = back[i][choice]
            if choice < 0 { choice = 0 }
        }
        return result
    }

    // MARK: - Costs

    /// Which chords belong to a lead line: single notes, at most two together, with bends or vibrato
    /// in the few seconds around them.
    private static func leadLines(_ chords: [ChordInput]) -> [Bool] {
        let isThin = chords.map { $0.pitches.count <= 2 }
        let sings = chords.map { $0.playing?.contains { $0.bend > 0 || $0.hasVibrato } ?? false }
        guard sings.contains(true) else { return isThin.map { _ in false } }
        var first = 0, last = 0, thin = 0, singing = 0
        return chords.indices.map { index in
            while last < chords.count && chords[last].time - chords[index].time <= 5 {
                if isThin[last] {
                    thin += 1
                    if sings[last] { singing += 1 }
                }
                last += 1
            }
            while chords[index].time - chords[first].time > 5 {
                if isThin[first] {
                    thin -= 1
                    if sings[first] { singing -= 1 }
                }
                first += 1
            }
            return isThin[index] && Double(singing) >= max(2, 0.12 * Double(thin))
        }
    }

    /// Lead lines are rather played up the neck than on open strings.
    private static func leadCost(_ position: Position) -> Double {
        position.fret == 0 ? 0.75 : position.fret < 4 ? 0.3 : -0.034 * Double(min(position.fret, 12))
    }

    /// Bends and vibrato need a finger on the string, and thin strings bend more easily.
    private static func touchCost(_ position: Position, _ playing: Playing) -> Double {
        var cost = 0.0
        if playing.bend > 0 {
            cost += position.fret == 0 ? 3 : position.fret < 3 ? 0.7 : 0
            cost += position.string < 2 ? 0.45 : position.string == 2 && playing.bend > 1 ? 0.35 : 0
        }
        if playing.hasVibrato && position.fret == 0 { cost += 1.6 }
        return cost
    }

    /// A hammer-on, pull-off or slide stays on its string; a string that rings can't play something else.
    private static func linkCost(_ position: Position, _ playing: Playing, after before: [Position?]) -> Double {
        var cost = 0.0
        if let source = playing.source, let from = before[source] {
            if from.string != position.string {
                cost += 5
            } else if playing.isSlid && (position.fret == 0 || from.fret == 0) {
                cost += 3
            }
        }
        for index in playing.ringing where before[index]?.string == position.string { cost += 2.2 }
        return cost
    }

    // MARK: - Fingers

    /// Suggests a finger for every fretted note (1 index ... 4 little). The hand stays where it is while
    /// the notes are within its reach, one finger for every fret; slides take their finger along, and
    /// the ring finger does the bending. `known` fingers, from lessons and chord shapes, are kept.
    static func fingers(for chords: [ChordInput], positions: [[Position?]], known: [[Int?]]) -> [[Int?]] {
        let reach = 1...22
        var result = known
        // Where the index finger is, chord by chord.
        var steps: [(chord: Int, back: [Int])] = [], total = [Double](repeating: 0, count: reach.count)
        for index in chords.indices {
            let fretted = positions[index].indices.filter { (positions[index][$0]?.fret ?? 0) > 0 }
            guard !fretted.isEmpty else { continue }
            let playing = chords[index].playing
            var costs = reach.map { hand -> Double in
                var cost = 0.0, taken: [Int: Int] = [:]
                for note in fretted {
                    let fret = positions[index][note]!.fret
                    if let finger = known[index][note] {
                        cost += 0.5 * Double(abs(fret - finger + 1 - hand))
                        continue
                    }
                    let place = fret - hand
                    switch place {
                    case 0...2: break
                    case 3: cost += 0.15
                    case 4: cost += 0.9
                    case -1: cost += 1.1
                    default: cost += 6 + 0.5 * Double(abs(place))
                    }
                    if let playing, playing[note].bend > 0 { cost += [0: 1, 1: 0.6, 3: 0.5][place] ?? 0 }
                    if let other = taken[min(3, max(0, place))], other != fret { cost += 5 }
                    taken[min(3, max(0, place))] = fret
                }
                return cost
            }
            var back = Array(costs.indices)
            if let last = steps.last?.chord {
                let gap = chords[index].time - chords[last].time, effort = gap > 1 ? 0.4 : 1.0
                // A slide takes the hand with it; a hammer-on or pull-off needs it to stay.
                var shift = 0, isLinked = false
                if last == index - 1, let playing {
                    for note in fretted {
                        guard let source = playing[note].source, let from = positions[last][source], from.fret > 0,
                              let to = positions[index][note], from.string == to.string else { continue }
                        if playing[note].isSlid { shift = to.fret - from.fret } else { isLinked = true }
                    }
                }
                for hand in costs.indices {
                    var lowest = Double.infinity
                    for old in total.indices {
                        let move = abs(hand - old - shift)
                        let value = total[old] + (move == 0 ? 0 : effort * (1 + 0.25 * Double(move)) + (isLinked ? 3 : 0))
                        if value < lowest {
                            lowest = value
                            back[hand] = old
                        }
                    }
                    costs[hand] += lowest
                }
            }
            total = costs
            steps.append((index, back))
        }

        var hand = total.indices.min { total[$0] < total[$1] } ?? 0
        for (index, back) in steps.reversed() {
            for note in positions[index].indices where known[index][note] == nil {
                guard let fret = positions[index][note]?.fret, fret > 0 else { continue }
                let place = fret - reach.lowerBound - hand
                result[index][note] = (-1...4).contains(place) ? min(3, max(0, place)) + 1 : nil
            }
            hand = back[hand]
        }
        return result
    }

    /// Every way to put the pitches on different strings within reach.
    static func enumerate(pitches: [Int], tuning: [Int]) -> [[Position]] {
        guard !pitches.isEmpty, pitches.count <= tuning.count else { return [] }
        let choices = pitches.map { pitch in
            tuning.indices.compactMap { string -> Position? in
                let fret = pitch - tuning[string]
                return (0...maximumFret).contains(fret) ? Position(string: string, fret: fret) : nil
            }
        }
        var results: [[Position]] = []
        var current: [Position] = []
        var used = Set<Int>()
        func search(_ index: Int) {
            if index == choices.count {
                if span(current) <= maximumSpan { results.append(current) }
                return
            }
            for option in choices[index] where !used.contains(option.string) {
                current.append(option)
                used.insert(option.string)
                if span(current) <= maximumSpan { search(index + 1) }
                used.remove(option.string)
                current.removeLast()
            }
        }
        search(0)
        return results
    }

    /// Distance between the lowest and highest fretted (non-open) notes.
    static func span(_ positions: [Position]) -> Int {
        let fretted = positions.map(\.fret).filter { $0 > 0 }
        guard let low = fretted.min(), let high = fretted.max() else { return 0 }
        return high - low
    }

    static func handPosition(_ positions: [Position]) -> Double? {
        let fretted = positions.map(\.fret).filter { $0 > 0 }
        guard !fretted.isEmpty else { return nil }
        return Double(fretted.reduce(0, +)) / Double(fretted.count)
    }

    static func localCost(_ positions: [Position]) -> Double {
        var cost = 0.0
        for position in positions {
            // Higher frets are harder to read and reach; open strings are easy.
            cost += position.fret == 0 ? -0.15 : 0.04 * Double(position.fret)
            if position.fret > 12 { cost += 0.05 * Double(position.fret - 12) }
        }
        cost += 0.6 * Double(max(0, span(positions) - comfortableSpan))
        // Chords played across adjacent strings are easier than ones that skip strings.
        if positions.count > 1 {
            let strings = positions.map(\.string).sorted()
            let skipped = (strings.last! - strings.first! + 1) - strings.count
            cost += 0.25 * Double(skipped)
        }
        return cost
    }
}
