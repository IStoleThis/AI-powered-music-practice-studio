import Foundation

/// The model's fine picture of pitch: every frame says, in steps of a third of a semitone, where
/// something sounds. Following the ridge of one note through it shows what the finger does: a bend
/// glides, a hammer-on jumps, vibrato swings.
struct PitchPicture {
    /// Frame by frame, `binCount` values each.
    let values: [Float]
    let frameCount: Int
    static let binCount = BasicPitch.contourBinCount

    /// The bin where a pitch shows up: the picture sits a third of a semitone high.
    static func bin(of midi: Int) -> Double { Double((midi - BasicPitch.lowestMIDI) * 3 + 1) }
    static func pitch(at bin: Double) -> Double { (bin - 1) / 3 + Double(BasicPitch.lowestMIDI) }

    struct Peak {
        /// Place between the bins.
        var bin: Double
        var strength: Double
    }

    /// The local maxima of one frame between two bins.
    func peaks(frame: Int, from low: Int, to high: Int, threshold: Float) -> [Peak] {
        var found: [Peak] = []
        let first = max(1, low), last = min(Self.binCount - 2, high)
        guard first <= last else { return found }
        let row = frame * Self.binCount
        for k in first...last {
            let value = values[row + k]
            guard value >= threshold, value >= values[row + k - 1], value > values[row + k + 1] else { continue }
            let left = Double(values[row + k - 1]), right = Double(values[row + k + 1]), top = Double(value)
            let curve = left - 2 * top + right
            found.append(Peak(bin: Double(k) + (curve < 0 ? 0.5 * (left - right) / curve : 0), strength: top))
        }
        return found
    }

    /// The first peak with the highest score.
    private func best(_ peaks: [Peak], _ score: (Peak) -> Double) -> Peak? {
        var winner: Peak?, top = -Double.infinity
        for peak in peaks {
            let value = score(peak)
            if value > top {
                winner = peak
                top = value
            }
        }
        return winner
    }

    /// The strongest value next to a pitch in one frame.
    func strength(of midi: Int, frame: Int) -> Double {
        let center = Int(Self.bin(of: midi)), row = frame * Self.binCount
        let low = max(0, center - 1), high = min(Self.binCount - 1, center + 1)
        return low <= high ? Double(values[(row + low)...(row + high)].max()!) : 0
    }

    // MARK: - Following a note

    /// The pitch of a note from a frame on, frame by frame. NaN where it can't be heard.
    func follow(from start: Int, midi: Int, until end: Int) -> [Double] {
        let center = Self.bin(of: midi), step = 3.4
        var place: Double?, path: [Double] = [], missing = 0
        var frame = start
        while frame < end && frame < frameCount {
            if let now = place {
                let near = peaks(frame: frame, from: Int(now - step - 1), to: Int(now + step + 1), threshold: 0.12)
                    .filter { abs($0.bin - now) <= step + 0.5 * Double(missing) }
                if let next = best(near, { $0.strength * exp(-pow(($0.bin - now) / 2.6, 2)) }) {
                    place = next.bin
                    path.append(Self.pitch(at: next.bin))
                    missing = 0
                } else {
                    path.append(.nan)
                    missing += 1
                    if missing > 4 { break }
                }
            } else {
                let near = peaks(frame: frame, from: Int(center - 4), to: Int(center + 4), threshold: 0.12)
                if let first = best(near, { $0.strength - 0.05 * abs($0.bin - center) }) {
                    place = first.bin
                    path.append(Self.pitch(at: first.bin))
                } else {
                    path.append(.nan)
                    missing += 1
                    if missing > 8 { break }
                }
            }
            frame += 1
        }
        while let last = path.last, last.isNaN { path.removeLast() }
        return path
    }

    /// The pitch that leads up to a frame, read backwards from there but returned in order of time.
    /// `step` is how far it may move from one frame to the next, in bins.
    func leading(to start: Int, midi: Int, notBefore earliest: Int, step: Double = 1.7) -> [Double] {
        let center = Self.bin(of: midi)
        var frame = min(start, frameCount - 1)
        guard frame >= 0 else { return [] }
        let first = peaks(frame: frame, from: Int(center - 3), to: Int(center + 3), threshold: 0.16)
        guard var place = best(first, { $0.strength - 0.05 * abs($0.bin - center) })?.bin else { return [] }
        var path: [Double] = [], missing = 0
        frame -= 1
        while frame >= earliest && frame >= 0 {
            let now = place
            let near = peaks(frame: frame, from: Int(now - step - 1), to: Int(now + step + 1), threshold: 0.16)
                .filter { abs($0.bin - now) <= step + 0.4 * Double(missing) }
            if let next = best(near, { $0.strength * exp(-pow(($0.bin - now) / 2, 2)) }) {
                place = next.bin
                path.append(Self.pitch(at: place))
                missing = 0
            } else {
                path.append(.nan)
                missing += 1
                if missing > 2 { break }
            }
            frame -= 1
        }
        while let last = path.last, last.isNaN { path.removeLast() }
        return path.reversed()
    }

    /// How a note comes in: a smooth glide, or a quick bend right at its start.
    func entry(to start: Int, midi: Int, notBefore earliest: Int) -> [Double] {
        let smooth = leading(to: start + 1, midi: midi, notBefore: earliest)
        let quick = leading(to: start + 1, midi: midi, notBefore: max(earliest, start - 12), step: 3.3)
        let heard = quick.filter { !$0.isNaN }
        guard (3...10).contains(quick.count), quick.count > smooth.count, start + 1 - quick.count > max(0, earliest),
              heard.count >= 3 else { return smooth }
        let way = heard[heard.count - 1] - heard[0], direction = way > 0 ? 1.0 : way < 0 ? -1.0 : 0
        let isOneWay = zip(heard.dropFirst(), heard).allSatisfy { ($0 - $1) * direction >= -0.01 }
        return isOneWay ? quick : smooth
    }

    // MARK: - From one note to the next

    /// The way the pitch goes from one note to another around a frame.
    struct Passage {
        /// Frames spent between the two.
        var between = 0
        /// Frames from the old pitch to the new one; 13 when it never gets across.
        var crossing = 13
        /// The largest single step, as a share of the way.
        var jump = 1.0
    }

    func passage(around frame: Int, from old: Int, to new: Int) -> Passage {
        let distance = Double(new - old)
        let low = Int(Self.bin(of: min(old, new)) - 2), high = Int(Self.bin(of: max(old, new)) + 2)
        // 0 is the old note, 1 the new one.
        let way = ((frame - 10)...(frame + 10)).map { t -> Double? in
            guard t >= 0, t < frameCount else { return nil }
            let found = peaks(frame: t, from: low, to: high, threshold: 0.10)
            return best(found, { $0.strength }).map { (Self.pitch(at: $0.bin) - Double(old)) / distance }
        }
        var passage = Passage()
        passage.between = way.reduce(0) { $0 + ($1.map { $0 > 0.22 && $0 < 0.78 } == true ? 1 : 0) }
        var crossing: (from: Int, to: Int)?, lastOld: Int?
        for (j, place) in way.enumerated() {
            guard let place else { continue }
            if place >= 0.78, let from = lastOld, crossing.map({ abs(j - 11) < abs($0.to - 11) }) ?? true {
                crossing = (from, j)
            }
            if place <= 0.22 { lastOld = j }
        }
        if let crossing {
            passage.crossing = min(12, crossing.to - crossing.from)
            let steps = way[crossing.from...crossing.to].compactMap { $0 }
            passage.jump = zip(steps.dropFirst(), steps).map { abs($0 - $1) }.max() ?? 1
        }
        return passage
    }
}

/// What the pitch does inside one note.
struct PitchGesture: Equatable, Sendable {
    /// How far the string is bent, in semitones; 0 for no bend.
    var bend = 0
    /// The bend comes back down.
    var isReleased = false
    /// The string is already bent when it is struck (always released here: otherwise nobody can tell).
    var preBend = 0
    var hasVibrato = false

    /// Reads a pitch path (see `PitchPicture.follow`). Also returns the pitch that is fretted, which
    /// isn't the one that sounds when the string is bent from the start.
    static func read(_ path: [Double], midi: Int) -> (gesture: PitchGesture, fretted: Int) {
        var gesture = PitchGesture()
        guard path.count >= 5, path.lazy.filter({ !$0.isNaN }).count >= 2 else { return (gesture, midi) }
        let pitch = smoothed(path), n = pitch.count
        func rounded(_ value: Double) -> Int { Int((value + 0.5).rounded(.down)) }

        // Vibrato: at least four swings back and forth, of a like size.
        let turns = turningPoints(pitch)
        var run: [Swing] = [], longest: [Swing] = []
        for (a, b) in zip(turns, turns.dropFirst()) {
            let swing = Swing(from: a, to: b, size: pitch[b] - pitch[a])
            let isSwing = (3...39).contains(b - a) && abs(swing.size) <= 2.6
            var goesOn = run.isEmpty
            if let last = run.last {
                let usual = SoundPicture.median(run.map { abs($0.size) })
                goesOn = abs(swing.size) >= 0.3 * usual && abs(swing.size) <= 3.2 * usual && swing.size * last.size < 0
            }
            if isSwing && goesOn { run.append(swing) } else { run = isSwing ? [swing] : [] }
            if run.count > longest.count { longest = run }
        }
        let start = SoundPicture.median(Array(pitch.prefix(4)))
        if longest.count >= 4 {
            gesture.hasVibrato = true
            let top = SoundPicture.median(longest.map { max(pitch[$0.from], pitch[$0.to]) })
            let bottom = SoundPicture.median(longest.map { min(pitch[$0.from], pitch[$0.to]) })
            // It swings well above where the note began: the string was bent first.
            if bottom - start >= 0.45 && top - start >= 0.8 {
                gesture.bend = min(4, rounded(top - start))
                return (gesture, rounded(start))
            }
            return (gesture, midi)
        }

        // Stretches where the pitch stays put for at least three frames.
        var levels: [(from: Int, to: Int, pitch: Double)] = []
        var i = 0
        while i < n {
            var j = i + 1, sum = pitch[i]
            while j < n && abs(pitch[j] - sum / Double(j - i)) < 0.22 {
                sum += pitch[j]
                j += 1
            }
            if j - i >= 3 { levels.append((i, j, SoundPicture.median(Array(pitch[i..<j])))) }
            i = j
        }
        guard let firstLevel = levels.first, let lastLevel = levels.last else { return (gesture, midi) }

        /// Largest single step between two frames as a share of the way, and how long it takes.
        func glide(_ from: Int, _ to: Int) -> (step: Double, frames: Int) {
            let a = max(0, from), b = min(n - 1, to)
            guard a < b else { return (1, b - a) }
            let way = abs(pitch[b] - pitch[a])
            var largest = 0.0
            for k in a..<b { largest = max(largest, abs(pitch[k + 1] - pitch[k])) }
            return (way > 0 ? largest / way : 1, b - a)
        }

        let bottom = min(start, firstLevel.pitch)
        var highest = firstLevel
        for level in levels where level.pitch > highest.pitch { highest = level }
        let up = highest.pitch - bottom
        if up >= 0.62 && highest.from > 0 {
            let leaves = (pitch.firstIndex { $0 > bottom + 0.12 } ?? 0) - 1
            let way = glide(leaves, highest.from + 1)
            if way.frames >= 3 && way.step <= 0.6 {
                gesture.bend = min(4, max(1, rounded(up)))
                let after = pitch[min(n, highest.to)...]
                gesture.isReleased = after.count >= 3 && SoundPicture.median(Array(after.suffix(3))) < highest.pitch - 0.6 * up
                return (gesture, rounded(bottom))
            }
        }

        let top = max(start, firstLevel.pitch), down = top - lastLevel.pitch
        if down >= 0.65 && down <= 3.4 && lastLevel.from > 0 {
            let leaves = max(0, (pitch.firstIndex { $0 < top - 0.12 } ?? 0) - 1)
            let way = glide(leaves, lastLevel.from + 1)
            if way.frames >= 4 && way.step <= 0.6 {
                gesture.preBend = max(1, rounded(down))
                gesture.isReleased = true
                return (gesture, rounded(lastLevel.pitch))
            }
        }
        return (gesture, midi)
    }

    private struct Swing {
        var from: Int
        var to: Int
        var size: Double
    }

    /// Fills holes and takes out single jumps.
    static func smoothed(_ path: [Double]) -> [Double] {
        let known = path.indices.filter { !path[$0].isNaN }
        guard let first = known.first, let last = known.last, known.count >= 2 else { return path }
        var filled = path
        for i in 0..<first { filled[i] = path[first] }
        for i in last..<path.count { filled[i] = path[last] }
        for (a, b) in zip(known, known.dropFirst()) where b - a > 1 {
            for i in (a + 1)..<b { filled[i] = path[a] + (path[b] - path[a]) * Double(i - a) / Double(b - a) }
        }
        var result = filled
        for i in 1..<max(1, filled.count - 1) {
            let (a, b, c) = (filled[i - 1], filled[i], filled[i + 1])
            result[i] = max(min(a, b), min(max(a, b), c))
        }
        return result
    }

    /// Where the pitch turns round, first and last frame included. Moves smaller than a sixth of a
    /// semitone don't count.
    static func turningPoints(_ pitch: [Double], smallest: Double = 0.16) -> [Int] {
        guard !pitch.isEmpty else { return [] }
        var turns = [0], low = 0, high = 0, direction = 0
        for i in 1..<max(1, pitch.count) {
            if pitch[i] > pitch[high] { high = i }
            if pitch[i] < pitch[low] { low = i }
            if direction >= 0 && pitch[i] <= pitch[high] - smallest {
                if direction > 0 || high > 0 { turns.append(high) }
                direction = -1
                low = i
                high = i
            } else if direction <= 0 && pitch[i] >= pitch[low] + smallest {
                if direction < 0 || low > 0 { turns.append(low) }
                direction = 1
                low = i
                high = i
            }
        }
        let end = direction > 0 ? high : direction < 0 ? low : pitch.count - 1
        if end > turns[turns.count - 1] { turns.append(end) }
        return turns
    }
}
