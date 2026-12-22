import Foundation

/// The written guitar notes of a score in playing order. Looks up what to play at any moment of
/// the song, and when that next changes, without going through all the notes.
struct NoteTimeline: Equatable, Sendable {
    struct Note: Equatable, Sendable {
        var midi: Int
        /// 1 = lowest string, as in `ScoreDocument`.
        var string: Int
        var fret: Int
        /// Fretting finger (1 index ... 4 little), when the music says.
        var finger: Int?
        /// How it is played, as in `ScoreDocument`.
        var technique: [String]? = nil
        /// Seconds into the song.
        var start: Double
        var end: Double
    }

    /// Sorted by start.
    let notes: [Note]
    /// For each note, the latest end among it and every note before it. Looking back from the
    /// current position can stop as soon as nothing earlier is still sounding.
    private let latestEnd: [Double]

    init(notes: [Note]) {
        // By position too, so notes that start together keep the order of the score.
        let sorted = notes.enumerated()
            .sorted { $0.element.start != $1.element.start ? $0.element.start < $1.element.start : $0.offset < $1.offset }
            .map(\.element)
        self.notes = sorted
        var latest = -Double.infinity
        latestEnd = sorted.map { note in
            latest = max(latest, note.end)
            return latest
        }
    }

    /// The notes of a score. Notes last until the next beat, and tied notes carry on across beats
    /// and bar lines as one long note.
    init(_ document: ScoreDocument?) {
        var events: [Note] = []
        for bar in document?.bars ?? [] {
            let beats = bar.beats.sorted { $0.time < $1.time }
            for (index, beat) in beats.enumerated() where !beat.rest {
                let beatEnd = index + 1 < beats.count ? beats[index + 1].time : bar.end
                guard beatEnd > beat.time else { continue }
                for note in beat.notes {
                    if note.tied, let previous = events.lastIndex(where: {
                        $0.midi == note.midi && $0.string == note.string && $0.fret == note.fret && $0.end >= beat.time - 0.08
                    }) {
                        events[previous].end = max(events[previous].end, beatEnd)
                    } else {
                        events.append(Note(midi: note.midi, string: note.string, fret: note.fret, finger: note.finger,
                                           technique: note.technique, start: beat.time, end: beatEnd))
                    }
                }
            }
        }
        self.init(notes: events)
    }

    /// The notes to hold down at `time`, in the order they start.
    func sounding(at time: Double) -> [Note] {
        var found: [Note] = []
        var index = firstIndex(startingAfter: time) - 1
        while index >= 0, latestEnd[index] > time {
            if notes[index].end > time { found.append(notes[index]) }
            index -= 1
        }
        return found.reversed()
    }

    /// The first note that starts after `time`.
    func next(after time: Double) -> Note? {
        let index = firstIndex(startingAfter: time)
        return index < notes.count ? notes[index] : nil
    }

    /// The next note to get ready for at `time` and the seconds until it starts. While part of the
    /// song repeats, the first note of that part comes after its last.
    func upcoming(at time: Double, repeating span: RepeatSpan? = nil) -> (note: Note, wait: Double)? {
        let next = self.next(after: time)
        if let span, span.turnsBack(from: time), next.map({ $0.start >= span.end }) ?? true {
            // A note right on the first beat counts as well.
            let first = firstIndex(startingAfter: span.start - 0.001)
            guard first < notes.count, notes[first].start < span.end else { return nil }
            return (notes[first], max(0, span.end - time) + max(0, notes[first].start - span.start))
        }
        return next.map { ($0, $0.start - time) }
    }

    /// The next moment a note starts or stops after `time`, or nil when nothing more happens.
    func nextChange(after time: Double) -> Double? {
        let start = next(after: time)?.start
        let end = sounding(at: time).map(\.end).min()
        guard let start, let end else { return start ?? end }
        return min(start, end)
    }

    private func firstIndex(startingAfter time: Double) -> Int {
        var low = 0, high = notes.count
        while low < high {
            let middle = (low + high) / 2
            if notes[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
