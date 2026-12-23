import Foundation

/// How a note is played beyond simply picking it. The score, the fretboard and the guitar sound all
/// follow these.
enum Technique: String, CaseIterable, Codable, Hashable, Sendable {
    /// A hammer-on or pull-off: the fretting hand sounds it, straight from the note before it on
    /// the same string.
    case legato
    /// Slid into from the note before it on the same string, without picking again.
    case slide
    /// Hammered onto the neck by a finger of the picking hand.
    case tap
    /// Hammered by the fretting hand on a string that wasn't ringing: a "hammer-on from nowhere".
    case hammer
    /// Pushed up a whole step after picking.
    case bend
    /// Pushed up a half step after picking.
    case halfBend
    /// Pushed up a whole step and let back down.
    case bendRelease
    /// Pushed up a half step and let back down.
    case halfBendRelease
    /// Pushed up a whole step before picking, then let down.
    case preBendRelease
    /// Pushed up a half step before picking, then let down.
    case halfPreBendRelease
    /// Pushed up a step and a half after picking.
    case wideBend
    /// Pushed up a step and a half and let back down.
    case wideBendRelease
    case vibrato
    case palmMute
    /// Fully muted: a percussive click.
    case dead
    /// Touched lightly right over the fret instead of pressed: a natural harmonic.
    case harmonic
    case accent
    case letRing

    var title: String {
        switch self {
        case .legato: return "Hammer-on or pull-off"
        case .slide: return "Slide"
        case .tap: return "Tap"
        case .hammer: return "Hammer from nowhere"
        case .bend: return "Full bend"
        case .halfBend: return "Half bend"
        case .bendRelease: return "Bend and release"
        case .halfBendRelease: return "Half bend and release"
        case .preBendRelease: return "Pre-bend and release"
        case .halfPreBendRelease: return "Half pre-bend and release"
        case .wideBend: return "Wide bend"
        case .wideBendRelease: return "Wide bend and release"
        case .vibrato: return "Vibrato"
        case .palmMute: return "Palm mute"
        case .dead: return "Dead note"
        case .harmonic: return "Harmonic"
        case .accent: return "Accent"
        case .letRing: return "Let ring"
        }
    }

    /// How the tab writes it.
    var symbol: String {
        switch self {
        case .legato: return "H P"
        case .slide: return "sl."
        case .tap: return "T"
        case .hammer: return "Ⓣ"
        case .bend: return "full"
        case .halfBend: return "½"
        case .bendRelease: return "full ↓"
        case .halfBendRelease: return "½ ↓"
        case .preBendRelease: return "↑full ↓"
        case .halfPreBendRelease: return "↑½ ↓"
        case .wideBend: return "1½"
        case .wideBendRelease: return "1½ ↓"
        case .vibrato: return "∿∿"
        case .palmMute: return "P.M."
        case .dead: return "x"
        case .harmonic: return "<12>"
        case .accent: return ">"
        case .letRing: return "let ring"
        }
    }

    /// What to do when the tab says so.
    var instruction: String {
        switch self {
        case .legato: return "Don't pick it. Hammer the next finger down, or pull the last one off sideways."
        case .slide: return "Pick the first note, then slide the finger to the next fret without letting go."
        case .tap: return "Hammer a finger of your picking hand onto the fret."
        case .hammer: return "Hammer a fretting finger down hard enough to sound the note on its own."
        case .bend: return "Push the string sideways until it sounds two frets higher."
        case .halfBend: return "Push the string sideways until it sounds one fret higher."
        case .bendRelease: return "Push the string up two frets' worth, then ease it back down."
        case .halfBendRelease: return "Push the string up one fret's worth, then ease it back down."
        case .preBendRelease: return "Push the string up two frets' worth first, then pick it and ease it back down."
        case .halfPreBendRelease: return "Push the string up one fret's worth first, then pick it and ease it back down."
        case .wideBend: return "Push the string sideways until it sounds three frets higher."
        case .wideBendRelease: return "Push the string up three frets' worth, then ease it back down."
        case .vibrato: return "Rock the string gently up and down while the note rings."
        case .palmMute: return "Rest the edge of your picking hand on the strings, right at the bridge."
        case .dead: return "Touch the string without pressing, and pick it: a click with no note."
        case .harmonic: return "Touch the string lightly, right above the metal fret, and pick. Then let go."
        case .accent: return "Pick this one harder than the rest."
        case .letRing: return "Keep the finger down so the note rings into the next ones."
        }
    }
}

extension Technique {
    /// How far the string is pushed sideways, and when.
    struct Bend: Equatable, Sendable {
        var halfSteps: Int
        /// It is already pushed up when it is picked.
        var startsBent = false
        /// It is let back down.
        var comesBack = false
    }

    var bend: Bend? {
        switch self {
        case .bend: return Bend(halfSteps: 2)
        case .halfBend: return Bend(halfSteps: 1)
        case .bendRelease: return Bend(halfSteps: 2, comesBack: true)
        case .halfBendRelease: return Bend(halfSteps: 1, comesBack: true)
        case .preBendRelease: return Bend(halfSteps: 2, startsBent: true, comesBack: true)
        case .halfPreBendRelease: return Bend(halfSteps: 1, startsBent: true, comesBack: true)
        case .wideBend: return Bend(halfSteps: 3)
        case .wideBendRelease: return Bend(halfSteps: 3, comesBack: true)
        default: return nil
        }
    }
}

/// How the guitar is tuned: the open strings from string 6 (low E) to string 1, as MIDI notes.
struct Tuning: Equatable, Hashable, Sendable {
    let name: String
    let midi: [Int]

    static let standard = Tuning(name: "Standard", midi: [40, 45, 50, 55, 59, 64])
    static let dropD = Tuning(name: "Drop D", midi: [38, 45, 50, 55, 59, 64])
    /// The open tuning math rock and Midwest emo are known for.
    static let facgce = Tuning(name: "FACGCE", midi: [41, 45, 48, 55, 60, 64])

    static let halfStepDown = Tuning(name: "Half step down", midi: [39, 44, 49, 54, 58, 63])
    static let wholeStepDown = Tuning(name: "Whole step down", midi: [38, 43, 48, 53, 57, 62])
    static let dropCSharp = Tuning(name: "Drop C♯", midi: [37, 44, 49, 54, 58, 63])
    static let dropC = Tuning(name: "Drop C", midi: [36, 43, 48, 53, 57, 62])
    static let dropB = Tuning(name: "Drop B", midi: [35, 42, 47, 52, 56, 61])

    /// The tunings lessons are written for.
    static let all = [standard, dropD, facgce]
    /// The tunings songs are commonly played in.
    static let common = [standard, halfStepDown, dropD, wholeStepDown, dropCSharp, dropC, dropB]

    /// The open note of a string, 1 = high E ... 6 = low E.
    func open(_ string: Int) -> Int { midi[6 - string] }

    /// A string to retune before playing.
    struct Change: Equatable, Sendable {
        let string: Int
        /// The note to tune it to.
        let midi: Int
        /// How far from standard tuning, in half steps: down is negative.
        let halfSteps: Int
    }

    /// The strings that differ from standard tuning, thickest first.
    var changes: [Change] {
        (1...6).reversed().compactMap { string in
            let difference = open(string) - Tuning.standard.open(string)
            return difference == 0 ? nil : Change(string: string, midi: open(string), halfSteps: difference)
        }
    }

    static func noteName(_ midi: Int) -> String {
        ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"][((midi % 12) + 12) % 12]
    }
}

/// A time signature, and the groups its counts fall into: 7/8 is usually felt as 2+2+3.
struct Meter: Equatable, Hashable, Sendable {
    /// The upper number.
    let count: Int
    /// The lower number: 4, 8 or 16.
    let unit: Int
    /// How the counts are grouped, adding up to `count`.
    let groups: [Int]

    init?(count: Int, unit: Int, groups: [Int]? = nil) {
        guard (2...17).contains(count), [4, 8, 16].contains(unit) else { return nil }
        let groups = groups ?? Self.usualGroups(count: count, unit: unit)
        guard groups.allSatisfy({ $0 > 0 }), groups.reduce(0, +) == count else { return nil }
        self.count = count
        self.unit = unit
        self.groups = groups
    }

    /// Length in beats (quarter notes).
    var beats: Double { Double(count) * countLength }
    /// Length of one count in beats: half a beat in 7/8.
    var countLength: Double { 4 / Double(unit) }

    var name: String { "\(count)/\(unit)" }
    /// "2+2+3", or nil when every count is a beat of its own.
    var grouping: String? {
        groups.allSatisfy { $0 == 1 } ? nil : groups.map(String.init).joined(separator: "+")
    }

    /// Where each group starts, in beats from the bar line.
    var groupStarts: [Double] {
        var position = 0
        return groups.map { group in
            defer { position += group }
            return Double(position) * countLength
        }
    }

    private static func usualGroups(count: Int, unit: Int) -> [Int] {
        if unit == 4 { return Array(repeating: 1, count: count) }
        switch (count, unit) {
        case (5, _): return [3, 2]
        case (7, _): return [2, 2, 3]
        case (8, 8): return [3, 3, 2]
        case (10, 8): return [3, 3, 2, 2]
        case (11, _): return [3, 3, 3, 2]
        case (13, 8): return [3, 3, 3, 2, 2]
        case (9, 16): return [2, 2, 2, 3]
        case (13, 16): return [4, 4, 3, 2]
        case (15, 16): return [4, 4, 4, 3]
        case (_, 8) where count % 3 == 0, (_, 16) where count % 3 == 0: return Array(repeating: 3, count: count / 3)
        default: return Array(repeating: 2, count: count / 2) + (count % 2 == 0 ? [] : [1])
        }
    }
}

/// A note on the neck, numbered the way guitarists say it: string 1 is the thin high E,
/// string 6 the thick low E.
struct FrettedNote: Equatable, Hashable, Sendable {
    var string: Int
    var fret: Int
    /// 1 index, 2 middle, 3 ring, 4 little finger; nil for an open string, a tap or a harmonic.
    var finger: Int?
    var techniques: Set<Technique>
    /// Rings on from the event before instead of being played again.
    var isTied: Bool
    var tuning: Tuning

    init(string: Int, fret: Int, finger: Int? = nil, techniques: Set<Technique> = [], isTied: Bool = false,
         tuning: Tuning = .standard) {
        self.string = string
        self.fret = fret
        self.finger = finger
        self.techniques = techniques
        self.isTied = isTied
        self.tuning = tuning
    }

    var midi: Int {
        tuning.open(string) + (techniques.contains(.harmonic) ? Self.harmonics[fret] ?? fret : fret)
    }

    /// The natural harmonics that ring clearly: half steps above the open string, by fret.
    static let harmonics = [12: 12, 24: 24, 7: 19, 19: 19, 5: 24, 4: 28, 9: 28, 16: 28, 3: 31]
}

/// One moment in a lesson: a note, a chord, a strum or a rest.
struct TabEvent: Equatable, Sendable {
    enum Kind: String, Sendable {
        /// Picked: single notes, or a few notes plucked together.
        case picked
        /// All the chord's strings strummed from the thickest down.
        case strumDown
        /// The higher strings strummed from the thinnest up.
        case strumUp
    }

    enum PickStroke: String, Sendable { case down, up }

    /// The written note value: 4 is a quarter note, 8 an eighth...
    struct Value: Equatable, Sendable {
        var duration: Int
        var dots = 0
        /// Notes squeezed into the time of fewer: 3 for a triplet, 5 for a quintuplet...
        var tuplet: Int?

        /// How many of the written notes a tuplet takes the time of.
        static let tuplets = [3: 2, 5: 4, 6: 4, 7: 4, 9: 8]

        /// Length in beats.
        var beats: Double {
            var length = 4 / Double(duration)
            if let tuplet, let normal = Self.tuplets[tuplet] { length *= Double(normal) / Double(tuplet) }
            return dots > 0 ? length * 1.5 : length
        }
    }

    /// Start, in beats from the beginning of the piece.
    var beat: Double
    var value: Value
    /// Which bar it's in, from 0.
    var bar: Int
    /// Empty for a rest.
    var notes: [FrettedNote]
    var kind: Kind
    /// For strums, the chord's name ("Em").
    var chord: String?
    /// Written when the direction matters, as in sweep picking.
    var pick: PickStroke?

    /// Length in beats.
    var length: Double { value.beats }
    var isRest: Bool { notes.isEmpty }
}

/// A short piece written in `TabScript`, laid out in bars.
struct TabPiece: Equatable, Sendable {
    struct Bar: Equatable, Sendable {
        /// In beats from the beginning of the piece.
        var start: Double
        var meter: Meter
        var end: Double { start + meter.beats }
    }

    var bars: [Bar]
    var events: [TabEvent]
    var tuning: Tuning

    var barCount: Int { bars.count }
    var totalBeats: Double { bars.last?.end ?? 0 }

    /// The time signatures used, in order of first appearance.
    var meters: [Meter] {
        var result: [Meter] = []
        for bar in bars where !result.contains(where: { $0.name == bar.meter.name }) { result.append(bar.meter) }
        return result
    }

    /// Every position played, in order of first appearance.
    var positions: [FrettedNote] {
        var seen = Set<[Int]>()
        var result: [FrettedNote] = []
        for event in events {
            for note in event.notes where seen.insert([note.string, note.fret, note.finger ?? 0]).inserted {
                result.append(note)
            }
        }
        return result
    }

    /// The chords strummed, in order of first appearance.
    var chordNames: [String] {
        var result: [String] = []
        for event in events {
            if let chord = event.chord, !result.contains(chord) { result.append(chord) }
        }
        return result
    }

    /// The techniques used, in the order `Technique` lists them.
    var techniques: [Technique] {
        let used = events.reduce(into: Set<Technique>()) { set, event in
            for note in event.notes { set.formUnion(note.techniques) }
        }
        return Technique.allCases.filter(used.contains)
    }
}
