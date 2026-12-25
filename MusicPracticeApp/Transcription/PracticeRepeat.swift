import Foundation

/// What the practice screen plays over and over. Bars are counted from 0.
enum RepeatMode: Equatable, Sendable {
    case off
    /// One bar. Going to another bar repeats that one instead.
    case bar(Int)
    /// Bars the player chose. They stay chosen when the player goes somewhere else in the song.
    case bars(ClosedRange<Int>)
    /// Everything, from the top.
    case song

    /// The bars that repeat, unless it's all or nothing.
    var barRange: ClosedRange<Int>? {
        switch self {
        case .off, .song: return nil
        case let .bar(bar): return bar...bar
        case let .bars(range): return range
        }
    }

    /// The same choice for a score that now has `count` bars: off when the chosen bars are gone.
    func limited(toBars count: Int) -> RepeatMode {
        guard let range = barRange else { return self }
        return range.upperBound < count ? self : .off
    }

    /// Extends an active one-bar or multi-bar repeat when the player taps the immediately
    /// adjacent measure. The current range stays selected and playback is not interrupted.
    func extended(to bar: Int, count: Int) -> RepeatMode {
        guard (0..<count).contains(bar), let range = barRange else { return self }
        if bar == range.lowerBound - 1 { return .bars(bar...range.upperBound) }
        if bar == range.upperBound + 1 { return .bars(range.lowerBound...bar) }
        return self
    }

    /// Where the "previous bar" button goes. Like in a music player: back to the start of this bar,
    /// or to the bar before when it has only just started. Chosen bars aren't left this way.
    func previousBar(from bar: Int, secondsIn: Double) -> Int {
        if secondsIn >= 0.75 { return bar }
        if case let .bars(range) = self, bar == range.lowerBound { return bar }
        return max(0, bar - 1)
    }

    /// Where the "next bar" button goes. After the last bar that repeats comes the first.
    func nextBar(from bar: Int, count: Int) -> Int {
        switch self {
        case let .bars(range) where bar == range.upperBound: return range.lowerBound
        case .song where bar >= count - 1: return 0
        default: return max(0, min(count - 1, bar + 1))
        }
    }
}

/// The stretch of a song that plays over and over, in seconds.
struct RepeatSpan: Equatable, Sendable {
    var start: Double
    var end: Double

    /// How far past the end still counts as playing through it. Anywhere later, the player has gone
    /// to another part of the song and the song plays on from there. score.js has the same number.
    static let grace = 0.5

    init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    /// The stretch for `mode`, or nil when nothing repeats. Playback stops by itself at `songEnd`.
    init?(_ mode: RepeatMode, bars: [ScoreDocument.Bar], songEnd: Double) {
        switch mode {
        case .off:
            return nil
        case .song:
            self.init(start: 0, end: songEnd)
        case .bar, .bars:
            guard let range = mode.barRange, bars.indices.contains(range.lowerBound),
                  bars.indices.contains(range.upperBound) else { return nil }
            self.init(start: bars[range.lowerBound].start, end: min(bars[range.upperBound].end, songEnd))
        }
        guard end > start else { return nil }
    }

    /// Whether playback that is at `time` goes back to the start when it reaches the end.
    func turnsBack(from time: Double) -> Bool { time < end + Self.grace }
}

/// Choosing the bars to repeat by tapping them on the score: the first tap picks one end and the
/// second the other, in either order. Another tap starts over.
struct BarPicker: Equatable, Sendable {
    enum Step: Equatable, Sendable {
        case first, last, done
    }

    /// How many bars the score has.
    let count: Int
    private(set) var bars: ClosedRange<Int>
    /// What the next tap picks.
    private(set) var step = Step.first

    init(bars: ClosedRange<Int>, count: Int) {
        self.count = max(count, 1)
        let last = self.count - 1
        self.bars = min(max(bars.lowerBound, 0), last)...min(max(bars.upperBound, 0), last)
    }

    mutating func tap(_ bar: Int) {
        guard (0..<count).contains(bar) else { return }
        if step == .last {
            bars = min(bars.lowerBound, bar)...max(bars.lowerBound, bar)
            step = .done
        } else {
            bars = bar...bar
            step = .last
        }
    }

    /// Moves the first bar; the last one makes way when needed.
    mutating func setFirst(_ bar: Int) {
        guard (0..<count).contains(bar) else { return }
        bars = bar...max(bar, bars.upperBound)
        step = .done
    }

    /// Moves the last bar; the first one makes way when needed.
    mutating func setLast(_ bar: Int) {
        guard (0..<count).contains(bar) else { return }
        bars = min(bar, bars.lowerBound)...bar
        step = .done
    }
}
