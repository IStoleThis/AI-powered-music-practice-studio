import Combine
import Foundation

/// Decides what the live fretboard shows: the notes to play now, or the next ones coming up.
/// Announces only real changes, so the neck is redrawn when a note starts or stops and rests in
/// between.
@MainActor
final class FretboardGuide: ObservableObject {
    struct Shown: Equatable {
        var notes: [NoteTimeline.Note] = []
        /// The notes haven't started yet.
        var isUpcoming = true
        /// Tenths of a second until they do, when they are coming up.
        var countdown: Int?
    }

    @Published private(set) var shown = Shown()
    /// Every fret in the score, 0 for open strings.
    private(set) var usedFrets: Set<Int> = []

    private var timeline = NoteTimeline(nil)
    private let alarm = Alarm()
    /// Screen updates take about a frame to appear; working this far ahead makes a note show up
    /// as it sounds.
    private static let lead = 0.015

    /// The part of the song that repeats, if any: after its last note comes its first.
    var repeating: RepeatSpan?

    func load(_ document: ScoreDocument?) {
        timeline = NoteTimeline(document)
        usedFrets = Set(timeline.notes.map(\.fret))
    }

    /// Shows what belongs to the song's position now. Call on every tick of the playback clock,
    /// and when playback starts or stops.
    func follow(_ library: AudioLibrary) {
        let rate = Double(max(library.playbackRate, 0.01))
        let isPlaying = library.isAnythingPlaying
        let time = library.livePlaybackTime + (isPlaying ? Self.lead * rate : 0)
        show(at: time)

        // Notes start and stop between the clock's ticks: come back exactly when they do.
        alarm.cancel()
        guard isPlaying, let change = timeline.nextChange(after: time) else { return }
        let wait = (change - time) / rate
        guard wait < PlaybackClock.interval * 1.5 else { return }
        alarm.set(in: wait + 0.001) { [weak self, weak library] in
            guard let self, let library else { return }
            self.follow(library)
        }
    }

    private func show(at time: Double) {
        var now = Shown()
        let sounding = timeline.sounding(at: time)
        if !sounding.isEmpty {
            now.notes = sounding
            now.isUpcoming = false
        } else if let next = timeline.upcoming(at: time, repeating: repeating) {
            now.notes = [next.note]
            now.countdown = Int((next.wait * 10).rounded())
        } else if let last = timeline.notes.last {
            // After the last note, keep showing it rather than an empty neck.
            now.notes = [last]
        }
        if now != shown { shown = now }
    }
}
