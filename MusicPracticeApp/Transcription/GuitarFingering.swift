import Foundation

/// Chooses a string and fret for every note so the part is comfortable to play: notes that
/// sound together go on different strings within a hand's reach, the hand stays in one
/// place where it can, and lower positions and open strings are slightly preferred.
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
        /// A position for every pitch when the fingering is already known (lessons): used as is.
        var fixed: [Position?]? = nil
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

        let candidates: [[Candidate]] = chords.map { chord in
            if let fixed = chord.fixed, fixed.count == chord.pitches.count, fixed.allSatisfy({ $0 != nil }) {
                let positions = fixed.compactMap { $0 }
                return [Candidate(positions: fixed, cost: 0, hand: handPosition(positions))]
            }
            let pitches = chord.pitches
            var active = Array(pitches.indices)
            while true {
                let options = enumerate(pitches: active.map { pitches[$0] }, tuning: tuning)
                if !options.isEmpty || active.isEmpty {
                    let scored = options.map { option -> Candidate in
                        var positions = [Position?](repeating: nil, count: pitches.count)
                        for (slot, index) in active.enumerated() { positions[index] = option[slot] }
                        return Candidate(positions: positions, cost: localCost(option) + Double(pitches.count - active.count) * 4,
                                         hand: handPosition(option))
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
        for i in 1..<candidates.count {
            let gap = chords[i].time - chords[i - 1].time
            let movementWeight = gap > 2 ? 0.15 : (gap > 1 ? 0.3 : 0.6)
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
