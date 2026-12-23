import Foundation

/// How loud a recording is over time, in 27 bands 172 times a second, and how loud the overtones of
/// any one note are at a given moment. `NoteReader` uses it to tell a string that is struck from one
/// that rings on, a hammer-on from a picked note, and a palm mute from an open one.
final class SoundPicture {
    /// Samples between two frames (5.8 ms at 22,050 Hz).
    static let hop = 128
    private static let windowSize = 512
    private static let fineWindowSize = 1024
    private static let fineSize = 2048
    /// Level used where there is no sound at all, in dB.
    static let silence = -80.0

    /// Edges of the bands in Hz: even steps at the bottom, six to an octave above 1 kHz.
    static let edges: [Double] = stride(from: 80.0, to: 1000.0, by: 115.0).map { $0 }
        + (1...20).map { 1000 * pow(2, Double($0) / 6) }
    static var bandCount: Int { edges.count - 1 }

    let sampleRate: Double
    /// Number of frames.
    let count: Int
    /// Frames per second.
    let frameRate: Double

    /// Level of the whole sound, of 1.5-4 kHz and of 4-11 kHz in every frame, in dB.
    private(set) var full: [Double] = []
    private(set) var middle: [Double] = []
    private(set) var high: [Double] = []
    /// Level of every band, frame by frame.
    private(set) var bands: [Double] = []
    /// How much the bands rise from three frames earlier, on average: high where a sound starts.
    private(set) var rise: [Double] = []

    private let samples: [Float]
    private var reference = 1e-9
    /// Median of `rise` around every 20th frame.
    private var usualRise: [Double] = []

    private let fineFFT = FFT(size: SoundPicture.fineSize)
    private let fineWindow: [Double]
    private var fineSpectra: [Int: [Float]] = [:]

    init(samples: [Float], sampleRate: Double = Double(BasicPitch.sampleRate)) {
        self.samples = samples
        self.sampleRate = sampleRate
        frameRate = sampleRate / Double(Self.hop)
        count = samples.count / Self.hop + 1
        fineWindow = Self.hann(Self.fineWindowSize)
        measure()
    }

    static func hann(_ size: Int) -> [Double] {
        (0..<size).map { 0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(size)) }
    }

    private func measure() {
        let size = Self.windowSize, half = size / 2, bandCount = Self.bandCount
        let window = Self.hann(size)
        let gain = 2 / window.reduce(0, +)
        let binWidth = sampleRate / Double(size)
        func bins(_ low: Double, _ high: Double) -> Range<Int> {
            let first = min(half + 1, Int((low / binWidth).rounded(.up)))
            let last = min(half + 1, Int((high / binWidth).rounded(.up)))
            return first..<max(first, last)
        }
        let bandBins = (0..<bandCount).map { bins(Self.edges[$0], Self.edges[$0 + 1]) }
        let fullBins = bins(60, 11_000), middleBins = bins(1_500, 4_000), highBins = bins(4_000, 11_000)

        full = [Double](repeating: 0, count: count)
        middle = full
        high = full
        bands = [Double](repeating: 0, count: count * bandCount)
        var total = full

        // Two frames go through one transform: one as the real part, one as the imaginary part.
        let fft = FFT(size: size)
        var real = [Double](repeating: 0, count: size), imag = real
        var power = [Double](repeating: 0, count: half + 1)
        for first in stride(from: 0, to: count, by: 2) {
            for i in 0..<size {
                let a = first * Self.hop - half + i, b = a + Self.hop
                real[i] = a >= 0 && a < samples.count ? Double(samples[a]) * window[i] : 0
                imag[i] = b >= 0 && b < samples.count ? Double(samples[b]) * window[i] : 0
            }
            fft.transform(real: &real, imag: &imag)
            for part in 0..<2 where first + part < count {
                for k in 0...half {
                    let mirror = (size - k) % size
                    let re: Double, im: Double
                    if part == 0 {
                        re = (real[k] + real[mirror]) / 2
                        im = (imag[k] - imag[mirror]) / 2
                    } else {
                        re = (imag[k] + imag[mirror]) / 2
                        im = (real[mirror] - real[k]) / 2
                    }
                    power[k] = (re * re + im * im) * gain * gain
                }
                func energy(_ range: Range<Int>) -> Double {
                    var sum = 0.0
                    for k in range { sum += power[k] }
                    return sum
                }
                let t = first + part
                total[t] = energy(0..<(half + 1)).squareRoot()
                full[t] = energy(fullBins)
                middle[t] = energy(middleBins)
                high[t] = energy(highBins)
                for (b, range) in bandBins.enumerated() { bands[t * bandCount + b] = energy(range) }
            }
        }

        // Levels count from the loud parts of this recording, so its volume doesn't matter.
        reference = total.sorted()[Int(0.95 * Double(count - 1))] + 1e-9
        let reference = self.reference
        func decibels(_ energy: Double) -> Double { 20 * log10(energy.squareRoot() / reference + 1e-4) }
        for t in 0..<count {
            full[t] = decibels(full[t])
            middle[t] = decibels(middle[t])
            high[t] = decibels(high[t])
        }
        for index in bands.indices { bands[index] = decibels(bands[index]) }

        rise = [Double](repeating: 0, count: count)
        for t in 3..<max(3, count) {
            var sum = 0.0
            for b in 0..<bandCount { sum += max(0, bands[t * bandCount + b] - bands[(t - 3) * bandCount + b]) }
            rise[t] = sum / Double(bandCount)
        }
        usualRise = stride(from: 0, to: count, by: 20).map { center in
            Self.median(Array(rise[max(0, center - 60)..<min(count, center + 60)]))
        }
    }

    // MARK: - Questions about a moment

    func frame(at time: Double) -> Int { Int((time * frameRate + 0.5).rounded(.down)) }

    /// The sharpest start of sound close to a moment, and what surrounds it.
    struct Attack {
        /// Its frame.
        var frame = 0
        var rise = 0.0
        /// The same, compared with what is usual around here.
        var relativeRise = 0.0
        /// How much louder it is afterwards.
        var louder = 0.0
        /// How far the sound sinks just before: a pick stops the string for a moment.
        var dip = 0.0
        var bandDip = 0.0
        /// The noise of the pick: how fast the highs fade, and how loud they are.
        var highDecay = 0.0
        var highs = 0.0
        /// How much the bands rise that rise least. A pick is heard in all of them.
        var quietest = 0.0
    }

    func attack(at time: Double) -> Attack {
        let center = frame(at: time)
        var first = max(0, center - 6), last = min(count, center + 10)
        if first >= last {
            first = max(0, min(first, count - 1))
            last = first + 1
        }
        var p = first
        for t in first..<last where rise[t] > rise[p] { p = t }

        var attack = Attack()
        attack.frame = p
        attack.rise = rise[p]
        attack.relativeRise = rise[p] / (usualRise[min(usualRise.count - 1, max(0, center) / 20)] + 0.5)
        attack.louder = mean(full, p + 2, p + 7) - mean(full, p - 8, p - 3)
        attack.dip = min(mean(full, p - 9, p - 4), mean(full, p + 2, p + 8)) - smallest(full, p - 4, p + 3)
        attack.highDecay = largest(high, p, p + 4) - mean(high, p + 8, p + 16)
        attack.highs = largest(high, p, p + 5) - mean(full, p + 2, p + 7)

        let n = Self.bandCount
        var growth = [Double](repeating: 0, count: n)
        var dip = 0.0
        for b in 0..<n {
            func band(_ t: Int) -> Double { bands[t * n + b] }
            func average(_ from: Int, _ to: Int) -> Double {
                let a = max(0, from), e = min(count, to)
                var sum = 0.0
                for t in a..<e { sum += band(t) }
                return sum / Double(e - a)
            }
            let before = p > 3 ? average(p - 9, p - 3) : Self.silence
            var peak = -Double.infinity
            for t in p..<min(count, p + 4) { peak = max(peak, band(t)) }
            let after = p + 4 < count ? average(p + 4, p + 9) : before
            var low = Double.infinity
            for t in max(0, p - 4)..<min(count, p + 2) { low = min(low, band(t)) }
            growth[b] = peak - before
            dip += min(before, after) - low
        }
        attack.quietest = growth.sorted().prefix(n / 3).reduce(0, +) / Double(n / 3)
        attack.bandDip = dip / Double(n)
        return attack
    }

    /// Loudness of a pitch's first six harmonics in one frame, in dB.
    func harmonics(of midi: Int, at frame: Int) -> Double {
        let spectrum = fineSpectrum(min(max(frame, 0), count - 1))
        let fundamental = 440 * pow(2, Double(midi - 69) / 12)
        var energy = 0.0
        for h in 1...6 {
            let bin = Int((fundamental * Double(h) * Double(Self.fineSize) / sampleRate + 0.5).rounded(.down))
            guard bin + 1 < spectrum.count else { break }
            let peak = Double(max(spectrum[max(0, bin - 1)], spectrum[bin], spectrum[bin + 1]))
            energy += peak * peak
        }
        return 10 * log10(energy / (reference * reference) + 1e-8)
    }

    private func fineSpectrum(_ frame: Int) -> [Float] {
        if let known = fineSpectra[frame] { return known }
        // Neighbouring notes ask about the same frames, notes far apart don't.
        if fineSpectra.count > 400 { fineSpectra.removeAll(keepingCapacity: true) }
        let size = Self.fineSize, window = Self.fineWindowSize
        var real = [Double](repeating: 0, count: size), imag = real
        let first = frame * Self.hop - window / 2
        for i in 0..<window where first + i >= 0 && first + i < samples.count {
            real[i] = Double(samples[first + i]) * fineWindow[i]
        }
        fineFFT.transform(real: &real, imag: &imag)
        let gain = 2 / (Double(window) / 2)
        let spectrum = (0...(size / 2)).map { Float((real[$0] * real[$0] + imag[$0] * imag[$0]).squareRoot() * gain) }
        fineSpectra[frame] = spectrum
        return spectrum
    }

    // MARK: - Small helpers

    func mean(_ values: [Double], _ from: Int, _ to: Int) -> Double {
        let a = max(0, from), b = min(count, to)
        guard a < b else { return Self.silence }
        var sum = 0.0
        for t in a..<b { sum += values[t] }
        return sum / Double(b - a)
    }

    private func largest(_ values: [Double], _ from: Int, _ to: Int) -> Double {
        let a = max(0, from), b = min(count, to)
        return a < b ? values[a..<b].max()! : Self.silence
    }

    private func smallest(_ values: [Double], _ from: Int, _ to: Int) -> Double {
        let a = max(0, from), b = min(count, to)
        return a < b ? values[a..<b].min()! : Self.silence
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted(), middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }
}
