import Foundation

/// Turns played times into written rhythm. Every beat is divided the way that fits what was played
/// there: in halves, quarters or eighths, or in three or six. The pulse is evened out and lined up with
/// the guitar first (`EvenPulse`), and swung eighths and beats that always divide in three are
/// recognized as such. What the song usually does decides the doubtful cases, and strums that were
/// heard twice become one (`WrittenRhythm`).
enum RhythmReader {
    /// Steps in a beat: enough for thirty-second notes and for sextuplets.
    static let ticksPerBeat = 24

    enum Division: Int, CaseIterable, Sendable {
        case eighths, sixteenths, thirtySeconds, triplets, sextuplets

        var ticks: [Int] {
            switch self {
            case .eighths: return [0, 12]
            case .sixteenths: return [0, 6, 12, 18]
            case .thirtySeconds: return Array(stride(from: 0, to: 24, by: 3))
            case .triplets: return [0, 8, 16]
            case .sextuplets: return Array(stride(from: 0, to: 24, by: 4))
            }
        }

        var isTriple: Bool { self == .triplets || self == .sextuplets }

        /// How much better it has to fit than plain eighths before anything is known about the song, when
        /// it counts in twos and when it counts in threes.
        func price(inThrees: Bool) -> Double {
            switch self {
            case .eighths: return inThrees ? 2.2 : 0
            case .sixteenths: return inThrees ? 3.4 : 0.7
            case .thirtySeconds: return inThrees ? 8 : 4.2
            case .triplets: return inThrees ? 0 : 0.9
            case .sextuplets: return inThrees ? 0.6 : 3.4
            }
        }

        /// How many beats of a song may be expected to need it, before looking at any.
        func expected(inThrees: Bool) -> Double {
            switch self {
            case .eighths: return inThrees ? 0.5 : 5
            case .sixteenths: return inThrees ? 0.3 : 3
            case .thirtySeconds: return inThrees ? 0.05 : 0.15
            case .triplets: return inThrees ? 6 : 0.5
            case .sextuplets: return inThrees ? 2 : 0.15
            }
        }
    }

    /// Notes struck together.
    struct Strum: Sendable {
        /// When it counts as played, in seconds.
        var moment: Double
        var pitches = PitchSet()
        /// All of it was struck by the picking hand, and only detection says so. Such strums may turn out
        /// to be part of another one, or not to be there at all.
        var isPicked = true
        /// Its loudest note, 0...1.
        var loudness = 0.5
        /// How sure detection was about its best note, 0...1. Nil when that isn't known.
        var certainty: Double?
        var noteCount = 1
    }

    struct Reading: Sendable {
        /// The pulse, lined up with the guitar.
        var beats: [Double]
        /// Where a swung off-beat eighth falls in its beat (0.5 would be even), or 0 for no swing.
        var swing = 0.0
        /// Every beat divides in three, as in 6/8 and 12/8.
        var isCompound = false
        /// For every strum, its place in ticks from the first beat. Nil when it is left out. Strums on the
        /// same place are one.
        var ticks: [Int?]
    }

    /// Where a place in a beat is played when eighths are swung.
    static func played(_ fraction: Double, swing: Double) -> Double {
        guard swing > 0 else { return fraction }
        return fraction <= 0.5 ? 2 * swing * fraction : swing + (fraction - 0.5) * 2 * (1 - swing)
    }

    /// What is known about the rhythm beforehand.
    enum Feel: Sendable {
        /// Nothing: whether beats go in twos or threes, and whether eighths swing, is worked out.
        case unknown
        /// Beats divide in two, evenly or swung.
        case twos
        /// Beats divide in three, as in 6/8.
        case threes
        /// Even eighths without any triplets, as in 7/8.
        case straight
    }

    /// The written place of every strum.
    static func read(_ strums: [Strum], beats: [Double], feel: Feel = .unknown) -> Reading {
        let banned: [Division] = feel == .straight ? [.triplets, .sextuplets] : []
        let order = strums.indices.sorted { (strums[$0].moment, $0) < (strums[$1].moment, $1) }
        let entries = order.map { WrittenRhythm.Entry(strums: [$0], moments: [strums[$0].moment], pitches: strums[$0].pitches) }
        guard strums.count >= 4, beats.count >= 4 else {
            let grid = BeatGrid(beats: beats, fallbackStart: entries.first?.moments[0] ?? 0)
            guard !entries.isEmpty else { return Reading(beats: grid.beats, isCompound: feel == .threes, ticks: []) }
            let rhythm = WrittenRhythm(entries, on: grid, swing: 0, inThrees: feel == .threes, without: [.thirtySeconds, .sextuplets] + banned)
            return Reading(beats: grid.beats, isCompound: feel == .threes, ticks: ticks(of: strums.count, in: rhythm))
        }

        let beats = EvenPulse.level(beats)
        var isCompound = feel == .threes, swing = 0.0
        var best = fit(entries, beats, inThrees: isCompound, without: banned)
        if feel == .unknown || feel == .twos, let lean = lean(of: entries, beats: best.beats) {
            let swung = fit(entries, beats, swing: lean)
            if swung.cost + 4 < best.cost {
                best = (swung.beats, swung.cost + 4)
                swing = lean
            }
        }
        if feel == .unknown {
            // Swung eighths are easier to read than threes, unless there really are triplets.
            let threes = fit(entries, beats, inThrees: true)
            if threes.cost + (swing > 0 ? 7 : 5) < best.cost {
                best = threes
                swing = 0
                isCompound = true
            }
        }

        // With what the song does in mind, tidy up what was heard, and look at the song again.
        var rhythm = WrittenRhythm(entries, on: BeatGrid(beats: best.beats), swing: swing, inThrees: isCompound, without: banned)
        rhythm.learnPrices()
        rhythm.tidy(strums)
        rhythm.learnPrices()
        rhythm.banRareDivisions()
        rhythm.tidy(strums)
        rhythm.learnPrices()
        let pulse = EvenPulse.level(best.beats, places: rhythm.pulsePlaces, stiffness: 0.03, trust: 0.5, pull: 0.25)
        return Reading(beats: pulse, swing: swing, isCompound: isCompound, ticks: ticks(of: strums.count, in: rhythm))
    }

    /// The tick of every strum of the recording.
    private static func ticks(of count: Int, in rhythm: WrittenRhythm) -> [Int?] {
        var result = [Int?](repeating: nil, count: count)
        for (entry, tick) in zip(rhythm.entries, rhythm.writtenTicks) {
            for strum in entry.strums { result[strum] = tick }
        }
        return result
    }

    /// How far off-beat eighths lean towards the next beat, when they do as in a shuffle.
    private static func lean(of entries: [WrittenRhythm.Entry], beats: [Double]) -> Double? {
        let grid = BeatGrid(beats: beats)
        var places: [Int: [Double]] = [:]
        for entry in entries {
            let position = grid.position(of: entry.moments[0]), beat = Int((position + 0.08).rounded(.down))
            places[beat, default: []].append(position - Double(beat))
        }
        // The one note between two beats.
        let late = places.values.compactMap { inside -> Double? in
            let between = inside.filter { $0 > 0.12 && $0 < 0.92 }
            guard between.count == 1, between[0] > 0.42, between[0] < 0.80 else { return nil }
            return between[0]
        }
        let leaning = late.filter { $0 > 0.53 }
        guard late.count >= 5, !leaning.isEmpty else { return nil }
        let lean = SoundPicture.median(leaning)
        return lean >= 0.57 && lean <= 0.73 ? lean : nil
    }

    /// Lines the pulse up with the guitar under one idea of the feel, and says how well it fits.
    private static func fit(_ entries: [WrittenRhythm.Entry], _ beats: [Double], swing: Double = 0, inThrees: Bool = false,
                            without banned: [Division] = []) -> (beats: [Double], cost: Double) {
        func written(_ beats: [Double]) -> WrittenRhythm {
            WrittenRhythm(entries, on: BeatGrid(beats: beats), swing: swing, inThrees: inThrees, without: [.thirtySeconds] + banned)
        }
        // The guitar as a whole may be a little ahead of the beat or behind it.
        var offset = 0.0, lowest = Double.infinity
        for step in -7...7 {
            let shift = Double(step) * 0.01
            let cost = written(beats.map { $0 + shift }).cost + pow(shift / 0.05, 2)
            if cost < lowest {
                lowest = cost
                offset = shift
            }
        }
        let shifted = beats.map { $0 + offset }
        var aligned = shifted
        for _ in 0..<3 {
            aligned = EvenPulse.level(shifted, places: written(aligned).pulsePlaces, trust: 0.5, pull: 0.5, from: aligned)
        }
        return (aligned, written(aligned).cost)
    }

    static func floorDivide(_ a: Int, _ b: Int) -> Int {
        let quotient = a / b
        return a % b != 0 && (a < 0) != (b < 0) ? quotient - 1 : quotient
    }
}
