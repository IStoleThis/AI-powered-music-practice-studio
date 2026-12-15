import Foundation

/// The guitar part as lights on the neck: which string and fret sounds when. Strings and frets
/// are the ones the tab shows, but the times are the ones really played rather than the
/// written rhythm, so the neck moves with the recording.
struct FretboardTimeline: Equatable, Sendable {
    /// Frets shown at once. Higher passages slide the neck along.
    static let visibleFrets = 12

    struct Note: Equatable, Sendable {
        /// 0 = lowest (thickest) string.
        var string: Int
        var fret: Int
        var midi: Int
        /// Seconds into the song.
        var start: Double
        var end: Double
    }

    /// A note or chord: everything struck together.
    struct Step: Equatable, Sendable {
        var start: Double
        /// Lowest string first.
        var notes: [Note]

        /// Chord diagram in short form, lowest string first: "0 2 2 x x x".
        var shape: String {
            (0..<GuitarFingering.standardTuning.count).map { string in
                notes.first { $0.string == string }.map { String($0.fret) } ?? "x"
            }.joined(separator: " ")
        }
    }

    /// The neck slides so that `firstFret` is its top row by `time`.
    private struct Shift: Equatable, Sendable {
        var time: Double
        var firstFret: Int
    }

    private(set) var steps: [Step]
    let chords: ChordTrack
    let key: MusicalKey
    /// Notes per string in order. A string sounds one note at a time, so they never overlap.
    private let strings: [[Note]]
    private let shifts: [Shift]

    /// Shortest time a note stays lit, so very short ones can still be seen.
    private static let minimumLength = 0.12
    private static let slideLength = 0.25

    init(_ transcription: GuitarTranscription) {
        key = transcription.key
        chords = ChordTrack.detect(in: transcription)

        var strings = [[Note]](repeating: [], count: GuitarFingering.standardTuning.count)
        steps = ScoreBuilder.chords(in: transcription).map { chord in
            let notes = zip(chord.notes, chord.positions).map { note, position in
                Note(string: position.string, fret: position.fret, midi: note.midi, start: note.start,
                     end: max(note.end, note.start + Self.minimumLength))
            }.sorted { $0.string < $1.string }
            let start = notes.map(\.start).min() ?? 0
            let fretted = notes.filter { $0.fret > 0 }
            for string in strings.indices {
                guard let ringing = strings[string].last, ringing.end > start else { continue }
                if let next = notes.first(where: { $0.string == string }) {
                    strings[string][strings[string].count - 1].end = min(ringing.end, next.start)
                } else if ringing.fret > 0, !fretted.isEmpty,
                          GuitarFingering.span((fretted + [ringing]).map { .init(string: $0.string, fret: $0.fret) })
                            > GuitarFingering.maximumSpan {
                    // The hand had to let go of this note to reach the new ones.
                    strings[string][strings[string].count - 1].end = start
                }
            }
            for note in notes { strings[note.string].append(note) }
            return Step(start: start, notes: notes)
        }
        self.strings = strings
        shifts = Self.shifts(for: steps)
    }

    // MARK: - Reading

    /// The note or chord struck last at `time`, or nil before the first one.
    func stepIndex(at time: Double) -> Int? {
        Self.lastIndex(in: steps, at: time, start: \.start)
    }

    /// Notes sounding at `time`, at most one per string, lowest string first. `fade` adds the
    /// ones that stopped less than that many seconds ago.
    func notes(at time: Double, fade: Double = 0) -> [Note] {
        strings.compactMap { notes in
            guard let index = Self.lastIndex(in: notes, at: time, start: \.start),
                  time < notes[index].end + fade else { return nil }
            return notes[index]
        }
    }

    /// Fret in the top row of the neck. Between two whole numbers while the neck slides, which
    /// it finishes just before the first note that needs the new place.
    func firstFret(at time: Double) -> Double {
        guard let index = Self.lastIndex(in: shifts, at: time + Self.slideLength, start: \.time) else { return 1 }
        let target = Double(shifts[index].firstFret)
        guard index > 0 else { return target }
        let progress = min(1, max(0, 1 - (shifts[index].time - time) / Self.slideLength))
        let origin = Double(shifts[index - 1].firstFret)
        return origin + (target - origin) * progress * progress * (3 - 2 * progress)
    }

    private static func lastIndex<Element>(in items: [Element], at time: Double,
                                           start: (Element) -> Double) -> Int? {
        var low = 0, high = items.count
        while low < high {
            let middle = (low + high) / 2
            if start(items[middle]) <= time { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? low - 1 : nil
    }

    // MARK: - Where the hand is

    /// Keeps the neck still unless a passage really moves away: a note or two out of view costs
    /// less than sliding there and back (they are shown at the edge instead).
    private static func shifts(for steps: [Step]) -> [Shift] {
        guard !steps.isEmpty else { return [] }
        let places = Array(1...(GuitarFingering.maximumFret - visibleFrets + 1))
        func cost(of step: Int, at place: Int) -> Double {
            let next = step + 1 < steps.count ? steps[step + 1].start : steps[step].start + 1
            // A note held for longer matters more than one that flashes by.
            let weight = min(8, max(1, (next - steps[step].start) / 0.25))
            let hidden = steps[step].notes.filter { $0.fret > 0 && !(place..<place + visibleFrets).contains($0.fret) }
            return Double(hidden.count) * weight + (place == 1 ? 0 : 0.02)
        }
        var total = places.map { cost(of: 0, at: $0) }
        var back = [[Int]](repeating: [], count: steps.count)
        for step in 1..<steps.count where steps.count > 1 {
            var links = [Int](repeating: 0, count: places.count)
            var updated = [Double](repeating: 0, count: places.count)
            for index in places.indices {
                var best = total[index], from = index
                for other in places.indices where other != index {
                    let moved = total[other] + 4 + 0.1 * Double(abs(places[other] - places[index]))
                    if moved < best { best = moved; from = other }
                }
                links[index] = from
                updated[index] = best + cost(of: step, at: places[index])
            }
            total = updated
            back[step] = links
        }
        var index = total.indices.min { total[$0] < total[$1] }!
        var path = [Int](repeating: 1, count: steps.count)
        for step in stride(from: steps.count - 1, through: 0, by: -1) {
            path[step] = places[index]
            if step > 0 { index = back[step][index] }
        }
        var result: [Shift] = []
        for (step, place) in path.enumerated() where result.last?.firstFret != place {
            result.append(Shift(time: steps[step].start, firstFret: place))
        }
        return result
    }
}
