import Foundation

/// Maps between seconds and beat positions along a (possibly uneven) list of beat times.
/// Position 0 is the first beat, 1.5 is halfway between the second and third, and so on.
/// Before the first and after the last beat it continues at the median beat length.
struct BeatGrid: Sendable {
    let beats: [Double]
    /// Seconds between beats, usually.
    let period: Double
    /// The same before the first beat and after the last one, where the tempo of the beats next to them
    /// goes on.
    private let leadIn: Double, tail: Double

    /// `beats` must be increasing; with fewer than two beats a 120 BPM grid from
    /// `fallbackStart` is used instead.
    init(beats: [Double], fallbackStart: Double = 0) {
        if beats.count >= 2 {
            self.beats = beats
            period = BeatGrid.medianInterval(beats)
            let last = beats.count - 1, some = min(4, last)
            leadIn = max(0.05, (beats[some] - beats[0]) / Double(some))
            tail = max(0.05, (beats[last] - beats[last - some]) / Double(some))
        } else {
            self.beats = [fallbackStart, fallbackStart + 0.5]
            period = 0.5
            leadIn = 0.5
            tail = 0.5
        }
    }

    func position(of time: Double) -> Double {
        guard let first = beats.first, let last = beats.last else { return 0 }
        if time <= first { return (time - first) / leadIn }
        if time >= last { return Double(beats.count - 1) + (time - last) / tail }
        var low = 0, high = beats.count - 1          // beats[low] <= time < beats[high]
        while high - low > 1 {
            let middle = (low + high) / 2
            if beats[middle] <= time { low = middle } else { high = middle }
        }
        return Double(low) + (time - beats[low]) / (beats[high] - beats[low])
    }

    func time(at position: Double) -> Double {
        guard let first = beats.first, let last = beats.last else { return 0 }
        if position <= 0 { return first + position * leadIn }
        let lastIndex = Double(beats.count - 1)
        if position >= lastIndex { return last + (position - lastIndex) * tail }
        let index = Int(position)
        let fraction = position - Double(index)
        return beats[index] + fraction * (beats[index + 1] - beats[index])
    }

    static func medianInterval(_ beats: [Double]) -> Double {
        guard beats.count >= 2 else { return 0.5 }
        let intervals = zip(beats.dropFirst(), beats).map { $0 - $1 }.sorted()
        return max(0.05, intervals[intervals.count / 2])
    }

    static func tempoBPM(of beats: [Double]) -> Double {
        60 / medianInterval(beats)
    }

    /// Doubles (2), halves (0.5) or keeps (1) the number of beats.
    static func rescale(_ beats: [Double], multiplier: Double) -> [Double] {
        guard beats.count >= 2 else { return beats }
        if multiplier >= 1.5 {
            var result: [Double] = []
            result.reserveCapacity(beats.count * 2)
            for (current, next) in zip(beats, beats.dropFirst()) {
                result.append(current)
                result.append((current + next) / 2)
            }
            result.append(beats[beats.count - 1])
            return result
        }
        if multiplier <= 0.75 {
            return stride(from: 0, to: beats.count, by: 2).map { beats[$0] }
        }
        return beats
    }
}

/// Finds the song's tempo, its beats and where bars begin.
enum BeatTracker {
    struct Result: Sendable {
        var beats: [Double]
        var tempoBPM: Double
    }

    /// Tracks beats in an onset envelope (see `OnsetEnvelope`).
    static func track(envelope: [Double], frameRate: Double) -> Result? {
        guard envelope.count > Int(frameRate * 4), let bpm = estimateTempo(envelope: envelope, frameRate: frameRate) else {
            return nil
        }
        let frames = trackBeats(envelope: envelope, frameRate: frameRate, bpm: bpm)
        let beats = frames.map { Double($0) / frameRate }
        guard beats.count >= 2 else { return nil }
        return Result(beats: beats, tempoBPM: BeatGrid.tempoBPM(of: beats))
    }

    // MARK: - Tempo

    /// Scores each candidate beat length by how strongly the onsets repeat at that length and
    /// at the related note lengths (half a beat, two beats, a 3/4 bar and a 4/4 bar), then
    /// weighs it by how common the tempo is. Checking the related lengths together stops a
    /// strong syncopated pattern (such as repeated dotted eighths) from being taken for the beat.
    static func estimateTempo(envelope: [Double], frameRate: Double,
                              minimumBPM: Double = 50, maximumBPM: Double = 200) -> Double? {
        let profile = autocorrelation(of: envelope, frameRate: frameRate,
                                      maxLag: Int(4.2 * 60 / minimumBPM * frameRate))
        guard profile.count > 4 else { return nil }

        func ac(_ lag: Double) -> Double {
            guard lag >= 0 else { return 0 }
            let index = Int(lag)
            guard index + 1 < profile.count else { return 0 }
            let fraction = lag - Double(index)
            return profile[index] * (1 - fraction) + profile[index + 1] * fraction
        }

        let comb: [(multiple: Double, weight: Double)] = [(0.5, 0.5), (1, 1), (2, 0.6), (3, 0.3), (4, 0.6)]
        var best: (score: Double, bpm: Double)?
        var bpm = minimumBPM
        while bpm <= maximumBPM {
            let period = 60 / bpm * frameRate
            var score = 0.0
            for term in comb { score += term.weight * max(0, ac(period * term.multiple)) }
            score *= tempoPrior(bpm)
            if best == nil || score > best!.score { best = (score, bpm) }
            bpm += 0.25
        }
        guard let chosen = best, chosen.score > 0 else { return nil }
        return chosen.bpm
    }

    /// How likely a tempo is in popular music: log-normal, centred on 100 BPM.
    static func tempoPrior(_ bpm: Double) -> Double {
        let octaves = log2(bpm / 100) / 0.7
        return exp(-0.5 * octaves * octaves)
    }

    /// Average normalised autocorrelation of the envelope over 12-second windows, after
    /// removing its slowly changing level. Windowing keeps gradual tempo drift from blurring
    /// the longer lags.
    static func autocorrelation(of envelope: [Double], frameRate: Double, maxLag: Int) -> [Double] {
        let n = envelope.count
        guard n > 8 else { return [] }
        // Subtract a 1-second moving average and keep only the rises.
        let radius = max(1, Int(frameRate / 2))
        var prefix = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + envelope[i] }
        var x = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let lo = max(0, i - radius), hi = min(n, i + radius + 1)
            x[i] = max(0, envelope[i] - (prefix[hi] - prefix[lo]) / Double(hi - lo))
        }

        let window = min(n, Int(12 * frameRate))
        let lags = min(maxLag, window - 1)
        guard lags > 2 else { return [] }
        let hop = max(1, Int(3 * frameRate))
        var sum = [Double](repeating: 0, count: lags + 1)
        var windows = 0
        var start = 0
        while start + window <= n {
            var energy = 0.0
            for i in start..<(start + window) { energy += x[i] * x[i] }
            if energy > 1e-12 {
                for lag in 0...lags {
                    var acc = 0.0
                    for i in start..<(start + window - lag) { acc += x[i] * x[i + lag] }
                    sum[lag] += acc / energy
                }
                windows += 1
            }
            if start + window == n { break }
            start = min(start + hop, n - window)
        }
        guard windows > 0 else { return [] }
        return sum.map { $0 / Double(windows) }
    }

    // MARK: - Beats (dynamic programming, after Ellis 2007 / librosa.beat.beat_track)

    /// Picks beat frames that sit on strong onsets while keeping close to the tempo.
    static func trackBeats(envelope: [Double], frameRate: Double, bpm: Double, tightness: Double = 100) -> [Int] {
        let n = envelope.count
        guard n > 2 else { return [] }
        let period = (frameRate * 60 / bpm).rounded()

        // Normalise by the standard deviation, then smooth with a Gaussian a fraction of a beat wide.
        let mean = envelope.reduce(0, +) / Double(n)
        let variance = envelope.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(1, n - 1))
        let scale = 1 / (variance.squareRoot() + 1e-12)
        let half = Int(period)
        let kernel = (-half...half).map { exp(-0.5 * pow(Double($0) * 32 / period, 2)) }
        var local = [Double](repeating: 0, count: n)
        for i in 0..<n {
            var acc = 0.0
            for (k, weight) in kernel.enumerated() {
                let j = i + k - half
                if j >= 0 && j < n { acc += weight * envelope[j] * scale }
            }
            local[i] = acc
        }

        var cumulative = [Double](repeating: 0, count: n)
        var backlink = [Int](repeating: -1, count: n)
        let threshold = 0.01 * (local.max() ?? 0)
        var firstBeat = true
        let nearest = Int((period / 2).rounded())
        let farthest = Int(2 * period)
        for i in 0..<n {
            var bestScore = -Double.infinity
            var bestLocation = -1
            var location = i - nearest
            while location >= i - farthest && location >= 0 {
                let gap = log(Double(i - location)) - log(period)
                let score = cumulative[location] - tightness * gap * gap
                if score > bestScore { bestScore = score; bestLocation = location }
                location -= 1
            }
            cumulative[i] = bestLocation >= 0 ? local[i] + bestScore : local[i]
            if firstBeat && local[i] < threshold {
                backlink[i] = -1
            } else {
                backlink[i] = bestLocation
                firstBeat = false
            }
        }

        // The last beat is the last local maximum of the cumulative score above half the median peak.
        var peaks: [Int] = []
        for i in 1..<(n - 1) where cumulative[i] > cumulative[i - 1] && cumulative[i] >= cumulative[i + 1] {
            peaks.append(i)
        }
        let peakScores = peaks.map { cumulative[$0] }.sorted()
        let median = peakScores.isEmpty ? 0 : peakScores[peakScores.count / 2]
        var tail = n - 1
        if let last = peaks.last(where: { cumulative[$0] >= 0.5 * median }) { tail = last }

        var beats: [Int] = []
        var index = tail
        while index >= 0 {
            beats.append(index)
            index = backlink[index]
        }
        beats.reverse()

        // Drop weak beats at the start and end (before the music starts or after it stops).
        let smoothed = smoothedBeatStrength(local: local, beats: beats)
        let rms = (smoothed.reduce(0) { $0 + $1 * $1 } / Double(max(1, smoothed.count))).squareRoot()
        let floor = 0.5 * rms
        while let first = beats.first, local[first] <= floor { beats.removeFirst() }
        while let last = beats.last, local[last] <= floor { beats.removeLast() }
        return beats
    }

    private static func smoothedBeatStrength(local: [Double], beats: [Int]) -> [Double] {
        let values = beats.map { local[$0] }
        let window = [0.0, 0.5, 1, 0.5, 0.0] // np.hanning(5)
        return values.indices.map { i in
            var acc = 0.0
            for (k, weight) in window.enumerated() {
                let j = i + k - 2
                if j >= 0 && j < values.count { acc += weight * values[j] }
            }
            return acc
        }
    }

    // MARK: - Bars

    /// Guesses which beat (0 ..< beatsPerBar) starts a bar. Bars tend to start with a kick
    /// drum, a low note and a change of chord, so each beat is scored on those three cues and
    /// the phase with the highest average wins.
    static func estimateBarOffset(beats: [Double], beatsPerBar: Int, notes: [DetectedNote],
                                  lowBand: [Double], lowBandFrameRate: Double) -> Int {
        guard beatsPerBar > 1, beats.count >= beatsPerBar * 2 else { return 0 }
        let grid = BeatGrid(beats: beats)
        let count = beats.count

        var kick = [Double](repeating: 0, count: count)
        if !lowBand.isEmpty {
            let reach = max(1, Int(0.05 * lowBandFrameRate))
            for (k, time) in beats.enumerated() {
                let center = Int((time * lowBandFrameRate).rounded())
                let first = max(0, center - reach), last = min(lowBand.count - 1, center + reach)
                guard first <= last else { continue }
                kick[k] = lowBand[first...last].max() ?? 0
            }
        }

        var low = [Double](repeating: 0, count: count)
        var chroma = [[Double]](repeating: [Double](repeating: 0, count: 12), count: count)
        for note in notes {
            let position = grid.position(of: note.start)
            let nearest = Int(position.rounded())
            if nearest >= 0 && nearest < count && abs(position - Double(nearest)) < 0.15 {
                let lowness = note.midi <= 52 ? 1.5 : 1.0
                low[nearest] += note.amplitude * min(note.duration, 2 * grid.period) * lowness
            }
            // Spread each note's pitch class over the beats it sounds in.
            let first = max(0, Int(position.rounded(.down)))
            let last = min(count - 1, Int(grid.position(of: note.end).rounded(.down)))
            if first <= last {
                for k in first...last { chroma[k][((note.midi % 12) + 12) % 12] += note.amplitude }
            }
        }

        var change = [Double](repeating: 0, count: count)
        let span = max(1, beatsPerBar / 2)
        for k in span..<max(span, count - span) {
            var before = [Double](repeating: 0, count: 12)
            var after = [Double](repeating: 0, count: 12)
            for j in (k - span)..<k { for c in 0..<12 { before[c] += chroma[j][c] } }
            for j in k..<(k + span) { for c in 0..<12 { after[c] += chroma[j][c] } }
            change[k] = 1 - cosineSimilarity(before, after)
        }

        let features = [standardized(kick), standardized(low), standardized(change)]
        var bestPhase = 0
        var bestScore = -Double.infinity
        for phase in 0..<beatsPerBar {
            var total = 0.0
            var samples = 0
            var k = phase
            while k < count {
                for feature in features { total += feature[k] }
                samples += 1
                k += beatsPerBar
            }
            let score = total / Double(max(1, samples))
            if score > bestScore { bestScore = score; bestPhase = phase }
        }
        return bestPhase
    }

    private static func standardized(_ values: [Double]) -> [Double] {
        guard !values.isEmpty else { return values }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        let deviation = variance.squareRoot()
        guard deviation > 1e-9 else { return values.map { _ in 0 } }
        return values.map { ($0 - mean) / deviation }
    }

    private static func cosineSimilarity(_ a: [Double], _ b: [Double]) -> Double {
        var dot = 0.0, na = 0.0, nb = 0.0
        for i in 0..<min(a.count, b.count) { dot += a[i] * b[i]; na += a[i] * a[i]; nb += b[i] * b[i] }
        guard na > 0, nb > 0 else { return 1 }
        return dot / (na.squareRoot() * nb.squareRoot())
    }
}
