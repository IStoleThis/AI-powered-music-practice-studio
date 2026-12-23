import Foundation

/// Names the chords of a song from what the chord model hears.
///
/// The model (ChordNet, see MusicModels/README.md) reads a spectrogram with two bins for every
/// semitone, ten seconds at a time, and says 11 times a second which of 170 chords it hears.
enum ChordReader {
    static let sampleRate = 22_050.0
    static let hop = 2048
    static let bins = 144
    static let binsPerOctave = 24
    static let lowestFrequency = 32.70319566257483       // C1
    /// Frames the model reads at once.
    static let chunk = 108
    /// Fourteen kinds of chord on every root, then "unclear" and "no chord".
    static let classCount = 170
    static let secondsPerFrame = Double(hop) / sampleRate

    /// The order the model lists the kinds of chord in.
    static let qualities: [SongChord.Quality] = [
        .minor, .major, .diminished, .augmented, .minorSixth, .sixth, .minorSeventh, .minorMajorSeventh,
        .majorSeventh, .seventh, .diminishedSeventh, .halfDiminished, .suspendedSecond, .suspendedFourth
    ]

    /// Runs the model on 108 × 144 values; `output` receives 108 × 170.
    typealias Runner = (_ input: UnsafeBufferPointer<Float>, _ output: UnsafeMutableBufferPointer<Float>) throws -> Void

    /// The model's votes, frame by frame.
    struct Answers: Sendable {
        var votes: [Float]
        var frameCount: Int { votes.count / ChordReader.classCount }
    }

    // MARK: - Asking the model

    /// Log magnitudes of a constant-Q transform like librosa's: every bin looks at 34.6 periods of its
    /// own note. Low octaves are computed from a thinned-out copy of the song.
    static func spectrogram(_ samples: [Float]) -> [Float] {
        let frames = samples.count / hop + 1
        var result = [Float](repeating: 0, count: frames * bins)
        let ratio = pow(2, 2 / Double(binsPerOctave)), periods = (ratio + 1) / (ratio - 1)
        var signal = samples.map(Double.init), rate = sampleRate, step = hop
        for octave in stride(from: 5, through: 0, by: -1) {
            for b in 0..<binsPerOctave {
                let bin = octave * binsPerOctave + b
                let frequency = lowestFrequency * pow(2, Double(bin) / Double(binsPerOctave))
                let length = periods * rate / frequency
                let from = Int((-length / 2).rounded(.down)), to = Int((length / 2).rounded(.down))
                let count = to - from
                let window = SoundPicture.hann(count), sum = window.reduce(0, +)
                let turn = 2 * Double.pi * frequency / rate
                let cosines = (0..<count).map { window[$0] / sum * cos(turn * Double(from + $0)) }
                let sines = (0..<count).map { window[$0] / sum * sin(turn * Double(from + $0)) }
                let gain = (periods * sampleRate / frequency).squareRoot()
                signal.withUnsafeBufferPointer { signal in
                    for frame in 0..<frames {
                        let start = frame * step + from
                        let a = max(0, -start), e = min(count, signal.count - start)
                        var re = 0.0, im = 0.0
                        if a < e {
                            for i in a..<e {
                                let value = signal[start + i]
                                re += value * cosines[i]
                                im += value * sines[i]
                            }
                        }
                        result[frame * bins + bin] = Float(log((re * re + im * im).squareRoot() * gain + 1e-6))
                    }
                }
            }
            if octave > 0 {
                signal = halved(signal)
                rate /= 2
                step /= 2
            }
        }
        return result
    }

    /// Every other sample, after taking out what would fold back.
    private static func halved(_ signal: [Double]) -> [Double] {
        let taps = 31, middle = 15
        var filter = (0..<taps).map { k -> Double in
            let x = Double(k - middle)
            let sinc = x == 0 ? 0.5 : sin(Double.pi * 0.5 * x) / (Double.pi * x)
            return sinc * (0.54 + 0.46 * cos(2 * Double.pi * x / Double(taps - 1)))
        }
        let sum = filter.reduce(0, +)
        filter = filter.map { $0 / sum }
        return signal.withUnsafeBufferPointer { signal in
            stride(from: 0, to: signal.count, by: 2).map { center in
                var value = 0.0
                for k in 0..<taps {
                    let index = center + middle - k
                    if index >= 0 && index < signal.count { value += signal[index] * filter[k] }
                }
                return value
            }
        }
    }

    /// Asks the model about a whole song (mono, 22,050 Hz). Every moment is heard twice, in two
    /// overlapping stretches, and the votes are averaged.
    static func listen(to samples: [Float], run: Runner,
                       progress: (_ done: Int, _ total: Int) -> Void = { _, _ in },
                       isCancelled: () -> Bool = { false }) throws -> Answers {
        let picture = spectrogram(samples), frames = picture.count / bins
        var votes = [Float](repeating: 0, count: frames * classCount), heard = [Float](repeating: 0, count: frames)
        let starts = Array(stride(from: 0, to: max(1, frames), by: chunk / 2))
        var output = [Float](repeating: 0, count: chunk * classCount)
        for (done, start) in starts.enumerated() {
            if isCancelled() { throw CancellationError() }
            let count = min(chunk, frames - start)
            var input = [Float](repeating: 0, count: chunk * bins)
            input.replaceSubrange(0..<(count * bins), with: picture[(start * bins)..<((start + count) * bins)])
            try input.withUnsafeBufferPointer { source in
                try output.withUnsafeMutableBufferPointer { try run(source, $0) }
            }
            for k in 0..<count {
                for c in 0..<classCount { votes[(start + k) * classCount + c] += output[k * classCount + c] }
                heard[start + k] += 1
            }
            progress(done + 1, starts.count)
        }
        for frame in 0..<frames where heard[frame] > 0 {
            for c in 0..<classCount { votes[frame * classCount + c] /= heard[frame] }
        }
        return Answers(votes: votes)
    }

    // MARK: - Making sense of the answers

    /// The logarithm of how likely every chord is, frame by frame.
    private static func logChances(_ answers: Answers) -> [Double] {
        var result = answers.votes.map(Double.init)
        for frame in 0..<answers.frameCount {
            let row = frame * classCount
            var top = -Double.infinity
            for c in 0..<classCount { top = max(top, result[row + c]) }
            var sum = 0.0
            for c in 0..<classCount { sum += exp(result[row + c] - top) }
            let total = top + log(sum)
            for c in 0..<classCount { result[row + c] -= total }
        }
        return result
    }

    private static func frame(at time: Double) -> Int { Int((time / secondsPerFrame + 0.5).rounded(.down)) }

    /// How much the chord changes at every beat, 0...1.
    static func change(at beats: [Double], _ answers: Answers) -> [Double] {
        let count = answers.frameCount
        guard beats.count >= 2, count > 0 else { return beats.map { _ in 0 } }
        let chances = logChances(answers).map { exp($0) }
        let beat = SoundPicture.median(zip(beats.dropFirst(), beats).map { $0 - $1 })
        func mean(_ from: Double, _ to: Double) -> [Double] {
            let a = min(count - 1, max(0, frame(at: from))), e = min(count, max(a + 1, frame(at: to)))
            var sum = [Double](repeating: 0, count: classCount)
            for t in a..<e { for c in 0..<classCount { sum[c] += chances[t * classCount + c] } }
            return sum
        }
        return beats.map { time in
            let before = mean(time - 1.6 * beat, time - 0.15 * beat), after = mean(time + 0.15 * beat, time + 1.6 * beat)
            var product = 0.0, first = 0.0, second = 0.0
            for c in 0..<classCount {
                product += before[c] * after[c]
                first += before[c] * before[c]
                second += after[c] * after[c]
            }
            return 1 - product / (first * second + 1e-12).squareRoot()
        }
    }

    /// The chords from beat to beat. They change only for good reason, and rather where a bar starts.
    static func chords(beats: [Double], barStarts: [Int], _ answers: Answers) -> [SongChord] {
        let count = answers.frameCount
        guard beats.count >= 2, count > 0 else { return [] }
        let chances = logChances(answers)
        var rows: [[Double]] = []
        for (from, to) in zip(beats, beats.dropFirst()) {
            let a = min(count - 1, max(0, frame(at: from))), e = min(count, max(a + 1, frame(at: to)))
            var row = [Double](repeating: 0, count: classCount)
            for t in a..<e { for c in 0..<classCount { row[c] += chances[t * classCount + c] } }
            rows.append(row.map { $0 / Double(e - a) * 2.2 })
        }
        var place = [Int: (index: Int, length: Int)]()
        for (number, start) in barStarts.enumerated() {
            let end = number + 1 < barStarts.count ? barStarts[number + 1] : start + 4
            for beat in start..<max(start, end) { place[beat] = (beat - start, end - start) }
        }

        var score = rows[0], back: [[Int]] = []
        for k in 1..<max(1, rows.count) {
            let (index, length) = place[k] ?? (1, 4)
            let cost = 5.5 * (index == 0 ? 1 : index * 2 == length ? 1.5 : 2.1)
            let best = StrumShapes.firstLargest(score), moving = score[best] - cost
            var links = [Int](repeating: 0, count: classCount)
            for c in 0..<classCount {
                links[c] = score[c] >= moving ? c : best
                score[c] = max(score[c], moving) + rows[k][c]
            }
            back.append(links)
        }
        var state = StrumShapes.firstLargest(score), path = [state]
        for links in back.reversed() {
            state = links[state]
            path.append(state)
        }
        path.reverse()

        var chords: [SongChord] = []
        var start = 0
        for k in 1...path.count where k == path.count || path[k] != path[start] {
            let kind = path[start]
            if kind < 12 * qualities.count {
                chords.append(SongChord(start: beats[start], end: beats[k], root: kind / qualities.count,
                                        quality: qualities[kind % qualities.count]))
            }
            start = k
        }
        return chords
    }
}
