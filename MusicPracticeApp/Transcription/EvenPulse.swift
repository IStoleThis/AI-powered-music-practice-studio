import Foundation

/// A pulse that keeps its tempo, and changes it only where the music does.
///
/// Beats found in a recording are each a few hundredths of a second early or late. Played back, that
/// sounds like somebody who can't keep time, and the cursor lurches over the score. So the beats are
/// evened out: they stay close to where they were found, and a change of tempo has to be worth it.
/// Because its price grows with the size of the change and not with its square, the result holds one
/// tempo for as long as it can and then changes it in one place, instead of a little on every beat.
enum EvenPulse {
    /// Where something that was played belongs on the pulse.
    struct Place: Sendable {
        /// When it was played, in seconds.
        var time: Double
        /// The beat it falls on or comes after, and how far it is on the way to the next one.
        var beat: Int
        var fraction: Double
    }

    /// - Parameters:
    ///   - beats: the beats as they were found.
    ///   - places: strums whose place on the pulse is known; the pulse is lined up with them as well.
    ///   - stiffness: what a change of tempo costs, against being off.
    ///   - trust: how much the found beats count; a strum counts `pull`.
    ///   - start: a first guess, when there is a better one than the found beats.
    static func level(_ beats: [Double], places: [Place] = [], stiffness: Double = 0.01, trust: Double = 1,
                      pull: Double = 0.5, from start: [Double]? = nil) -> [Double] {
        let count = beats.count
        guard count >= 3 else { return beats }
        let places = places.filter { $0.beat >= 0 && $0.beat < count - 1 }
        // What is off by more than this counts less and less: it is wrong rather than untidy.
        let wild = 0.03
        // Smaller changes from one beat to the next than this don't matter.
        let least = 0.0008
        var result = start ?? beats

        // Least squares, over and over, with weights that follow from the last round.
        for _ in 0..<12 {
            var system = Band(count: count)
            for i in 0..<count {
                let miss = abs(beats[i] - result[i]) / wild, weight = trust / max(1, miss * miss)
                system.diagonal[i] = weight
                system.right[i] = weight * beats[i]
            }
            for place in places {
                let i = place.beat, b = place.fraction, a = 1 - b
                let miss = abs(place.time - (a * result[i] + b * result[i + 1]))
                guard miss <= 0.09 else { continue }
                let weight = pull / max(1, (miss / wild) * (miss / wild))
                system.diagonal[i] += weight * a * a
                system.first[i] += weight * a * b
                system.diagonal[i + 1] += weight * b * b
                system.right[i] += weight * a * place.time
                system.right[i + 1] += weight * b * place.time
            }
            for i in 1..<(count - 1) {
                let change = abs(result[i - 1] - 2 * result[i] + result[i + 1])
                system.straighten(at: i, by: stiffness / max(change, least))
            }
            let next = system.solution()
            let moved = zip(next, result).reduce(0) { max($0, abs($1.0 - $1.1)) }
            result = next
            if moved < 2e-5 { break }
        }
        return result
    }

    /// Linear equations whose matrix is symmetric and only has five diagonals.
    private struct Band {
        /// The middle diagonal and the two to its right.
        var diagonal: [Double], first: [Double], second: [Double]
        var right: [Double]

        init(count: Int) {
            diagonal = [Double](repeating: 0, count: count)
            first = diagonal
            second = diagonal
            right = diagonal
        }

        /// Number `i` wants to be halfway between its neighbours.
        mutating func straighten(at i: Int, by weight: Double) {
            diagonal[i - 1] += weight
            diagonal[i] += 4 * weight
            diagonal[i + 1] += weight
            first[i - 1] -= 2 * weight
            first[i] -= 2 * weight
            second[i - 1] += weight
        }

        func solution() -> [Double] {
            let count = diagonal.count
            var pivot = [Double](repeating: 0, count: count), l1 = pivot, l2 = pivot, z = pivot
            for i in 0..<count {
                var p = diagonal[i], r = right[i]
                if i > 0 {
                    p -= l1[i - 1] * l1[i - 1] * pivot[i - 1]
                    r -= l1[i - 1] * z[i - 1]
                }
                if i > 1 {
                    p -= l2[i - 2] * l2[i - 2] * pivot[i - 2]
                    r -= l2[i - 2] * z[i - 2]
                }
                pivot[i] = p
                z[i] = r
                if i + 1 < count { l1[i] = (first[i] - (i > 0 ? l2[i - 1] * l1[i - 1] * pivot[i - 1] : 0)) / p }
                if i + 2 < count { l2[i] = second[i] / p }
            }
            var result = z
            for i in stride(from: count - 1, through: 0, by: -1) {
                result[i] = z[i] / pivot[i]
                if i + 1 < count { result[i] -= l1[i] * result[i + 1] }
                if i + 2 < count { result[i] -= l2[i] * result[i + 2] }
            }
            return result
        }
    }
}
