import Foundation

/// A small text notation for writing guitar lessons, one token per note:
///
/// - `6:3` string 6, fret 3 (strings 1 = high E ... 6 = low E); `6:3/2` also names the finger;
/// - a length letter after any token: `w` whole (4 beats), `h` half, `q` quarter (the default),
///   `e` eighth, `s` sixteenth, `x` thirty-second; then a number for tuplets (`e3` is one note of an
///   eighth-note triplet, `s5` of a quintuplet) and a dot for one and a half times as long: `6:3h.`;
/// - `[6:0 5:2]` notes picked together;
/// - `{Em}` the chord strummed down, `{Em^}` the higher strings strummed up;
/// - `-` a rest; `|` a bar line (every bar must add up to the time signature);
/// - `7/8` at the start of a bar changes the time signature, `7/8=3+2+2` also how it is felt;
/// - `@5` moves the hand so the index finger plays fret 5 (one finger per fret from there).
///
/// Letters in front of a note say how it is played: `h` hammer-on or pull-off, `s` slide, `t` tap,
/// `k` hammer-on from nowhere, `b` full bend, `j` half bend, `r` bend and release, `v` vibrato, `m` palm mute, `x` dead note,
/// `n` natural harmonic, `a` accent, `l` let ring, `d` and `u` down- and up-stroke, and `o` for a
/// note that rings on from the one before. In front of `[` or `{` they count for every note.
///
/// Fingers follow the hand position; chords use their usual fingering (`ChordLibrary`).
enum TabScript {
    static let highestFret = 22

    struct ParseError: Error, Equatable, CustomStringConvertible {
        var message: String
        var description: String { message }
    }

    /// Reads `text` into bars of events. The music starts in `beatsPerBar`/4 time, with the index
    /// finger at `position`.
    static func parse(_ text: String, beatsPerBar: Int = 4, position: Int = 1,
                      tuning: Tuning = .standard) throws -> TabPiece {
        guard var meter = Meter(count: beatsPerBar, unit: 4) else {
            throw ParseError(message: "\(beatsPerBar) beats per bar")
        }
        var events: [TabEvent] = []
        var bars: [TabPiece.Bar] = []
        var beat = 0.0
        var hand = position

        func closeBar() throws {
            let start = bars.last?.end ?? 0
            guard abs(beat - start - meter.beats) < 1e-6 else {
                throw ParseError(message: "Bar \(bars.count + 1) has \(beat - start) beats, not \(meter.beats) (\(meter.name))")
            }
            bars.append(TabPiece.Bar(start: start, meter: meter))
            beat = start + meter.beats   // tuplets leave a rounding error
        }

        for token in tokenize(text) {
            if token == "|" {
                try closeBar()
                continue
            }
            if token.hasPrefix("@") {
                guard let fret = Int(token.dropFirst()), (1...highestFret).contains(fret) else {
                    throw ParseError(message: "Bad hand position \(token)")
                }
                hand = fret
                continue
            }
            if token.contains("/"), !token.contains(":") {
                guard abs(beat - (bars.last?.end ?? 0)) < 1e-6 else {
                    throw ParseError(message: "\(token) in the middle of bar \(bars.count + 1)")
                }
                meter = try readMeter(token)
                continue
            }
            var event = try read(Word(token), hand: hand, tuning: tuning)
            event.beat = beat
            event.bar = bars.count
            events.append(event)
            beat += event.length
        }
        if beat > (bars.last?.end ?? 0) + 1e-6 { try closeBar() }
        guard !bars.isEmpty else { throw ParseError(message: "Nothing to play") }
        return TabPiece(bars: bars, events: events, tuning: tuning)
    }

    /// Length of one note, chord or rest token in beats; nil for anything else.
    static func length(of token: String) -> Double? {
        guard token != "|", !token.hasPrefix("@"), !(token.contains("/") && !token.contains(":")) else { return nil }
        return try? Word(token).value.beats
    }

    /// The usual finger for a fret with the index finger at `hand`: one finger per fret.
    static func finger(forFret fret: Int, hand: Int) -> Int? {
        guard fret > 0 else { return nil }
        return min(max(fret - hand + 1, 1), 4)
    }

    // MARK: - Tokens

    /// Splits on spaces, keeping `[...]` together.
    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inChord = false
        func finish() {
            if !current.isEmpty { tokens.append(current) }
            current = ""
        }
        for character in text {
            switch character {
            case "[":
                inChord = true
                current.append(character)
            case "]":
                inChord = false
                current.append(character)
            case " ", "\n", "\t":
                if inChord { current.append(" ") } else { finish() }
            case "|" where !inChord:
                finish()
                tokens.append("|")
            default:
                current.append(character)
            }
        }
        finish()
        return tokens
    }

    /// A token taken apart: `ta1:12e3` is the marks "ta", the core "1:12" and an eighth triplet.
    private struct Word {
        let token: String
        let marks: Substring
        let core: Substring
        let value: TabEvent.Value

        private static let durations: [Character: Int] = ["w": 1, "h": 2, "q": 4, "e": 8, "s": 16, "x": 32]

        init(_ token: String) throws {
            self.token = token
            let bad = ParseError(message: "Bad token \(token)")
            marks = token.prefix { $0.isLetter }
            let rest = token[marks.endIndex...]
            // The note, chord or rest ends where its length begins.
            var end = rest.startIndex
            switch rest.first {
            case "[", "{":
                guard let close = rest.firstIndex(of: rest.first == "[" ? "]" : "}") else { throw bad }
                end = rest.index(after: close)
            case "-":
                end = rest.index(after: rest.startIndex)
            default:
                end = rest.firstIndex { !$0.isNumber && $0 != ":" && $0 != "/" } ?? rest.endIndex
            }
            core = rest[..<end]
            var length = rest[end...]
            let isDotted = length.last == "."
            if isDotted { length.removeLast() }
            var duration = 4
            if let letter = length.popFirst() {
                guard let written = Self.durations[letter] else { throw bad }
                duration = written
            }
            var tuplet: Int?
            if !length.isEmpty {
                guard let number = Int(length), TabEvent.Value.tuplets[number] != nil else { throw bad }
                tuplet = number
            }
            guard !core.isEmpty else { throw bad }
            value = TabEvent.Value(duration: duration, dots: isDotted ? 1 : 0, tuplet: tuplet)
        }
    }

    /// The letters in front of a note.
    private struct Marks {
        var techniques = Set<Technique>()
        var isTied = false
        var pick: TabEvent.PickStroke?

        private static let letters: [Character: Technique] = [
            "h": .legato, "s": .slide, "t": .tap, "k": .hammer, "b": .bend, "j": .halfBend, "r": .bendRelease, "v": .vibrato,
            "m": .palmMute, "x": .dead, "n": .harmonic, "a": .accent, "l": .letRing,
        ]

        init(_ text: Substring, in token: String) throws {
            for letter in text {
                switch letter {
                case "o": isTied = true
                case "d": pick = .down
                case "u": pick = .up
                default:
                    guard let technique = Self.letters[letter] else {
                        throw ParseError(message: "Unknown mark \(letter) in \(token)")
                    }
                    techniques.insert(technique)
                }
            }
        }
    }

    private static func read(_ word: Word, hand: Int, tuning: Tuning) throws -> TabEvent {
        let marks = try Marks(word.marks, in: word.token)
        var event = TabEvent(beat: 0, value: word.value, bar: 0, notes: [], kind: .picked, chord: nil, pick: marks.pick)
        if word.core == "-" { return event }
        if word.core.hasPrefix("{") {
            var name = String(word.core.dropFirst().dropLast())
            let isUp = name.hasSuffix("^")
            if isUp { name.removeLast() }
            guard let chord = ChordLibrary.chord(named: name) else {
                throw ParseError(message: "Unknown chord \(name) in \(word.token)")
            }
            event.notes = chord.notes.filter { !isUp || $0.string <= 4 }.map { note in
                FrettedNote(string: note.string, fret: note.fret, finger: note.finger, techniques: marks.techniques,
                            isTied: marks.isTied, tuning: tuning)
            }
            event.kind = isUp ? .strumUp : .strumDown
            event.chord = name
            return event
        }
        if word.core.hasPrefix("[") {
            let inner = word.core.dropFirst().dropLast().split(separator: " ")
            let notes = try inner.map { text -> FrettedNote in
                let own = text.prefix { $0.isLetter }
                return try note(text[own.endIndex...], marks: Marks(word.marks + own, in: word.token), hand: hand, tuning: tuning)
            }
            guard !notes.isEmpty, Set(notes.map(\.string)).count == notes.count else {
                throw ParseError(message: "A chord needs different strings: \(word.token)")
            }
            event.notes = notes.sorted { $0.string > $1.string }
            return event
        }
        event.notes = [try note(word.core, marks: marks, hand: hand, tuning: tuning)]
        return event
    }

    /// `6:3`, or `6:3/2` with the finger.
    private static func note(_ text: Substring, marks: Marks, hand: Int, tuning: Tuning) throws -> FrettedNote {
        let bad = ParseError(message: "Bad note \(text)")
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        let place = parts[0].split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2, place.count == 2, let string = Int(place[0]), let fret = Int(place[1]),
              (1...6).contains(string), (0...highestFret).contains(fret) else { throw bad }
        var finger = finger(forFret: fret, hand: hand)
        if parts.count == 2 {
            guard let named = Int(parts[1]), (1...4).contains(named), fret > 0 else { throw bad }
            finger = named
        }
        if marks.techniques.contains(.harmonic) {
            guard FrettedNote.harmonics[fret] != nil else {
                throw ParseError(message: "No harmonic rings at fret \(fret)")
            }
            finger = nil
        }
        if marks.techniques.contains(.tap) { finger = nil }
        return FrettedNote(string: string, fret: fret, finger: finger, techniques: marks.techniques,
                           isTied: marks.isTied, tuning: tuning)
    }

    /// `7/8`, or `7/8=3+2+2` with the groups.
    private static func readMeter(_ token: String) throws -> Meter {
        let halves = token.split(separator: "=", omittingEmptySubsequences: false)
        let numbers = halves[0].split(separator: "/").compactMap { Int($0) }
        let groups = halves.count == 2 ? halves[1].split(separator: "+").compactMap { Int($0) } : nil
        guard halves.count <= 2, numbers.count == 2,
              let meter = Meter(count: numbers[0], unit: numbers[1], groups: groups) else {
            throw ParseError(message: "Bad time signature \(token)")
        }
        return meter
    }
}
