import Foundation

/// A note on the neck, numbered the way guitarists say it: string 1 is the thin high E,
/// string 6 the thick low E.
struct FrettedNote: Equatable, Hashable, Sendable {
    var string: Int
    var fret: Int
    /// 1 index, 2 middle, 3 ring, 4 little finger; nil for an open string.
    var finger: Int?

    var midi: Int { TabScript.tuning[6 - string] + fret }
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

    /// Start, in beats from the beginning of the piece.
    var beat: Double
    /// Length in beats.
    var length: Double
    /// Empty for a rest.
    var notes: [FrettedNote]
    var kind: Kind
    /// For strums, the chord's name ("Em").
    var chord: String?

    var isRest: Bool { notes.isEmpty }
}

/// A short piece written in `TabScript`, laid out in bars.
struct TabPiece: Equatable, Sendable {
    var beatsPerBar: Int
    var events: [TabEvent]
    var barCount: Int

    var totalBeats: Double { Double(barCount * beatsPerBar) }

    /// Every position played, in order of first appearance.
    var positions: [FrettedNote] {
        var seen = Set<FrettedNote>()
        var result: [FrettedNote] = []
        for event in events {
            for note in event.notes where seen.insert(note).inserted { result.append(note) }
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
}

/// A small text notation for writing guitar lessons, one token per note:
///
/// - `6:3` string 6, fret 3 (strings 1 = high E ... 6 = low E), for the default length;
/// - a length letter after any token: `w` whole (4 beats), `h` half, `q` quarter, `e` eighth,
///   `s` sixteenth, and a dot for one and a half times as long: `6:3h.`;
/// - `[6:0 5:2]` notes picked together;
/// - `{Em}` the chord strummed down, `{Em^}` the higher strings strummed up;
/// - `-` a rest; `|` a bar line (every bar must add up to the time signature);
/// - `@5` moves the hand so the index finger plays fret 5 (one finger per fret from there).
///
/// Fingers follow the hand position; chords use their usual fingering (`ChordShapes`).
enum TabScript {
    /// Standard tuning, string 6 (low E) to string 1 (high E), as MIDI notes.
    static let tuning = [40, 45, 50, 55, 59, 64]
    static let highestFret = 22

    struct ParseError: Error, Equatable, CustomStringConvertible {
        var message: String
        var description: String { message }
    }

    /// Reads `text` into bars of events. `defaultLength` is in beats.
    static func parse(_ text: String, beatsPerBar: Int = 4, defaultLength: Double = 1,
                      position: Int = 1) throws -> TabPiece {
        guard (2...7).contains(beatsPerBar) else { throw ParseError(message: "\(beatsPerBar) beats per bar") }
        var events: [TabEvent] = []
        var beat = 0.0
        var barStart = 0.0
        var bars = 0
        var hand = position
        for token in tokenize(text) {
            if token == "|" {
                try closeBar(start: barStart, end: beat, beatsPerBar: beatsPerBar, number: bars + 1)
                bars += 1
                barStart = beat
                continue
            }
            if token.hasPrefix("@") {
                guard let fret = Int(token.dropFirst()), (1...highestFret).contains(fret) else {
                    throw ParseError(message: "Bad hand position \(token)")
                }
                hand = fret
                continue
            }
            let (body, length) = try splitLength(token, defaultLength: defaultLength)
            let event: TabEvent
            if body == "-" {
                event = TabEvent(beat: beat, length: length, notes: [], kind: .picked, chord: nil)
            } else if body.hasPrefix("{") && body.hasSuffix("}") {
                var name = String(body.dropFirst().dropLast())
                let up = name.hasSuffix("^")
                if up { name.removeLast() }
                guard let shape = ChordShapes.shape(named: name) else {
                    throw ParseError(message: "Unknown chord \(name) in \(token)")
                }
                let notes = up ? Array(shape.filter { $0.string <= 4 }) : shape
                event = TabEvent(beat: beat, length: length, notes: notes, kind: up ? .strumUp : .strumDown, chord: name)
            } else if body.hasPrefix("[") && body.hasSuffix("]") {
                let inner = body.dropFirst().dropLast().split(separator: " ").map(String.init)
                let notes = try inner.map { try note(from: $0, hand: hand) }
                guard !notes.isEmpty, Set(notes.map(\.string)).count == notes.count else {
                    throw ParseError(message: "A chord needs different strings: \(token)")
                }
                event = TabEvent(beat: beat, length: length, notes: notes.sorted { $0.string > $1.string },
                                 kind: .picked, chord: nil)
            } else {
                event = TabEvent(beat: beat, length: length, notes: [try note(from: body, hand: hand)],
                                 kind: .picked, chord: nil)
            }
            events.append(event)
            beat += length
        }
        if beat > barStart + 1e-9 {
            try closeBar(start: barStart, end: beat, beatsPerBar: beatsPerBar, number: bars + 1)
            bars += 1
        }
        guard bars > 0 else { throw ParseError(message: "Nothing to play") }
        return TabPiece(beatsPerBar: beatsPerBar, events: events, barCount: bars)
    }

    /// The usual finger for a fret with the index finger at `hand`: one finger per fret.
    static func finger(forFret fret: Int, hand: Int) -> Int? {
        guard fret > 0 else { return nil }
        return min(max(fret - hand + 1, 1), 4)
    }

    // MARK: - Pieces

    /// Splits on spaces, keeping `[...]` together.
    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inChord = false
        for character in text {
            switch character {
            case "[":
                inChord = true
                current.append(character)
            case "]":
                inChord = false
                current.append(character)
            case " ", "\n", "\t":
                if inChord {
                    if !current.hasSuffix(" ") && !current.hasSuffix("[") { current.append(" ") }
                } else if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            case "|":
                if inChord {
                    current.append(character)
                } else {
                    if !current.isEmpty { tokens.append(current) }
                    tokens.append("|")
                    current = ""
                }
            default:
                current.append(character)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens.map { $0.replacingOccurrences(of: " ]", with: "]") }
    }

    /// "6:3h." → ("6:3", 3 beats).
    private static func splitLength(_ token: String, defaultLength: Double) throws -> (String, Double) {
        var body = token
        var dotted = false
        if body.hasSuffix(".") {
            dotted = true
            body.removeLast()
        }
        let lengths: [Character: Double] = ["w": 4, "h": 2, "q": 1, "e": 0.5, "s": 0.25]
        var length = defaultLength
        if let last = body.last, let value = lengths[last] {
            // A length letter only counts after a complete note, chord or rest ("6:3e", "]h", "}q", "-e").
            let rest = body.dropLast()
            if rest == "-" || rest.hasSuffix("]") || rest.hasSuffix("}") || (rest.last?.isNumber ?? false) {
                length = value
                body = String(rest)
            }
        }
        if dotted { length *= 1.5 }
        guard length > 0, !body.isEmpty else { throw ParseError(message: "Bad token \(token)") }
        return (body, length)
    }

    private static func note(from text: String, hand: Int) throws -> FrettedNote {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let string = Int(parts[0]), let fret = Int(parts[1]),
              (1...6).contains(string), (0...highestFret).contains(fret) else {
            throw ParseError(message: "Bad note \(text)")
        }
        return FrettedNote(string: string, fret: fret, finger: finger(forFret: fret, hand: hand))
    }

    private static func closeBar(start: Double, end: Double, beatsPerBar: Int, number: Int) throws {
        let length = end - start
        guard abs(length - Double(beatsPerBar)) < 1e-6 else {
            throw ParseError(message: "Bar \(number) has \(length) beats, not \(beatsPerBar)")
        }
    }
}

/// Open-position chords and power chords with their usual fingering.
enum ChordShapes {
    /// Strings from thickest to thinnest; muted strings are left out.
    static let shapes: [String: [FrettedNote]] = [
        "Em": notes("6:0 5:2/2 4:2/3 3:0 2:0 1:0"),
        "E": notes("6:0 5:2/2 4:2/3 3:1/1 2:0 1:0"),
        "Am": notes("5:0 4:2/2 3:2/3 2:1/1 1:0"),
        "A": notes("5:0 4:2/1 3:2/2 2:2/3 1:0"),
        "Dm": notes("4:0 3:2/2 2:3/3 1:1/1"),
        "D": notes("4:0 3:2/1 2:3/3 1:2/2"),
        "G": notes("6:3/2 5:2/1 4:0 3:0 2:0 1:3/3"),
        "C": notes("5:3/3 4:2/2 3:0 2:1/1 1:0"),
        "A7": notes("5:0 4:2/2 3:0 2:2/3 1:0"),
        "D7": notes("4:0 3:2/2 2:1/1 1:2/3"),
        "E7": notes("6:0 5:2/2 4:0 3:1/1 2:0 1:0"),
        "G7": notes("6:3/3 5:2/2 4:0 3:0 2:0 1:1/1"),
        "Fmaj7": notes("4:3/3 3:2/2 2:1/1 1:0"),
        "E5": notes("6:0 5:2/1"),
        "A5": notes("5:0 4:2/1"),
        "D5": notes("4:0 3:2/1"),
        "G5": notes("6:3/1 5:5/3"),
        "C5": notes("5:3/1 4:5/3"),
        "F5": notes("6:1/1 5:3/3"),
        "B5": notes("5:2/1 4:4/3"),
    ]

    static func shape(named name: String) -> [FrettedNote]? { shapes[name] }

    /// "5:2/2" = string 5, fret 2, middle finger.
    private static func notes(_ text: String) -> [FrettedNote] {
        text.split(separator: " ").map { item in
            let halves = item.split(separator: "/")
            let place = halves[0].split(separator: ":")
            return FrettedNote(string: Int(place[0])!, fret: Int(place[1])!,
                               finger: halves.count > 1 ? Int(halves[1]) : nil)
        }
    }
}
