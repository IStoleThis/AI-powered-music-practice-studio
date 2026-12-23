import Foundation

/// Plays a song's score on the app's guitar: turns the written notes into commands for `GuitarSynth`,
/// with the hammer-ons, slides, bends and mutes that are written. (Lessons are played from their tab,
/// see `LessonPerformance`.)
enum ScorePerformance {
    typealias Step = LessonPerformance.Step

    /// A written note, together with the notes tied to it.
    private struct Sound {
        let note: FrettedNote
        let start: Double
        var end: Double
        let velocity: Float
    }

    /// Every command, in order of time. Notes are numbered from `firstID`.
    static func steps(for document: ScoreDocument, firstID: Int = 1) -> [Step] {
        guard document.tuning.count == 6 else { return [] }
        let tuning = Tuning(name: document.tuningName ?? Tuning.standard.name, midi: document.tuning.reversed())
        let beat = 60 / Double(max(document.tempo, 20))
        var sounds: [Sound] = []
        // What each string played last, and for every sound the one before and after it on its string.
        var last: [Int: Int] = [:], before: [Int?] = [], after: [Int?] = []

        for bar in document.bars {
            for (index, moment) in bar.beats.enumerated() where !moment.rest {
                let end = index + 1 < bar.beats.count ? bar.beats[index + 1].time : bar.end
                guard end > moment.time else { continue }
                // The gaps between the strings of a strum. An upstroke meets the thin strings first.
                let isUp = moment.pick == "up"
                let spread = moment.pick == nil ? 0.009 : isUp ? 0.008 : 0.011
                var order = 0
                for written in moment.notes.sorted(by: { isUp ? $0.string > $1.string : $0.string < $1.string }) {
                    if written.tied, let held = last[written.string], sounds[held].note.fret == written.fret,
                       sounds[held].end >= moment.time - 0.08 {
                        sounds[held].end = max(sounds[held].end, end)
                        continue
                    }
                    let note = FrettedNote(string: 7 - written.string, fret: written.fret, finger: written.finger,
                                           techniques: Set((written.technique ?? []).compactMap(Technique.init(rawValue:))), tuning: tuning)
                    // Surer notes and the first beat of a bar are played a little harder.
                    let velocity = 0.62 + 0.2 * Float(min(max(written.confidence, 0), 1)) + (index == 0 ? 0.06 : 0) - (isUp ? 0.08 : 0)
                    if let earlier = last[written.string] { after[earlier] = sounds.count }
                    before.append(last[written.string])
                    after.append(nil)
                    last[written.string] = sounds.count
                    sounds.append(Sound(note: note, start: moment.time + Double(order) * spread, end: end, velocity: min(velocity, 0.95)))
                    order += 1
                }
            }
        }

        var steps: [Step] = []
        for (index, sound) in sounds.enumerated() {
            let next = after[index].map { sounds[$0] }
            var end = sound.end
            if sound.note.techniques.contains(.letRing) {
                end = max(end, min(next?.start ?? .infinity, sound.start + 6 * beat))
            }
            LessonPerformance.play(sound.note, id: firstID + index, at: sound.start, velocity: sound.velocity,
                                   held: sound.end - sound.start, from: before[index].map { (sounds[$0].note, sounds[$0].start) },
                                   beat: beat, into: &steps)
            // The note a hammer-on, pull-off or slide starts from isn't damped in between.
            if let next, !next.note.techniques.isDisjoint(with: [.legato, .slide]), next.start <= end + 0.02 { continue }
            steps.append(Step(time: max(end, sound.start + 0.05), command: .release(id: firstID + index)))
        }
        // By time; commands for the same moment stay in the order they were written.
        return steps.enumerated()
            .sorted { $0.element.time != $1.element.time ? $0.element.time < $1.element.time : $0.offset < $1.offset }
            .map(\.element)
    }
}
