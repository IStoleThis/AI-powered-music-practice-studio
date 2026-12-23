import Foundation

/// Plays a lesson's tab on the app's guitar: turns every note into commands for `GuitarSynth`, with
/// the hammer-ons, slides, bends and mutes the tab asks for.
enum LessonPerformance {
    struct Step: Equatable, Sendable {
        /// Seconds from the start of the lesson's audio.
        var time: Double
        var command: GuitarSynth.Command
    }

    /// One event of one pass through the music, with its time.
    private struct Moment {
        let event: TabEvent
        let start: Double
        let length: Double
        let isBarStart: Bool
        /// Starts a group in odd time. Always false in 4/4, where only the bar line counts.
        let isGroupStart: Bool
        var end: Double { start + length }
    }

    /// Every command, in order of time.
    static func steps(for timeline: LessonTimeline) -> [Step] {
        let moments = self.moments(of: timeline)
        let following = self.following(in: moments)
        let beat = timeline.secondsPerBeat
        let musicEnd = timeline.time(ofBeat: timeline.piece.totalBeats, pass: timeline.repeats - 1)
        var steps: [Step] = []
        var id = 0

        for (index, moment) in moments.enumerated() where !moment.event.isRest {
            let event = moment.event
            var ringsUntil = moment.start + moment.length * 0.96
            let notes: [FrettedNote]
            let spread: Double
            switch event.kind {
            case .picked:
                notes = event.pick == .up ? event.notes.reversed() : event.notes
                spread = 0.004
            case .strumDown, .strumUp:
                // A strummed chord rings until the next thing played, through skipped strums.
                let next = moments[(index + 1)...].first { !$0.event.isRest }?.start
                ringsUntil = min(next.map { $0 + 0.01 } ?? musicEnd, moment.start + 4 * beat)
                let isDown = event.kind == .strumDown
                notes = event.notes.sorted { isDown ? $0.string > $1.string : $0.string < $1.string }
                spread = isDown ? 0.011 : 0.008
            }
            for (order, note) in notes.enumerated() where !note.isTied {
                id += 1
                let string = 6 - note.string
                let start = moment.start + Double(order) * spread
                let velocity = Self.velocity(of: note, order: order, in: moment)

                // Tied notes carry it on; then comes whatever this string does next.
                var last = index
                var end = ringsUntil
                while let next = following[last][string], let held = moments[next].event.notes.first(where: { $0.string == note.string }),
                      held.isTied {
                    end = moments[next].start + moments[next].length * 0.96
                    last = next
                }
                let next = following[last][string].map { moments[$0] }
                let nextNote = next?.event.notes.first { $0.string == note.string }
                if !note.techniques.isDisjoint(with: [.letRing, .harmonic]) {
                    end = max(end, min(next?.start ?? musicEnd, moment.start + 6 * beat))
                }
                if note.techniques.contains(.dead) { end = min(end, start + 0.05) }

                play(note, id: id, at: start, velocity: velocity, held: moments[last].end - moment.start,
                     from: previous(of: index, on: note.string, in: moments), beat: beat, into: &steps)

                // The note a slur or a tap starts from isn't damped in between.
                if let next, let nextNote, !nextNote.techniques.isDisjoint(with: [.legato, .slide, .tap, .hammer]),
                   next.start <= max(end, moments[last].end) + 0.02 { continue }
                steps.append(Step(time: end, command: .release(id: id)))
            }
        }
        // By time; commands for the same moment stay in the order they were written.
        return steps.enumerated()
            .sorted { $0.element.time != $1.element.time ? $0.element.time < $1.element.time : $0.offset < $1.offset }
            .map(\.element)
    }

    // MARK: - One note

    /// The commands that sound one note. Also plays songs (`ScorePerformance`).
    static func play(_ note: FrettedNote, id: Int, at start: Double, velocity: Float, held length: Double,
                             from previous: (note: FrettedNote, start: Double)?, beat: Double, into steps: inout [Step]) {
        let string = 6 - note.string
        let techniques = note.techniques
        func add(_ time: Double, _ command: GuitarSynth.Command) { steps.append(Step(time: time, command: command)) }

        if techniques.contains(.slide), let previous, previous.note.fret != note.fret {
            // Up or down the neck fret by fret, arriving on the beat.
            let frets = abs(note.fret - previous.note.fret)
            let travel = min(0.05 + 0.008 * Double(frets), 0.45 * (start - previous.start))
            for step in 1..<max(frets, 1) {
                let fret = previous.note.fret + (note.fret > previous.note.fret ? step : -step)
                add(start - travel * (1 - Double(step) / Double(frets)),
                    .slur(id: id, midi: note.tuning.open(note.string) + fret, string: string, velocity: 0))
            }
            add(start, .slur(id: id, midi: note.midi, string: string, velocity: 0.3 * velocity / 0.74))
        } else if techniques.contains(.tap) {
            add(start, .slur(id: id, midi: note.midi, string: string, velocity: 0.88 * velocity))
        } else if techniques.contains(.hammer) {
            add(start, .slur(id: id, midi: note.midi, string: string, velocity: 0.75 * velocity))
        } else if techniques.contains(.legato) || techniques.contains(.slide) {
            add(start, .slur(id: id, midi: note.midi, string: string, velocity: 0.6 * velocity))
        } else if techniques.contains(.dead) {
            add(start, .play(id: id, midi: note.midi, string: string, velocity: velocity, touch: .dead))
        } else if techniques.contains(.harmonic) {
            add(start, .play(id: id, midi: note.midi, string: string, velocity: velocity, touch: .harmonic))
        } else if techniques.contains(.palmMute) {
            add(start, .play(id: id, midi: note.midi, string: string, velocity: velocity, touch: .palmMuted))
        } else {
            add(start, .pluck(id: id, midi: note.midi, string: string, velocity: velocity))
        }

        var settled = start + min(0.15, 0.3 * length)
        if let bend = techniques.lazy.compactMap(\.bend).first {
            let lead = bend.startsBent ? 0 : min(0.05, 0.12 * length)
            let rise = bend.startsBent ? 0.001 : min(0.16, 0.3 * length)
            add(start + lead, .bend(string: string, halfSteps: Float(bend.halfSteps), seconds: Float(rise)))
            settled = start + lead + rise
            if bend.comesBack {
                let turn = bend.startsBent ? 0.35 : 0.55
                add(start + turn * length, .bend(string: string, halfSteps: 0, seconds: Float(min(0.16, 0.25 * length))))
                settled = start + (turn + 0.25) * length
            }
        }
        if techniques.contains(.vibrato) {
            add(settled, .vibrato(string: string, halfSteps: 0.45))
        }
    }

    private static func velocity(of note: FrettedNote, order: Int, in moment: Moment) -> Float {
        let accent: Float = note.techniques.contains(.accent) ? 0.18 : 0
        switch moment.event.kind {
        case .picked:
            let base: Float = moment.isBarStart ? 0.82 : moment.isGroupStart ? 0.79 : 0.74
            return min(base + accent, 1)
        case .strumDown:
            return max(0.3, (moment.isBarStart ? 0.7 : 0.62) + accent - Float(order) * 0.02)
        case .strumUp:
            return max(0.3, 0.48 + accent - Float(order) * 0.02)
        }
    }

    // MARK: - Looking around

    private static func moments(of timeline: LessonTimeline) -> [Moment] {
        let bars = timeline.piece.bars
        return (0..<timeline.repeats).flatMap { pass in
            timeline.piece.events.map { event in
                let bar = bars[event.bar]
                let offset = event.beat - bar.start
                return Moment(event: event, start: timeline.time(ofBeat: event.beat, pass: pass),
                              length: event.length * timeline.secondsPerBeat, isBarStart: offset < 0.001,
                              isGroupStart: bar.meter.unit != 4 && bar.meter.groupStarts.contains { abs($0 - offset) < 0.001 })
            }
        }
    }

    /// For every moment and string (0 = low E), the next moment that plays the string.
    private static func following(in moments: [Moment]) -> [[Int?]] {
        var next: [Int?] = Array(repeating: nil, count: 6)
        var result: [[Int?]] = Array(repeating: next, count: moments.count)
        for index in moments.indices.reversed() {
            result[index] = next
            for note in moments[index].event.notes { next[6 - note.string] = index }
        }
        return result
    }

    /// The note before on the same string.
    private static func previous(of index: Int, on string: Int, in moments: [Moment]) -> (note: FrettedNote, start: Double)? {
        for earlier in moments[..<index].reversed() {
            if let note = earlier.event.notes.first(where: { $0.string == string }) { return (note, earlier.start) }
        }
        return nil
    }
}
