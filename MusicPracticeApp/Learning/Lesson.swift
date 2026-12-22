import Foundation

/// The key a lesson is written in, for the score's key signature.
struct LessonKey: Equatable, Hashable, Sendable {
    /// Pitch class of the tonic, 0 = C ... 11 = B.
    var tonic: Int
    var isMinor: Bool

    static let cMajor = LessonKey(tonic: 0, isMinor: false)
    static let gMajor = LessonKey(tonic: 7, isMinor: false)
    static let dMajor = LessonKey(tonic: 2, isMinor: false)
    static let aMajor = LessonKey(tonic: 9, isMinor: false)
    static let eMajor = LessonKey(tonic: 4, isMinor: false)
    static let fMajor = LessonKey(tonic: 5, isMinor: false)
    static let eMinor = LessonKey(tonic: 4, isMinor: true)
    static let aMinor = LessonKey(tonic: 9, isMinor: true)
    static let bMinor = LessonKey(tonic: 11, isMinor: true)
    static let cSharpMinor = LessonKey(tonic: 1, isMinor: true)
    static let dMinor = LessonKey(tonic: 2, isMinor: true)
}

/// What a lesson mostly practises.
enum LessonKind: String, Sendable {
    case technique, riff, chords, song
    /// The piece at the end of a tier, with everything the tier taught. It has to be beaten to open
    /// the next one.
    case boss

    var title: String {
        switch self {
        case .technique: return "Technique"
        case .riff: return "Riff"
        case .chords: return "Chords"
        case .song: return "Song"
        case .boss: return "Boss"
        }
    }
}

/// One short, focused piece to learn: what to do, and the music to play along with.
struct Lesson: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    /// One line: what you'll be able to play.
    let summary: String
    let kind: LessonKind
    /// How to play it, a few short steps.
    let steps: [String]
    let tip: String?
    /// Beats per minute at full speed.
    let tempo: Int
    let beatsPerBar: Int
    /// The music, in `TabScript`.
    let tab: String
    /// Fret where the index finger starts (1 = first position).
    let position: Int
    /// Times the music plays through in one run.
    let repeats: Int
    let key: LessonKey
    /// Composer and date, for songs.
    let credit: String?
    /// The guitar has to be tuned like this first.
    let tuning: Tuning

    init(id: String, title: String, summary: String, kind: LessonKind, steps: [String], tip: String? = nil,
         tempo: Int, beatsPerBar: Int = 4, tab: String, position: Int = 1, repeats: Int = 2,
         key: LessonKey = .eMinor, credit: String? = nil, tuning: Tuning = .standard) {
        self.id = id
        self.title = title
        self.summary = summary
        self.kind = kind
        self.steps = steps
        self.tip = tip
        self.tempo = tempo
        self.beatsPerBar = beatsPerBar
        self.tab = tab
        self.position = position
        self.repeats = repeats
        self.key = key
        self.credit = credit
        self.tuning = tuning
    }

    /// Stars that count as finishing it, and open the next lesson. A boss has to be played at 0.75×
    /// or faster.
    var starsToPass: Int { kind == .boss ? 2 : 1 }

    /// The music, parsed. Built-in lessons always parse (checked by the unit tests).
    func piece() throws -> TabPiece {
        try TabScript.parse(tab, beatsPerBar: beatsPerBar, position: position, tuning: tuning)
    }

    /// Changes whenever anything that affects the sound or the score changes, so rendered audio
    /// can be reused until then.
    var contentKey: String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        var content = "\(tab)|\(tempo)|\(beatsPerBar)|\(position)|\(repeats)|\(key.tonic)\(key.isMinor)"
        if tuning != .standard { content += "|\(tuning.name)" }
        for byte in content.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 36)
    }
}

/// A level of the course: a handful of lessons that teach one step.
struct LessonUnit: Identifiable, Equatable, Sendable {
    /// 1 ... 25.
    let level: Int
    let title: String
    let summary: String
    let lessons: [Lesson]

    var id: Int { level }
    var tier: LessonTier { LessonTier.allCases.last { $0.levels.lowerBound <= level } ?? .essentials }
}

/// The big steps of the course. Each one after the first ends with a boss.
enum LessonTier: Int, CaseIterable, Identifiable, Sendable {
    case essentials, advanced, master, god

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .essentials: return "Zero to hero"
        case .advanced: return "Advanced"
        case .master: return "Master"
        case .god: return "God"
        }
    }

    var summary: String {
        switch self {
        case .essentials: return "From your first open string to riffs, chords, blues and solos."
        case .advanced: return "Legato, bends, fast picking, odd time signatures and harmonics."
        case .master: return "Tapping, math rock, sweeps and polyrhythms, at real speed."
        case .god: return "Shred, 13/16, two-handed counterpoint and virtuoso showpieces. No mercy."
        }
    }

    var levels: ClosedRange<Int> {
        switch self {
        case .essentials: return 1...10
        case .advanced: return 11...15
        case .master: return 16...20
        case .god: return 21...25
        }
    }

    /// Harder lessons are worth more.
    var pointsPerStar: Int {
        switch self {
        case .essentials: return 10
        case .advanced: return 20
        case .master: return 30
        case .god: return 50
        }
    }
}
