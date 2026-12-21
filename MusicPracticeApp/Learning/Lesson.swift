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
    static let eMinor = LessonKey(tonic: 4, isMinor: true)
    static let aMinor = LessonKey(tonic: 9, isMinor: true)
}

/// What a lesson mostly practises.
enum LessonKind: String, Sendable {
    case technique, riff, chords, song

    var title: String {
        switch self {
        case .technique: return "Technique"
        case .riff: return "Riff"
        case .chords: return "Chords"
        case .song: return "Song"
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

    init(id: String, title: String, summary: String, kind: LessonKind, steps: [String], tip: String? = nil,
         tempo: Int, beatsPerBar: Int = 4, tab: String, position: Int = 1, repeats: Int = 2,
         key: LessonKey = .eMinor, credit: String? = nil) {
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
    }

    /// The music, parsed. Built-in lessons always parse (checked by the unit tests).
    func piece() throws -> TabPiece {
        try TabScript.parse(tab, beatsPerBar: beatsPerBar, position: position)
    }

    /// Changes whenever anything that affects the sound or the score changes, so rendered audio
    /// can be reused until then.
    var contentKey: String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(tab)|\(tempo)|\(beatsPerBar)|\(position)|\(repeats)|\(key.tonic)\(key.isMinor)".utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 36)
    }
}

/// A level of the course: a handful of lessons that teach one step.
struct LessonUnit: Identifiable, Equatable, Sendable {
    /// 1 ... 10.
    let level: Int
    let title: String
    let summary: String
    let lessons: [Lesson]

    var id: Int { level }
}
