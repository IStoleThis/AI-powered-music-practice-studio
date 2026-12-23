import Foundation

/// Finds the key of a song. Its chords say most: the key in which they are most at home wins.
/// Without chords, the notes are compared with the Krumhansl–Schmuckler method: the time each pitch
/// class sounds is correlated with Krumhansl and Kessler's major and minor key profiles in
/// all 24 keys, and the best match wins.
enum KeyDetector {
    struct Estimate: Sendable {
        var key: MusicalKey
        /// Correlation of the winning key, -1...1.
        var correlation: Double
        /// 0...1: how far the best key signature is ahead of the best different signature.
        var confidence: Double
        /// All 24 keys with their correlations, best first.
        var ranking: [(key: MusicalKey, correlation: Double)]
    }

    static let majorProfile: [Double] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    static let minorProfile: [Double] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]

    /// Time each pitch class sounds, weighted by how confident the detection was.
    static func pitchClassHistogram(_ notes: [DetectedNote]) -> [Double] {
        var histogram = [Double](repeating: 0, count: 12)
        for note in notes {
            histogram[((note.midi % 12) + 12) % 12] += max(0, note.duration) * max(0.05, note.amplitude)
        }
        return histogram
    }

    static func estimate(_ notes: [DetectedNote]) -> Estimate? {
        estimate(histogram: pitchClassHistogram(notes))
    }

    /// The key a song's chords belong to, and 0...1: how far it is ahead of every key with other notes.
    static func estimate(chords: [SongChord]) -> (key: MusicalKey, confidence: Double)? {
        let total = chords.reduce(0) { $0 + $1.end - $1.start }
        guard let first = chords.first, let last = chords.last, total > 0 else { return nil }
        // How much a chord belongs in a key, by its distance from the home note.
        func fit(_ chord: SongChord, tonic: Int, isMinorKey: Bool) -> Double {
            let step = (chord.root - tonic + 12) % 12
            if isMinorKey {
                let isOwn = chord.quality.isMinor ? [0, 5, 7].contains(step) : [3, 8, 10].contains(step)
                let value = isOwn ? 1 : chord.quality.isMinor ? -0.3 : step == 7 ? 0.7 : step == 5 ? 0.3 : -0.3
                return value + (step == 0 && chord.quality.isMinor ? 0.45 : step == 7 ? 0.12 : 0)
            }
            let isOwn = chord.quality.isMinor ? [2, 4, 9].contains(step) : [0, 5, 7].contains(step)
            let isBorrowed = chord.quality.isMinor ? step == 5 : [2, 4, 10].contains(step)
            let value = isOwn ? 1 : isBorrowed ? 0.35 : -0.3
            return value + (chord.quality.isMinor ? 0 : step == 0 ? 0.45 : step == 7 ? 0.12 : 0)
        }
        // Songs like to start at home, and to end there.
        func home(_ chord: SongChord) -> MusicalKey { MusicalKey(tonic: chord.root, mode: chord.quality.isMinor ? .minor : .major) }
        let scores = MusicalKey.all.map { key -> Double in
            let sum = chords.reduce(0) {
                $0 + ($1.end - $1.start) * fit($1, tonic: key.tonic, isMinorKey: key.mode == .minor)
            }
            return sum / total + (home(first) == key ? 0.12 : 0) + (home(last) == key ? 0.15 : 0)
        }
        var best = 0
        for index in scores.indices where scores[index] > scores[best] { best = index }
        let winner = MusicalKey.all[best]
        let rival = zip(MusicalKey.all, scores).filter { $0.0 != winner && $0.0 != winner.relative }.map(\.1).max() ?? 0
        return (winner, min(1, max(0, (scores[best] - rival) / 0.35)))
    }

    static func estimate(histogram: [Double]) -> Estimate? {
        guard histogram.count == 12, histogram.contains(where: { $0 > 0 }) else { return nil }
        var ranking: [(key: MusicalKey, correlation: Double)] = []
        for tonic in 0..<12 {
            ranking.append((MusicalKey(tonic: tonic, mode: .major), correlation(histogram, rotated(majorProfile, by: tonic))))
            ranking.append((MusicalKey(tonic: tonic, mode: .minor), correlation(histogram, rotated(minorProfile, by: tonic))))
        }
        ranking.sort { $0.correlation > $1.correlation }
        let best = ranking[0]
        let rival = ranking.first(where: { $0.key.fifths != best.key.fifths })?.correlation ?? -1
        let confidence = min(1, max(0, (best.correlation - rival) / 0.3))
        return Estimate(key: best.key, correlation: best.correlation, confidence: confidence, ranking: ranking)
    }

    /// The profile for a key whose tonic is `tonic` (profile index 0 is the tonic).
    private static func rotated(_ profile: [Double], by tonic: Int) -> [Double] {
        (0..<12).map { profile[((($0 - tonic) % 12) + 12) % 12] }
    }

    private static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        let n = Double(a.count)
        let meanA = a.reduce(0, +) / n, meanB = b.reduce(0, +) / n
        var covariance = 0.0, varianceA = 0.0, varianceB = 0.0
        for i in a.indices {
            covariance += (a[i] - meanA) * (b[i] - meanB)
            varianceA += (a[i] - meanA) * (a[i] - meanA)
            varianceB += (b[i] - meanB) * (b[i] - meanB)
        }
        guard varianceA > 0, varianceB > 0 else { return 0 }
        return covariance / (varianceA.squareRoot() * varianceB.squareRoot())
    }
}
