import Foundation

/// A chord by its root and type, for example F♯ minor or an E power chord.
struct GuitarChord: Equatable, Hashable, Sendable {
    enum Quality: CaseIterable, Sendable {
        case major, minor, power

        /// Semitones above the root.
        var intervals: [Int] {
            switch self {
            case .major: return [0, 4, 7]
            case .minor: return [0, 3, 7]
            case .power: return [0, 7]
            }
        }
    }

    /// Pitch class of the root, 0 = C ... 11 = B.
    var root: Int
    var quality: Quality

    /// Short name spelled for `key`: "F♯m", "B♭", "E5".
    func symbol(in key: MusicalKey) -> String {
        let name = key.noteName(root)
        switch quality {
        case .major: return name
        case .minor: return name + "m"
        case .power: return name + "5"
        }
    }

    /// Written out: "F♯ minor", "E power chord".
    func title(in key: MusicalKey) -> String {
        let name = key.noteName(root)
        switch quality {
        case .major: return "\(name) major"
        case .minor: return "\(name) minor"
        case .power: return "\(name) power chord"
        }
    }

    static let all: [GuitarChord] = Quality.allCases.flatMap { quality in
        (0..<12).map { GuitarChord(root: $0, quality: quality) }
    }
}

extension MusicalKey {
    /// Name of a pitch as a guitarist would write it in this key: naturals stay natural and the
    /// other notes are sharp or flat, whichever is closer to the key on the circle of fifths.
    func noteName(_ pitch: Int) -> String {
        let pitchClass = ((pitch % 12) + 12) % 12
        // Sharps needed to reach each sharpened note: F♯ 6, C♯ 7, G♯ 8, D♯ 9, A♯ 10.
        let sharps: [Int: (position: Int, sharp: String, flat: String)] = [
            6: (6, "F♯", "G♭"), 1: (7, "C♯", "D♭"), 8: (8, "G♯", "A♭"), 3: (9, "D♯", "E♭"), 10: (10, "A♯", "B♭")
        ]
        if let name = sharps[pitchClass] { return name.position <= fifths + 8 ? name.sharp : name.flat }
        return ["C", "", "D", "", "E", "F", "", "G", "", "A", "", "B"][pitchClass]
    }
}

/// The chords a guitar part outlines, over time. Single strums often miss a string or ring on
/// from the chord before, so each beat is judged by everything that sounds in it, and the chord
/// only changes when the notes clearly moved on (a Viterbi search over major, minor and power
/// chords). Stretches that don't outline a chord, such as a melody or silence, are left out.
struct ChordTrack: Equatable, Sendable {
    struct Span: Equatable, Sendable {
        /// Seconds into the song.
        var start: Double
        var end: Double
        var chord: GuitarChord
    }

    /// In order, without overlaps.
    var spans: [Span]

    func span(at time: Double) -> Span? {
        guard let index = lastIndex(startingBy: time), time < spans[index].end else { return nil }
        return spans[index]
    }

    /// The first chord that starts after `time`.
    func next(after time: Double) -> Span? {
        let index = (lastIndex(startingBy: time) ?? -1) + 1
        return index < spans.count ? spans[index] : nil
    }

    private func lastIndex(startingBy time: Double) -> Int? {
        var low = 0, high = spans.count
        while low < high {
            let middle = (low + high) / 2
            if spans[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? low - 1 : nil
    }

    // MARK: - Detection

    struct Options: Sendable {
        /// Match a beat needs (0...1) before a chord is named at all.
        var threshold = 0.72
        /// Extra match a new chord needs over staying on the current one.
        var changeCost = 0.28
        /// Added when the lowest note is the chord's root.
        var bassBonus = 0.12
        /// Added for chords made only of notes from the key.
        var keyBonus = 0.04
        /// How much a sounding third counts against a power chord, which has none. Guitar chords
        /// double the root and fifth, so the third that makes them major or minor is often quiet.
        var thirdPenalty = 0.35
    }

    static func detect(in transcription: GuitarTranscription, options: Options = Options()) -> ChordTrack {
        let notes = transcription.notes.filter { $0.end > $0.start }
        guard let firstStart = notes.map(\.start).min(), let lastEnd = notes.map(\.end).max() else {
            return ChordTrack(spans: [])
        }
        // Judge about one beat at a time, whatever tempo the beat tracker settled on.
        var beats = transcription.beats
        let period = BeatGrid.medianInterval(beats)
        if period > 0.9 { beats = BeatGrid.rescale(beats, multiplier: 2) }
        if period < 0.4 { beats = BeatGrid.rescale(beats, multiplier: 0.5) }
        let grid = BeatGrid(beats: beats, fallbackStart: firstStart)
        let firstBeat = Int(grid.position(of: firstStart).rounded(.down))
        let beatCount = max(1, Int(grid.position(of: lastEnd).rounded(.up)) - firstBeat)
        let edges = (0...beatCount).map { grid.time(at: Double(firstBeat + $0)) }

        // How long and how surely each pitch class sounds in each beat, and the lowest note's share.
        var chroma = [[Double]](repeating: [Double](repeating: 0, count: 12), count: beatCount)
        var bass = [(pitch: Int, weight: Double)?](repeating: nil, count: beatCount)
        for note in notes {
            let from = Int(grid.position(of: note.start).rounded(.down)) - firstBeat
            let to = Int(grid.position(of: note.end).rounded(.down)) - firstBeat
            let first = min(max(0, from), beatCount - 1)
            for beat in first...min(beatCount - 1, max(first, to)) {
                let length = edges[beat + 1] - edges[beat]
                let overlap = min(note.end, edges[beat + 1]) - max(note.start, edges[beat])
                guard length > 0, overlap > 0 else { continue }
                let weight = overlap / length * max(0.05, note.amplitude)
                chroma[beat][((note.midi % 12) + 12) % 12] += weight
                if weight > 0.08, note.midi < (bass[beat]?.pitch ?? .max) { bass[beat] = (note.midi, weight) }
            }
        }

        // State 0 is "no chord"; the rest are the chords.
        let chords = GuitarChord.all
        let scale = Set([0, 2, 4, 5, 7, 9, 11].map { (($0 + transcription.key.fifths * 7) % 12 + 12) % 12 })
        let members = chords.map { chord in chord.quality.intervals.map { (chord.root + $0) % 12 } }
        func match(_ beat: Int) -> [Double] {
            let energy = chroma[beat].reduce(0) { $0 + $1 * $1 }.squareRoot()
            guard energy > 0.02 else { return [options.threshold + 0.1] + chords.map { _ in 0 } }
            return [options.threshold] + chords.indices.map { index in
                let tones = members[index]
                let root = chords[index].root
                var value = tones.reduce(0) { $0 + chroma[beat][$1] } / (energy * Double(tones.count).squareRoot())
                if chords[index].quality == .power {
                    value -= options.thirdPenalty * max(chroma[beat][(root + 3) % 12], chroma[beat][(root + 4) % 12]) / energy
                }
                if let bass = bass[beat], bass.pitch % 12 == root { value += options.bassBonus }
                if tones.allSatisfy(scale.contains) { value += options.keyBonus }
                return value
            }
        }

        var score = match(0)
        var back: [[Int]] = [Array(score.indices)]
        for beat in 1..<max(1, beatCount) where beat < beatCount {
            let best = score.indices.max { score[$0] < score[$1] }!
            let values = match(beat)
            var links = [Int](repeating: 0, count: values.count)
            var updated = values
            for state in values.indices {
                let stay = score[state]
                let change = score[best] - options.changeCost
                links[state] = stay >= change ? state : best
                updated[state] += max(stay, change)
            }
            score = updated
            back.append(links)
        }
        var state = score.indices.max { score[$0] < score[$1] }!
        var path = [Int](repeating: 0, count: beatCount)
        for beat in stride(from: beatCount - 1, through: 0, by: -1) {
            path[beat] = state
            state = back[beat][state]
        }

        var spans: [Span] = []
        for (beat, state) in path.enumerated() where state > 0 {
            let chord = chords[state - 1]
            if let last = spans.last, last.chord == chord, last.end == edges[beat] {
                spans[spans.count - 1].end = edges[beat + 1]
            } else {
                spans.append(Span(start: edges[beat], end: edges[beat + 1], chord: chord))
            }
        }
        return ChordTrack(spans: spans)
    }
}
