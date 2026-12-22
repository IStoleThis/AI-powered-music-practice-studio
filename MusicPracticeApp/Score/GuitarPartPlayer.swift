import Foundation

/// Plays the guitar part written in the score along with the song, with the app's guitar sound.
///
/// Notes go to the synth a little ahead with exact start and stop times on the host clock, so the
/// rhythm stays steady however busy the screen is. Each note keeps the
/// string the tab puts it on, so a new note on a string stops the previous one, chords are
/// strummed low to high, and notes ring for exactly as long as they are written.
@MainActor
final class GuitarPartPlayer: ObservableObject {
    private struct Note {
        let midi: Int
        /// 0 = low E ... 5 = high E.
        let string: Int
        let start: Double
        let end: Double
        let velocity: Float
        /// Position in its chord, lowest string first (0 for single notes).
        let strumOrder: Int
    }

    private var notes: [Note] = []
    private var next = 0
    private var lastTime: Double?
    private var lastRate: Double = 1
    private var isSounding = false
    /// Seconds. A few ticks of the playback clock, so a late one doesn't cost a note.
    private let lookahead = 0.4
    /// Gap between the strings of a strummed chord, in seconds.
    private let strumSpread = 0.009

    /// Reads the notes from the score. Tied notes become one longer note.
    func load(_ document: ScoreDocument?) {
        stop()
        notes = []
        guard let document else { return }
        var events: [(midi: Int, string: Int, start: Double, end: Double, confidence: Double, downbeat: Bool)] = []
        for bar in document.bars {
            let beats = bar.beats.sorted { $0.time < $1.time }
            for (index, beat) in beats.enumerated() where !beat.rest {
                let beatEnd = index + 1 < beats.count ? beats[index + 1].time : bar.end
                guard beatEnd > beat.time else { continue }
                for note in beat.notes {
                    if note.tied, let previous = events.lastIndex(where: {
                        $0.midi == note.midi && $0.string == note.string && $0.end >= beat.time - 0.08
                    }) {
                        events[previous].end = max(events[previous].end, beatEnd)
                    } else {
                        events.append((note.midi, note.string, beat.time, beatEnd, note.confidence, index == 0))
                    }
                }
            }
        }
        events.sort { $0.start == $1.start ? $0.string < $1.string : $0.start < $1.start }
        var order = 0
        for (index, event) in events.enumerated() {
            order = index > 0 && events[index - 1].start == event.start ? order + 1 : 0
            // Surer notes and the first beat of a bar are played a little harder.
            let velocity = 0.62 + 0.2 * Float(min(max(event.confidence, 0), 1)) + (event.downbeat ? 0.06 : 0)
            notes.append(Note(midi: event.midi, string: max(0, event.string - 1), start: event.start,
                              end: event.end, velocity: min(velocity, 0.95), strumOrder: order))
        }
    }

    /// Call on every playback tick. `time` is the song position now, `heardAt` the host-clock
    /// moment that position is heard (nil when paused), and `limit` an optional point not to play
    /// past (the end of a looped bar).
    func update(time: Double, rate: Double, heardAt: TimeInterval?, limit: Double? = nil) {
        guard let heardAt, rate > 0, !notes.isEmpty else {
            stop()
            return
        }
        let carryingOn = isSounding && lastTime.map { time >= $0 - 0.03 && time <= $0 + 0.6 } == true
            && abs(rate - lastRate) < 0.001
        if !carryingOn {
            // Just started, jumped somewhere or changed speed: start again from here.
            if isSounding { NotePlayer.shared.stopAll() }
            next = firstNote(startingAfter: time - 0.02)
            isSounding = true
        }
        var horizon = time + lookahead * rate
        if let limit { horizon = min(horizon, limit) }
        while next < notes.count, notes[next].start < horizon {
            let note = notes[next]
            next += 1
            // A note whose moment has passed is skipped rather than played late.
            guard note.start >= time - 0.05 else { continue }
            let at = heardAt + (note.start - time) / rate + Double(note.strumOrder) * strumSpread
            let length = max(0.05, (note.end - note.start) / rate)
            let velocity = min(0.95, max(0.3, note.velocity + Float.random(in: -0.04...0.04)))
            NotePlayer.shared.pluck(midi: note.midi, string: note.string, velocity: velocity,
                                    at: at, duration: length)
        }
        lastTime = time
        lastRate = rate
    }

    /// Damps whatever is ringing and forgets the playback position.
    func stop() {
        if isSounding { NotePlayer.shared.stopAll() }
        isSounding = false
        lastTime = nil
    }

    private func firstNote(startingAfter time: Double) -> Int {
        var low = 0, high = notes.count
        while low < high {
            let middle = (low + high) / 2
            if notes[middle].start < time { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
