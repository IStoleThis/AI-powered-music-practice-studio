import Combine
import Foundation

/// Where the song is now, for the few views that show it: the scrubbers, the time labels, the
/// score and the fretboard.
///
/// It is an object of its own on purpose. SwiftUI rebuilds every view that observes an object
/// whenever that object changes, and the position changes all the time while a song plays. When it
/// lived in `AudioLibrary`, which every screen observes, each tick rebuilt all five tabs and the
/// phone got hot just from playing a song. Observe this only in small views.
@MainActor
final class PlaybackClock: ObservableObject {
    /// Seconds between updates while a song plays. The labels show whole seconds and the
    /// scrubbers move a hair at a time, so ten a second look smooth. Whatever has to happen at an
    /// exact moment in the song sets an `Alarm` instead of asking for a faster clock.
    static let interval: TimeInterval = 0.1

    /// Position in the song, in seconds.
    @Published private(set) var time: TimeInterval = 0

    /// Fires right after `time` changes, on every tick and every jump. (`$time` fires just before
    /// it changes.)
    let changes = PassthroughSubject<TimeInterval, Never>()

    func move(to newTime: TimeInterval) {
        guard newTime != time else { return }
        time = newTime
        changes.send(newTime)
    }
}

/// Does one thing at an exact moment shortly ahead, such as when the next note starts. Setting it
/// again replaces what was set before.
@MainActor
final class Alarm: ObservableObject {
    private var timer: Timer?

    func set(in delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        timer?.invalidate()
        let timer = Timer(timeInterval: max(delay, 0.001), repeats: false) { _ in
            MainActor.assumeIsolated { action() }
        }
        // Common modes: scrolling the screen must not hold it up.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
    }
}
