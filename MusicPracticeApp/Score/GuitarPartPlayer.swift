import Foundation

/// Plays the guitar part written in the score along with the song, with the app's guitar sound.
///
/// Notes go to the synth a little ahead with exact start and stop times on the host clock, so the
/// rhythm stays steady however busy the screen is. Each note keeps the string the tab puts it on, so
/// a new note on a string stops the previous one, chords are strummed, bends, slides and mutes are
/// played as written, and notes ring for exactly as long as they are written (`ScorePerformance`).
@MainActor
final class GuitarPartPlayer: ObservableObject {
    private var steps: [ScorePerformance.Step] = []
    private var next = 0
    private var lastTime: Double?
    private var lastRate: Double = 1
    private var isSounding = false
    private var isTurningBack = false
    /// Seconds. A few ticks of the playback clock, so a late one doesn't cost a note.
    private let lookahead = 0.4
    /// Far from the numbers `NotePlayer` gives to notes that are tapped.
    private static let firstID = 1 << 40

    /// Reads the notes from the score.
    func load(_ document: ScoreDocument?) {
        stop()
        steps = document.map { ScorePerformance.steps(for: $0, firstID: Self.firstID) } ?? []
    }

    /// Call right before the song goes back to the start of what repeats. The notes before that play out.
    func turnBack() { isTurningBack = true }

    /// Call on every playback tick. `time` is the song position now, `heardAt` the host-clock
    /// moment that position is heard (nil when paused), and `limit` an optional point not to play
    /// past (the end of a looped bar).
    func update(time: Double, rate: Double, heardAt: TimeInterval?, limit: Double? = nil) {
        guard let heardAt, rate > 0, !steps.isEmpty else {
            stop()
            return
        }
        let carryingOn = isSounding && lastTime.map { time >= $0 - 0.03 && time <= $0 + 0.6 } == true
            && abs(rate - lastRate) < 0.001
        if !carryingOn {
            // Just started, jumped somewhere or changed speed: start again from here.
            if isSounding, isTurningBack {
                // A moment early, as the first note may be a little ahead of the beat.
                NotePlayer.shared.perform(.dampAll, at: heardAt - 0.02)
            } else if isSounding {
                NotePlayer.shared.stopAll()
            }
            next = firstStep(startingAfter: time - 0.02)
            isSounding = true
        }
        isTurningBack = false
        var horizon = time + lookahead * rate
        if let limit { horizon = min(horizon, limit) }
        while next < steps.count, steps[next].time < horizon {
            let step = steps[next]
            next += 1
            // What should have happened already is skipped rather than played late.
            guard step.time >= time - 0.05 else { continue }
            NotePlayer.shared.perform(Self.lively(step.command, rate: rate), at: heardAt + (step.time - time) / rate)
        }
        lastTime = time
        lastRate = rate
    }

    /// No two notes are picked exactly alike, and bends take longer when the song is slowed down.
    private static func lively(_ command: GuitarSynth.Command, rate: Double) -> GuitarSynth.Command {
        func varied(_ velocity: Float) -> Float { min(0.95, max(0.3, velocity + Float.random(in: -0.04...0.04))) }
        switch command {
        case let .pluck(id, midi, string, velocity):
            return .pluck(id: id, midi: midi, string: string, velocity: varied(velocity))
        case let .play(id, midi, string, velocity, touch):
            return .play(id: id, midi: midi, string: string, velocity: varied(velocity), touch: touch)
        case let .bend(string, halfSteps, seconds):
            return .bend(string: string, halfSteps: halfSteps, seconds: seconds / Float(rate))
        default:
            return command
        }
    }

    /// Damps whatever is ringing and forgets the playback position.
    func stop() {
        if isSounding { NotePlayer.shared.stopAll() }
        isSounding = false
        isTurningBack = false
        lastTime = nil
    }

    private func firstStep(startingAfter time: Double) -> Int {
        var low = 0, high = steps.count
        while low < high {
            let middle = (low + high) / 2
            if steps[middle].time < time { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
