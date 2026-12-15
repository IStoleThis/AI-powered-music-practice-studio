import Foundation

/// Finds the key of a set of notes with the Krumhansl–Schmuckler method: the time each pitch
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
