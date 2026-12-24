import Foundation

/// Finds a song's beats and bars from what the beat model hears.
///
/// The model (Beat This!, see MusicModels/README.md) looks at fifteen seconds of spectrogram at a
/// time and says, 50 times a second, how much this sounds like a beat and like the start of a bar.
/// That is made into one steady pulse, and into bars that make sense together.
enum BeatReader {
    static let frameRate = 50.0
    static let sampleRate = 22_050.0
    static let hop = 441
    static let windowSize = 1024
    static let bands = 128
    /// Frames the model reads at once, and how many at both ends don't count. It was trained on twice
    /// as many; this many give the same answers with a third of the memory.
    static let chunk = 750
    static let border = 6

    /// Runs the model on `frames` × 128 values, frame by frame. `beats` and `bars` receive one value
    /// per frame: above 0 means more likely than not.
    typealias Runner = (_ input: UnsafeBufferPointer<Float>, _ frames: Int,
                        _ beats: UnsafeMutableBufferPointer<Float>, _ bars: UnsafeMutableBufferPointer<Float>) throws -> Void

    struct Answers: Sendable {
        var beats: [Float]
        var bars: [Float]
    }

    // MARK: - Asking the model

    /// The spectrogram the model was trained on: 128 mel bands from 30 Hz to 11 kHz, 50 frames a second.
    static func spectrogram(_ samples: [Float]) -> [Float] {
        guard samples.count > windowSize else { return [] }
        let frames = samples.count / hop + 1, half = windowSize / 2
        let filters = melFilters()
        let window = SoundPicture.hann(windowSize)
        let gain = 1 / Double(windowSize).squareRoot()
        let fft = FFT(size: windowSize)
        var result = [Float](repeating: 0, count: frames * bands)
        var real = [Double](repeating: 0, count: windowSize), imag = real
        var magnitudes = [Double](repeating: 0, count: half + 1)
        let last = samples.count - 1
        func sample(_ index: Int) -> Double {
            // Beyond the ends the sound is mirrored, as in training.
            Double(samples[index < 0 ? min(last, -index) : index > last ? max(0, 2 * last - index) : index])
        }
        for first in stride(from: 0, to: frames, by: 2) {
            // Two frames go through one transform.
            for i in 0..<windowSize {
                let place = first * hop - half + i
                real[i] = sample(place) * window[i]
                imag[i] = first + 1 < frames ? sample(place + hop) * window[i] : 0
            }
            fft.transform(real: &real, imag: &imag)
            for part in 0..<2 where first + part < frames {
                for k in 0...half {
                    let mirror = (windowSize - k) % windowSize
                    let re = part == 0 ? real[k] + real[mirror] : imag[k] + imag[mirror]
                    let im = part == 0 ? imag[k] - imag[mirror] : real[mirror] - real[k]
                    magnitudes[k] = (re * re + im * im).squareRoot() / 2 * gain
                }
                let row = (first + part) * bands
                for (b, filter) in filters.enumerated() {
                    var sum = 0.0
                    for (k, weight) in zip(filter.range, filter.weights) { sum += magnitudes[k] * weight }
                    result[row + b] = Float(log1p(1000 * sum))
                }
            }
        }
        return result
    }

    private static func melFilters() -> [OnsetEnvelope.MelFilter] {
        let bins = windowSize / 2 + 1
        let low = OnsetEnvelope.hzToMel(30), high = OnsetEnvelope.hzToMel(11_000)
        let edges = (0..<(bands + 2)).map { OnsetEnvelope.melToHz(low + (high - low) * Double($0) / Double(bands + 1)) }
        return (0..<bands).map { b in
            var weights: [Double] = [], first = 0
            for k in 0..<bins {
                let frequency = Double(k) * sampleRate / Double(windowSize)
                let weight = min((frequency - edges[b]) / (edges[b + 1] - edges[b]),
                                 (edges[b + 2] - frequency) / (edges[b + 2] - edges[b + 1]))
                guard weight > 0 else { continue }
                if weights.isEmpty { first = k }
                weights.append(weight)
            }
            return OnsetEnvelope.MelFilter(range: first..<(first + weights.count), weights: weights)
        }
    }

    /// Asks the model about a whole song (mono, 22,050 Hz), a stretch at a time.
    static func listen(to samples: [Float], run: Runner,
                       progress: (_ done: Int, _ total: Int) -> Void = { _, _ in },
                       isCancelled: () -> Bool = { false }) throws -> Answers {
        let picture = spectrogram(samples), frames = picture.count / bands
        var answers = Answers(beats: [Float](repeating: -1000, count: frames), bars: [Float](repeating: -1000, count: frames))
        guard frames > 0 else { return answers }
        var starts = Array(stride(from: -border, to: frames - border, by: chunk - 2 * border))
        if starts.isEmpty { starts = [-border] }
        // The last part ends with the song, even if it overlaps the one before.
        if frames > chunk - 2 * border { starts[starts.count - 1] = frames - (chunk - border) }

        // Backwards, so that where two parts overlap the earlier one has the last word.
        for (done, start) in starts.reversed().enumerated() {
            if isCancelled() { throw CancellationError() }
            let from = max(start, 0), to = min(start + chunk, frames)
            let before = max(0, -start), after = max(0, min(border, start + chunk - frames))
            var input = [Float](repeating: 0, count: before * bands)
            input += picture[(from * bands)..<(to * bands)]
            input += [Float](repeating: 0, count: after * bands)
            let count = input.count / bands
            var beats = [Float](repeating: 0, count: count), bars = beats
            try input.withUnsafeBufferPointer { source in
                try beats.withUnsafeMutableBufferPointer { beatBuffer in
                    try bars.withUnsafeMutableBufferPointer { barBuffer in try run(source, count, beatBuffer, barBuffer) }
                }
            }
            for k in border..<max(border, count - border) where start + k < frames {
                answers.beats[start + k] = beats[k]
                answers.bars[start + k] = bars[k]
            }
            progress(done + 1, starts.count)
        }
        return answers
    }

    // MARK: - One pulse

    private static func share(_ vote: Float) -> Double { 1 / (1 + exp(-Double(min(30, max(-30, vote))))) }

    /// The moments the model means: the highest frame around, near ties counted once.
    private static func peaks(_ votes: [Float]) -> [Int] {
        votes.indices.filter { frame in
            let before = votes[max(0, frame - 3)..<frame], after = votes[frame..<min(votes.count, frame + 4)]
            return votes[frame] >= after.max()! && (before.max().map { $0 < votes[frame] } ?? true)
        }
    }

    /// The beats as one steady pulse that may drift but never jumps: a Viterbi search over how long
    /// a beat is and where in the beat the song is (after Krebs and Böck). Every beat of the pulse
    /// wants one of the model's within a frame, and a beat the model hears in between speaks against
    /// it. The model's own tempo sets the range to look in, unless `tempo` does. Returns seconds.
    static func steadyBeats(_ votes: [Float], tempo: ClosedRange<Double>? = nil) -> [Double] {
        let count = votes.count, top = peaks(votes)
        let chance = votes.map { min(1 - 1e-4, max(1e-4, share($0))) }
        var tempo = tempo ?? 50...300
        let clear = top.filter { votes[$0] > 0 }
        if tempo == 50...300, clear.count >= 8 {
            let usual = 60 * frameRate / SoundPicture.median(zip(clear.dropFirst(), clear).map { Double($0 - $1) })
            tempo = max(40, usual / 1.6)...max(41, min(330, usual * 1.6))
        }
        let shortest = Int((60 * frameRate / tempo.upperBound).rounded(.down))
        let longest = Int((60 * frameRate / tempo.lowerBound).rounded(.up))
        guard count > longest else { return [] }

        let lengths = Array(shortest...longest), kinds = lengths.count
        // State k at place i of a beat of `lengths[k]` frames is number first[k] + i.
        var first = [Int](repeating: 0, count: kinds)
        for k in 1..<max(1, kinds) { first[k] = first[k - 1] + lengths[k - 1] }
        let states = first[kinds - 1] + lengths[kinds - 1]
        // From one beat to the next the length may change: a frame at a time easily, more hardly.
        var change = [Double](repeating: 0, count: kinds * kinds)
        for from in 0..<kinds {
            var sum = 0.0
            for to in 0..<kinds {
                let drift = Double(abs(to - from)), length = Double(lengths[from])
                let value = drift <= 0.13 * length + 1.01 ? -80 * max(0, drift - 1) / length - (drift > 0 ? 1.5 : 0) : -1e6
                change[from * kinds + to] = value
                sum += exp(value)
            }
            for to in 0..<kinds { change[from * kinds + to] -= log(sum) }
        }
        // On the beat: how likely one is within a frame. Off the beat: that none is meant right here.
        let onBeat = chance.indices.map { log(chance[max(0, $0 - 1)...min(count - 1, $0 + 1)].max()!) + 1.5 }
        var offBeat = [Double](repeating: log(1 - 1e-4), count: count)
        for frame in top { offBeat[frame] = log(1 - chance[frame]) }

        var score = [Double](repeating: 0, count: states), next = score, arriving = [Double](repeating: 0, count: kinds)
        for k in 0..<kinds {
            let octaves = log2(60 * frameRate / Double(lengths[k]) / 105) / 0.9, start = -0.5 * octaves * octaves
            for i in 0..<lengths[k] {
                score[first[k] + i] = start + (i == 0 ? onBeat[0] : i > 1 && i < lengths[k] - 1 ? offBeat[0] : 0)
            }
        }
        var back = [UInt8](repeating: 0, count: count * kinds)
        for t in 1..<max(1, count) {
            for to in 0..<kinds {
                var best = -Double.infinity, link = 0
                for from in 0..<kinds {
                    let value = score[first[from] + lengths[from] - 1] + change[from * kinds + to]
                    if value > best {
                        best = value
                        link = from
                    }
                }
                arriving[to] = best
                back[t * kinds + to] = UInt8(link)
            }
            let off = offBeat[t]
            for k in 0..<kinds {
                let start = first[k], last = start + lengths[k] - 1
                next[start] = arriving[k] + onBeat[t]
                next[start + 1] = score[start]
                for i in (start + 2)..<max(start + 2, last) { next[i] = score[i - 1] + off }
                next[last] = score[last - 1]
            }
            swap(&score, &next)
        }

        let end = StrumShapes.firstLargest(score)
        var kind = first.lastIndex { $0 <= end } ?? 0
        var place = end - first[kind], t = count - 1
        var frames: [Int] = []
        while t - place >= 0 {
            let start = t - place
            frames.append(start)
            if start == 0 { break }
            kind = Int(back[start * kinds + kind])
            place = lengths[kind] - 1
            t = start - 1
        }
        frames.reverse()

        // Leave out what lies before the music starts and after it ends.
        let isHeard = { (frame: Int) in chance[max(0, frame - 3)..<min(count, frame + 4)].max()! > 0.2 }
        guard let from = frames.firstIndex(where: isHeard), let to = frames.lastIndex(where: isHeard) else {
            return frames.map { Double($0) / frameRate }
        }
        return frames[from...to].map { frame in
            // Sit on the nearest peak of the model's answer.
            var peak = max(0, frame - 2)
            for k in peak..<min(count, frame + 3) where chance[k] > chance[peak] { peak = k }
            guard chance[peak] > 0.15, peak > 0, peak < count - 1 else { return Double(frame) / frameRate }
            let left = Double(votes[peak - 1]), middle = Double(votes[peak]), right = Double(votes[peak + 1])
            // Between two frames, but no further: on a slope there is no top to be found.
            let curve = left - 2 * middle + right, between = curve < 0 ? 0.5 * (left - right) / curve : 0
            return (Double(peak) + min(0.5, max(-0.5, between))) / frameRate
        }
    }

    /// Beats and bars that go together.
    struct Outline: Sendable {
        /// Seconds.
        var beats: [Double] = []
        /// Which of the beats start a bar.
        var barStarts: [Int] = []
        /// 8 when the beats are eighth notes, as in 7/8; otherwise 4.
        var beatUnit = 4
    }

    /// The pulse and the bars of a song. `harmony` says how much the chord changes at given moments.
    static func outline(_ answers: Answers, harmony: (_ beats: [Double]) -> [Double]) -> Outline {
        func read(_ beats: [Double]) -> Outline {
            Outline(beats: beats, barStarts: barStarts(beats: beats, votes: answers.bars, harmony: harmony(beats)))
        }
        var result = read(steadyBeats(answers.beats))
        let bars = zip(result.barStarts.dropFirst(), result.barStarts).map { $0 - $1 }
        guard bars.count >= 2 else { return result }
        let tempo = 60 / SoundPicture.median(zip(result.beats.dropFirst(), result.beats).map { $0 - $1 })
        func share(_ lengths: Int...) -> Double { Double(bars.filter(lengths.contains).count) / Double(bars.count) }

        if (tempo >= 110 && share(6) >= 0.5 && share(3, 6) >= 0.6) || (tempo >= 190 && share(3) >= 0.6) {
            // Eighth notes in groups of three: the pulse is the group.
            let slower = steadyBeats(answers.beats, tempo: (tempo / 3 / 1.25)...(tempo / 3 * 1.25))
            if slower.count > 3 { return read(slower) }
        }
        if (tempo >= 170 && share(7) >= 0.5) || (tempo >= 200 && share(5) >= 0.5) { result.beatUnit = 8 }
        return result
    }

    // MARK: - Bars

    /// How surprising a bar of so many beats is: at the start of the song, and with every bar.
    private static let barLengths: [(beats: Int, surprise: Double, cost: Double)] = [
        (2, -3, -2.6), (3, -1.2, -0.3), (4, 0, 0), (5, -4.5, -1.1), (6, -3.5, -0.85), (7, -5, -1.2)
    ]

    /// Which beats start a bar. Bars have 2 to 7 beats, and their length only changes for good reason.
    /// `harmony` says for every beat how much the chord changes there, 0...1.
    static func barStarts(beats: [Double], votes: [Float], harmony: [Double]) -> [Int] {
        guard beats.count >= 2, harmony.count == beats.count else { return beats.isEmpty ? [] : [0] }
        var yes: [Double] = [], no: [Double] = []
        for (index, time) in beats.enumerated() {
            let center = Int((time * frameRate + 0.5).rounded(.down))
            let from = max(0, center - 2), to = min(votes.count, center + 3)
            let chance = from < to ? min(0.98, max(0.02, share(votes[from..<to].max()!))) : 0.02
            let vote = min(4, max(-4, log(chance / (1 - chance)) + 2.4 * (harmony[index] - 0.4)))
            let isStart = 1 / (1 + exp(-vote))
            yes.append(log(isStart))
            no.append(log(1 - isStart))
        }

        var states: [(length: Int, place: Int)] = [], first: [Int] = []
        for length in barLengths.indices {
            first.append(states.count)
            for place in 0..<barLengths[length].beats { states.append((length, place)) }
        }
        let ends = barLengths.indices.map { first[$0] + barLengths[$0].beats - 1 }
        var score = states.map { barLengths[$0.length].surprise * 0.3 + ($0.place == 0 ? yes[0] : no[0]) }
        var back: [[Int]] = []
        for k in 1..<beats.count {
            var bestEnd = ends[0]
            for end in ends where score[end] > score[bestEnd] { bestEnd = end }
            var next = score, links = [Int](repeating: 0, count: states.count)
            for (index, state) in states.enumerated() {
                if state.place > 0 {
                    links[index] = index - 1
                    next[index] = score[index - 1] + no[k]
                } else {
                    var from = ends[state.length]
                    var value = score[from]
                    if score[bestEnd] - 11 > value {
                        value = score[bestEnd] - 11
                        from = bestEnd
                    }
                    links[index] = from
                    next[index] = value + barLengths[state.length].cost + yes[k]
                }
            }
            score = next
            back.append(links)
        }
        var state = StrumShapes.firstLargest(score), starts: [Int] = []
        for k in stride(from: beats.count - 1, through: 0, by: -1) {
            if states[state].place == 0 { starts.append(k) }
            if k > 0 { state = back[k - 1][state] }
        }
        return starts.reversed()
    }
}
