import Foundation

/// A chord to know by heart: its name, where the fingers go, and which fingers.
struct GuitarChord: Identifiable, Equatable, Hashable, Sendable {
    let name: String
    /// A fret for each string, low E first. Nil for a string that isn't played.
    let frets: [Int?]
    /// 1 index ... 4 little finger, for the strings that are fretted.
    let fingers: [Int?]

    var id: String { "\(name) \(shape)" }

    /// "x32010", the way chord charts write it.
    var shape: String { frets.map { $0.map(String.init) ?? "x" }.joined() }

    /// The notes from the thickest string to the thinnest.
    var notes: [FrettedNote] {
        frets.indices.compactMap { index in
            frets[index].map { FrettedNote(string: 6 - index, fret: $0, finger: fingers[index]) }
        }
    }

    /// The first fret to draw: 1, or higher for chords up the neck.
    var firstFret: Int {
        let pressed = frets.compactMap { $0 }.filter { $0 > 0 }
        guard let highest = pressed.max(), let lowest = pressed.min(), highest > 4 else { return 1 }
        return lowest
    }

    /// Strings (6 = low E) that one finger holds down together, with its fret.
    var barre: (fret: Int, from: Int, to: Int)? {
        for finger in 1...4 {
            let held = notes.filter { $0.fret > 0 && $0.finger == finger }
            if held.count > 1, let first = held.first, let last = held.last { return (first.fret, first.string, last.string) }
        }
        return nil
    }

    /// "C major", "D major with F♯ in the bass".
    var fullName: String {
        let halves = name.split(separator: "/")
        var rest = halves[0]
        var root = String(rest.removeFirst())
        if let sign = rest.first, sign == "♯" || sign == "♭" { root.append(rest.removeFirst()) }
        let quality = Self.qualities[String(rest)] ?? String(rest)
        return halves.count > 1 ? "\(root) \(quality) with \(halves[1]) in the bass" : "\(root) \(quality)"
    }

    /// The names notes have in the chord called `name`: the third of Cm is E♭, although the same fret
    /// is D♯ in B.
    static func noteNames(_ midis: [Int], in name: String) -> [String] {
        let letters = Array("CDEFGAB"), naturals = [0, 2, 4, 5, 7, 9, 11]
        guard let letter = name.first.flatMap(letters.firstIndex(of:)) else { return midis.map(Tuning.noteName) }
        let sign = name.dropFirst().first
        let root = naturals[letter] + (sign == "♯" ? 1 : sign == "♭" ? -1 : 0)
        let chord = name.prefix { $0 != "/" }
        return midis.map { midi in
            let interval = ((midi - root) % 12 + 12) % 12
            // Letters up from the root: two for a third, four for a fifth, six for a seventh.
            var steps = [0, 1, 1, 2, 2, 3, 4, 4, 5, 5, 6, 6][interval]
            if interval == 8, chord.hasSuffix("aug") { steps = 4 }    // its fifth is raised
            if interval == 9, chord.hasSuffix("dim7") { steps = 6 }   // its seventh is lowered twice
            let place = (letter + steps) % 7
            switch ((midi - naturals[place]) % 12 + 18) % 12 - 6 {
            case -1: return "\(letters[place])♭"
            case 0: return "\(letters[place])"
            case 1: return "\(letters[place])♯"
            default: return Tuning.noteName(midi)
            }
        }
    }

    private static let qualities = [
        "": "major", "m": "minor", "5": "power chord", "7": "seventh", "maj7": "major seventh", "m7": "minor seventh",
        "sus2": "suspended second", "sus4": "suspended fourth", "7sus4": "seventh, suspended fourth",
        "add9": "added ninth", "m(add9)": "minor, added ninth", "6": "sixth", "m6": "minor sixth", "9": "ninth",
        "maj9": "major ninth", "m9": "minor ninth", "13": "thirteenth", "7♯9": "seventh, sharp ninth",
        "dim": "diminished", "dim7": "diminished seventh", "m7♭5": "half diminished", "aug": "augmented",
    ]
}

/// The chords a guitarist should know, in the order most people learn them. The Fretboard tab shows
/// them all, and lessons strum them by name.
enum ChordLibrary {
    struct Group: Identifiable, Equatable, Sendable {
        let title: String
        let summary: String
        let chords: [GuitarChord]
        var id: String { title }
    }

    static let groups: [Group] = [
        group("Open", "The first chords to learn. A handful of these covers most songs.", [
            ("C", "x32010", "x32010"), ("A", "x02220", "x01230"), ("G", "320003", "210003"),
            ("E", "022100", "023100"), ("D", "xx0232", "xx0132"), ("Am", "x02210", "x02310"),
            ("Em", "022000", "023000"), ("Dm", "xx0231", "xx0231"), ("F", "xx3211", "xx3211"),
        ]),
        group("Barre", "One finger lies across the strings. Move the shape along the neck and you have every key.", [
            ("F", "133211", "134211"), ("Fm", "133111", "134111"), ("F♯", "244322", "134211"),
            ("F♯m", "244222", "134111"), ("G", "355433", "134211"), ("Gm", "355333", "134111"),
            ("A♭", "466544", "134211"), ("G♯m", "466444", "134111"), ("B♭", "x13331", "x12341"),
            ("B♭m", "x13321", "x13421"), ("B", "x24442", "x12341"), ("Bm", "x24432", "x13421"),
            ("C", "x35553", "x12341"), ("Cm", "x35543", "x13421"), ("C♯", "x46664", "x12341"),
            ("C♯m", "x46654", "x13421"), ("E♭", "x68886", "x12341"), ("E♭m", "x68876", "x13421"),
        ]),
        group("7ths", "Bluesy sevenths, mellow minor sevenths and dreamy major sevenths.", [
            ("A7", "x02020", "x02030"), ("B7", "x21202", "x21304"), ("C7", "x32310", "x32410"),
            ("D7", "xx0212", "xx0213"), ("E7", "020100", "020100"), ("G7", "320001", "320001"),
            ("Am7", "x02010", "x02010"), ("Bm7", "x24232", "x13121"), ("Dm7", "xx0211", "xx0211"),
            ("Em7", "020000", "020000"), ("F♯m7", "242222", "131111"), ("Gm7", "353333", "131111"),
            ("Cm7", "x35343", "x13121"), ("C♯m7", "x46454", "x13121"), ("Cmaj7", "x32000", "x32000"),
            ("Dmaj7", "xx0222", "xx0123"), ("Emaj7", "021100", "031200"), ("Fmaj7", "xx3210", "xx3210"),
            ("Gmaj7", "320002", "320001"), ("Amaj7", "x02120", "x02130"), ("F7", "131211", "131211"),
            ("B♭7", "x13131", "x13141"),
        ]),
        group("Power", "Two notes and a lot of attitude: rock, punk and metal run on these.", [
            ("E5", "02xxxx", "01xxxx"), ("F5", "13xxxx", "13xxxx"), ("F♯5", "24xxxx", "13xxxx"),
            ("G5", "35xxxx", "13xxxx"), ("A♭5", "46xxxx", "13xxxx"), ("A5", "x02xxx", "x01xxx"),
            ("B♭5", "x13xxx", "x13xxx"), ("B5", "x24xxx", "x13xxx"), ("C5", "x35xxx", "x13xxx"),
            ("C♯5", "x46xxx", "x13xxx"), ("D5", "xx02xx", "xx01xx"), ("E♭5", "x68xxx", "x13xxx"),
        ]),
        group("Sus & add", "Open, unresolved colors that love to slide back into a plain chord.", [
            ("Asus2", "x02200", "x01200"), ("Asus4", "x02230", "x01230"), ("Dsus2", "xx0230", "xx0130"),
            ("Dsus4", "xx0233", "xx0134"), ("Esus4", "022200", "012300"), ("Gsus4", "3x0013", "3x0014"),
            ("Csus2", "x30033", "x20034"), ("Bsus2", "x24422", "x13411"), ("Cadd9", "x32033", "x21034"),
            ("Gadd9", "320203", "210304"), ("Fadd9", "xx3213", "xx3214"), ("Em(add9)", "024000", "013000"),
            ("A7sus4", "x02030", "x01030"), ("E7sus4", "020200", "010200"), ("D7sus4", "xx0213", "xx0214"),
        ]),
        group("Slash", "The note after the slash goes in the bass: made for smooth bass lines between chords.", [
            ("G/B", "x20003", "x10003"), ("D/F♯", "2x0232", "1x0243"), ("C/G", "332010", "342010"),
            ("C/E", "032010", "032010"), ("Am/G", "302210", "402310"), ("A/C♯", "x42220", "x31110"),
            ("D/A", "x00232", "x00132"), ("F/C", "x33211", "x34211"), ("E/G♯", "4x2400", "3x1400"),
            ("F/A", "x03211", "x03211"),
        ]),
        group("Jazz & soul", "Richer chords for jazz, funk and neo-soul.", [
            ("C9", "x32333", "x21333"), ("E7♯9", "x7678x", "x2134x"), ("G13", "3x345x", "1x234x"),
            ("Cmaj9", "x3243x", "x2143x"), ("Dm9", "x5355x", "x2134x"), ("Em9", "020002", "020003"),
            ("A6", "x02222", "x01111"), ("C6", "x32210", "x42310"), ("Am6", "x02212", "x02314"),
            ("Bm7♭5", "x2323x", "x1324x"), ("Bdim7", "x2313x", "x2314x"), ("Bdim", "x2343x", "x1243x"),
            ("Caug", "x32110", "x32110"), ("Eaug", "032110", "032110"),
        ]),
    ]

    static let chords: [GuitarChord] = groups.flatMap(\.chords)

    /// The first, simplest shape for a name.
    static func chord(named name: String) -> GuitarChord? { byName[name] }

    /// The chord with exactly these frets (string 0 = low E), if it is a well-known one.
    static func chord(withFrets frets: [Int: Int]) -> GuitarChord? {
        chords.first { chord in (0..<6).allSatisfy { chord.frets[$0] == frets[$0] } }
    }

    /// The chords whose name starts with, or contains, what someone typed: "am7", "F#", "sus". Plain
    /// letters stand for the signs, so "bb" finds B♭.
    static func matching(_ text: String, in chords: [GuitarChord] = chords) -> [GuitarChord] {
        let wanted = plain(text)
        guard !wanted.isEmpty else { return chords }
        let starting = chords.filter { plain($0.name).hasPrefix(wanted) }
        guard starting.isEmpty else { return starting }
        return chords.filter { plain($0.name).contains(wanted) || wanted.count > 2 && plain($0.fullName).contains(wanted) }
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().filter { $0 != " " }.replacingOccurrences(of: "♯", with: "#").replacingOccurrences(of: "♭", with: "b")
    }

    private static let byName = Dictionary(chords.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })

    /// Frets and fingers from low E to high E; `x` for a string that isn't played, and 0 for an open
    /// string and for no finger.
    private static func group(_ title: String, _ summary: String, _ chords: [(String, String, String)]) -> Group {
        Group(title: title, summary: summary, chords: chords.map { name, frets, fingers in
            GuitarChord(name: name, frets: frets.map { $0.wholeNumberValue },
                        fingers: fingers.map { $0.wholeNumberValue.flatMap { $0 > 0 ? $0 : nil } })
        })
    }
}
