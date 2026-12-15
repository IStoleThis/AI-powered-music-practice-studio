import Foundation

/// In-place iterative radix-2 FFT for power-of-two sizes. Plain Swift, so the analysis
/// gives identical results on iPhone and in the Linux unit tests.
struct FFT {
    let size: Int
    private let levels: Int
    private let cosTable: [Double]
    private let sinTable: [Double]
    private let bitReversed: [Int]

    init(size: Int) {
        precondition(size >= 2 && size & (size - 1) == 0, "FFT size must be a power of two")
        self.size = size
        levels = size.trailingZeroBitCount
        cosTable = (0..<(size / 2)).map { cos(2 * Double.pi * Double($0) / Double(size)) }
        sinTable = (0..<(size / 2)).map { sin(2 * Double.pi * Double($0) / Double(size)) }
        let bits = size.trailingZeroBitCount
        bitReversed = (0..<size).map { index in
            var value = 0
            var input = index
            for _ in 0..<bits { value = (value << 1) | (input & 1); input >>= 1 }
            return value
        }
    }

    /// Forward transform of `real` + i·`imag`, in place.
    func transform(real: inout [Double], imag: inout [Double]) {
        for i in 0..<size {
            let j = bitReversed[i]
            if j > i { real.swapAt(i, j); imag.swapAt(i, j) }
        }
        var half = 1
        while half < size {
            let step = size / (half * 2)
            var start = 0
            while start < size {
                var k = 0
                for j in start..<(start + half) {
                    let c = cosTable[k], s = sinTable[k]
                    let l = j + half
                    let tr = real[l] * c + imag[l] * s
                    let ti = -real[l] * s + imag[l] * c
                    real[l] = real[j] - tr
                    imag[l] = imag[j] - ti
                    real[j] += tr
                    imag[j] += ti
                    k += step
                }
                start += half * 2
            }
            half *= 2
        }
    }
}

/// Spectral-flux onset strength, computed the way librosa's `onset.onset_strength` does by
/// default: log-power mel spectrogram (2048-point frames, 512 hop, 128 bands), then the mean
/// rise per band from one frame to the next. Peaks mark where new sounds begin, which is
/// what the beat tracker follows.
struct OnsetEnvelope: Sendable {
    /// Onset strength per frame.
    var values: [Double]
    /// The same, measured only in the lowest bands (kick drum and bass), for finding bar lines.
    var lowBandValues: [Double]
    /// Frames per second.
    var frameRate: Double

    static let fftSize = 2048
    static let hopSize = 512
    static let melBands = 128

    /// `samples` must be mono at `sampleRate` (22,050 Hz in this app).
    static func compute(samples: [Float], sampleRate: Double) -> OnsetEnvelope {
        let n = fftSize
        let hop = hopSize
        let frameRate = sampleRate / Double(hop)
        guard samples.count > n else { return OnsetEnvelope(values: [], lowBandValues: [], frameRate: frameRate) }

        let filters = melFilterBank(sampleRate: sampleRate, fftSize: n, bands: melBands)
        let lowBandCount = melBandIndex(below: 150, sampleRate: sampleRate, bands: melBands)
        let fft = FFT(size: n)
        let window = (0..<n).map { 0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n)) } // periodic Hann

        // Centered frames, as librosa does: frame t is centered on sample t * hop.
        let frameCount = 1 + samples.count / hop
        var melDB = [[Double]](repeating: [], count: frameCount)
        var real = [Double](repeating: 0, count: n)
        var imag = [Double](repeating: 0, count: n)
        var power = [Double](repeating: 0, count: n / 2 + 1)
        var globalMax = -Double.infinity

        for t in 0..<frameCount {
            let center = t * hop
            for i in 0..<n {
                // Reflect-free zero padding at the edges keeps this simple; the edges carry no beats.
                let index = center - n / 2 + i
                real[i] = index >= 0 && index < samples.count ? Double(samples[index]) * window[i] : 0
                imag[i] = 0
            }
            fft.transform(real: &real, imag: &imag)
            for k in 0...(n / 2) { power[k] = real[k] * real[k] + imag[k] * imag[k] }
            var bands = [Double](repeating: 0, count: melBands)
            for (b, filter) in filters.enumerated() {
                var sum = 0.0
                for (k, weight) in zip(filter.range, filter.weights) { sum += power[k] * weight }
                let db = 10 * log10(max(1e-10, sum))
                bands[b] = db
                globalMax = max(globalMax, db)
            }
            melDB[t] = bands
        }

        // top_db = 80: nothing quieter than 80 dB below the loudest band.
        let floor = globalMax - 80
        // Like librosa, report the rise into frame t at t + n_fft / (2 * hop): a centered
        // 2048-sample frame starts hearing a new sound about two frames before it begins.
        let delay = n / (2 * hop)
        var values = [Double](repeating: 0, count: frameCount)
        var low = [Double](repeating: 0, count: frameCount)
        for t in 1..<frameCount where t + delay < frameCount {
            var sum = 0.0
            var lowSum = 0.0
            for b in 0..<melBands {
                let rise = max(0, max(floor, melDB[t][b]) - max(floor, melDB[t - 1][b]))
                sum += rise
                if b < lowBandCount { lowSum += rise }
            }
            values[t + delay] = sum / Double(melBands)
            low[t + delay] = lowSum / Double(max(1, lowBandCount))
        }
        return OnsetEnvelope(values: values, lowBandValues: low, frameRate: frameRate)
    }

    /// Builds an envelope at `frameRate` from note-start activations (any frame times),
    /// keeping the strongest value that falls into each output frame.
    static func resample(times: [Double], values: [Double], frameRate: Double, frameCount: Int) -> [Double] {
        var output = [Double](repeating: 0, count: frameCount)
        for (time, value) in zip(times, values) {
            let frame = Int((time * frameRate).rounded())
            if frame >= 0 && frame < frameCount { output[frame] = max(output[frame], value) }
        }
        return output
    }

    // MARK: - Mel filter bank (Slaney scale and area normalization, as librosa's defaults)

    struct MelFilter { var range: Range<Int>; var weights: [Double] }

    static func hzToMel(_ hz: Double) -> Double {
        let fSp = 200.0 / 3
        let minLogHz = 1000.0
        let minLogMel = minLogHz / fSp
        let logStep = log(6.4) / 27
        return hz >= minLogHz ? minLogMel + log(hz / minLogHz) / logStep : hz / fSp
    }

    static func melToHz(_ mel: Double) -> Double {
        let fSp = 200.0 / 3
        let minLogHz = 1000.0
        let minLogMel = minLogHz / fSp
        let logStep = log(6.4) / 27
        return mel >= minLogMel ? minLogHz * exp(logStep * (mel - minLogMel)) : fSp * mel
    }

    static func melFilterBank(sampleRate: Double, fftSize: Int, bands: Int) -> [MelFilter] {
        let binCount = fftSize / 2 + 1
        let fftFrequencies = (0..<binCount).map { Double($0) * sampleRate / Double(fftSize) }
        let minMel = hzToMel(0)
        let maxMel = hzToMel(sampleRate / 2)
        let melPoints = (0..<(bands + 2)).map { melToHz(minMel + (maxMel - minMel) * Double($0) / Double(bands + 1)) }
        return (0..<bands).map { b in
            let lower = melPoints[b], center = melPoints[b + 1], upper = melPoints[b + 2]
            let norm = 2 / (upper - lower)
            var first = binCount, last = -1
            var weights = [Double](repeating: 0, count: binCount)
            for (k, frequency) in fftFrequencies.enumerated() {
                let rising = (frequency - lower) / (center - lower)
                let falling = (upper - frequency) / (upper - center)
                let weight = max(0, min(rising, falling)) * norm
                if weight > 0 { weights[k] = weight; first = min(first, k); last = max(last, k) }
            }
            guard last >= first else { return MelFilter(range: 0..<0, weights: []) }
            return MelFilter(range: first..<(last + 1), weights: Array(weights[first...last]))
        }
    }

    /// Number of mel bands whose center lies below `hz`.
    static func melBandIndex(below hz: Double, sampleRate: Double, bands: Int) -> Int {
        let maxMel = hzToMel(sampleRate / 2)
        let target = hzToMel(hz)
        return max(1, Int((target / maxMel * Double(bands + 1)).rounded(.down)))
    }
}
