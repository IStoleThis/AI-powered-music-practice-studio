import Foundation

/// The flavour of a generated riff.
enum RiffStyle: String, CaseIterable, Identifiable, Sendable {
    case rock, blues, folk, metal
    /// Odd time signatures at every level.
    case math

    var id: String { rawValue }
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// A riff made by `RiffGenerator`, ready to practise like a lesson.
struct GeneratedRiff: Equatable, Sendable {
    let lesson: Lesson
    let level: Int
    let style: RiffStyle
    let seed: UInt64
}

/// Writes new practice riffs that only use what a level has taught: open strings at level 1,
/// the first frets at level 2, chords from level 4, power chords from level 6, the pentatonic
/// box from level 7, and so on up to level 25 (`writeAdvancedPlan`). The same level, style and seed
/// always give the same riff.
enum RiffGenerator {
    static let levels = 1...25

    static func make(level: Int, style: RiffStyle, seed: UInt64) -> GeneratedRiff {
        let level = min(max(level, levels.lowerBound), levels.upperBound)
        var random = SeededRandom(seed: seed &+ UInt64(level) &* 0x9E37_79B9 &+ UInt64(style.hashSeed))
        let plan: Plan
        if level > 10 {
            plan = writeAdvancedPlan(level: level, style: style, random: &random)
        } else if style == .math {
            plan = writeMathPlan(level: level, random: &random)
        } else {
            plan = writePlan(level: level, style: style, random: &random)
        }
        let title = name(style: style, random: &random)
        let lesson = Lesson(
            id: "riff-\(level)-\(style.rawValue)-\(seed)",
            title: title,
            summary: "A level \(level) \(style.rawValue) riff, new every time.",
            kind: plan.kind,
            steps: [plan.hint,
                    "Listen once with the guitar on, then turn the guitar off and play along.",
                    "Start slower if you need to: full speed earns three stars."],
            tip: nil,
            tempo: plan.tempo,
            beatsPerBar: plan.beatsPerBar,
            tab: plan.tab,
            position: plan.position,
            repeats: 2,
            key: plan.key
        )
        return GeneratedRiff(lesson: lesson, level: level, style: style, seed: seed)
    }

    // MARK: - Plans

    struct Plan {
        var tab: String
        var tempo: Int
        var beatsPerBar: Int = 4
        var key: LessonKey
        var kind: LessonKind
        var hint: String
        /// Fret of the index finger.
        var position = 1
    }

    /// Simple notes in bars of five, or of seven eighths: math rock for the first ten levels.
    private static func writeMathPlan(level: Int, random: inout SeededRandom) -> Plan {
        let slow = 60 + 4 * level, tempo = slow + 5 * random.int(0...3)
        if level == 4 || level == 5 {
            let order = random.pick([["Em", "C", "G", "D"], ["Am", "C", "G", "Am"], ["Em", "D", "C", "Em"]])
            let bars = order.map { chord in
                level == 4 ? random.pick(["{\(chord)} {\(chord)} {\(chord)} {\(chord)}h", "{\(chord)}h. {\(chord)}h"])
                           : "{\(chord)} {\(chord)}e {\(chord)^}e {\(chord)} {\(chord)}e {\(chord)^}e {\(chord)}"
            }
            return Plan(tab: "5/4=3+2 " + bars.joined(separator: " | "), tempo: tempo, key: key(of: order[0]), kind: .chords,
                        hint: "Five beats per bar: count ONE two three ONE two.")
        }
        let pool: [Position], root: Int
        switch level {
        case 1: (pool, root) = (notes("6:0 5:0 4:0"), 0)
        case 2: (pool, root) = (notes("6:0 6:3 5:0 5:2"), 0)
        case 3, 6: (pool, root) = (notes("6:0 6:3 5:0 5:2 4:0 4:2"), 0)
        case 7: (pool, root) = (pentatonicBox, 5)
        case 8: (pool, root) = (bluesBox, 6)
        default: (pool, root) = (notes("5:0 5:2 5:3 4:0 4:2 4:3 3:0 3:2 2:0 2:1"), 0)
        }
        let isBox = level == 7 || level == 8
        let tonic: LessonKey = isBox || level >= 9 ? .aMinor : .eMinor
        // Quarters in 5/4 to begin with; eighths in 7/8 from level 6.
        let groups = level < 6 ? [3, 2] : random.pick([[2, 2, 3], [3, 2, 2]])
        let unit = level < 6 ? "q" : "e"
        var index = root
        func bar(_ random: inout SeededRandom) -> [String] {
            index = root
            return groups.flatMap { group in
                (0..<group).map { offset -> String in
                    if offset > 0 || index != root { index = min(max(index + random.pick([-2, -1, 1, 1, 2]), 0), pool.count - 1) }
                    return (offset == 0 ? "a" : "") + pool[index].token + unit
                }
            }
        }
        let motif = bar(&random)
        var answer = motif
        answer.replaceSubrange((answer.count - groups[groups.count - 1])..., with: bar(&random).suffix(groups[groups.count - 1]))
        let lengths = [2: unit == "q" ? "h" : "q", 3: unit == "q" ? "h." : "q."]
        let ending = groups.enumerated().map { place, group in
            (place == groups.count - 1 ? pool[root] : random.pick(pool)).token + lengths[group]!
        }
        let meter = (level < 6 ? "5/4=" : "7/8=") + groups.map(String.init).joined(separator: "+")
        return Plan(tab: (isBox ? "@5 " : "") + meter + " " + [motif, answer, motif, ending].map { $0.joined(separator: " ") }.joined(separator: " | "),
                    tempo: tempo, key: tonic, kind: .riff,
                    hint: level < 6 ? "Five beats per bar: count ONE two three ONE two." : "Seven eighths per bar, in groups of \(groups.map(String.init).joined(separator: "+")). Play the orange notes harder.",
                    position: isBox ? 5 : 1)
    }

    private static func writePlan(level: Int, style: RiffStyle, random: inout SeededRandom) -> Plan {
        func tempo(_ low: Int, _ high: Int) -> Int {
            low + 5 * random.int(0...((high - low) / 5))
        }
        switch level {
        case 1:
            let pool = style == .folk ? notes("3:0 2:0 1:0") : notes("6:0 5:0 4:0")
            return Plan(tab: melody(style: style, pool: pool, roots: [style == .folk ? 2 : 0], cells: [(.q, 3), (.h, 1)],
                                    bars: 2, ending: 2, random: &random),
                        tempo: tempo(60, 70), key: .eMinor, kind: .riff,
                        hint: "Open strings only: pick each note with a down-stroke.")
        case 2:
            let folk = style == .folk
            let pool: [Position] = {
                switch style {
                case .folk: return notes("2:0 2:1 2:3 1:0 1:1 1:3")
                case .blues: return notes("5:0 5:2 5:3 4:0")
                case .rock: return notes("6:0 6:3 5:0 5:2")
                case .metal: return notes("6:0 6:2 6:3 5:0")
                case .math: return notes("4:2 4:3 3:0 3:2")
                }
            }()
            return Plan(tab: melody(style: style, pool: pool, roots: folk ? [1] : [0], cells: [(.q, 4), (.h, 1), (.quarterRest, 0.6)],
                                    bars: 2, ending: 2, random: &random),
                        tempo: tempo(65, 80), key: folk ? .cMajor : style == .blues ? .aMinor : .eMinor, kind: .riff,
                        hint: "One finger per fret: index on fret 1, middle on fret 2, ring on fret 3.")
        case 3:
            if style == .folk {
                return Plan(tab: melody(style: style, pool: notes("3:0 3:2 2:0 2:1 2:3 1:0 1:1 1:3"), roots: [3],
                                        cells: [(.q, 3), (.ee, 2), (.h, 1)], bars: 4, ending: 2, random: &random),
                            tempo: tempo(70, 90), key: .cMajor, kind: .riff,
                            hint: "Thin strings, first three frets: index on fret 1, middle on 2, ring on 3.")
            }
            let pool: [Position] = {
                switch style {
                case .folk: return notes("3:0 3:2 2:0 2:1 2:3 1:0 1:1 1:3")
                case .blues: return notes("5:0 5:2 5:3 4:0 4:2 4:3")
                case .rock: return notes("6:0 6:3 5:0 5:2 4:0 4:2")
                case .metal: return notes("6:0 6:2 6:3 5:0 5:2 4:0")
                case .math: return notes("4:0 4:2 4:3 3:0 3:2 2:0")
                }
            }()
            return Plan(tab: melody(style: style, pool: pool, roots: [0],
                                    cells: [(.q, 3), (.ee, 2), (.h, 1)], bars: 4, ending: 2, random: &random),
                        tempo: tempo(70, 90), key: style == .blues ? .aMinor : .eMinor, kind: .riff,
                        hint: "Low strings, first three frets: middle finger on fret 2, ring finger on fret 3.")
        case 4:
            let progressions: [[String]] = {
                switch style {
                case .folk: return [["G", "C"], ["C", "G"], ["G", "D"], ["D", "A"], ["G", "C", "D"], ["C", "G", "D"]]
                case .rock, .math: return [["Em", "C"], ["Em", "G"], ["Am", "Em"], ["Em", "D"], ["Em", "C", "D"]]
                case .blues: return [["A", "D"], ["D", "A"], ["Am", "Em"]]
                case .metal: return [["Em", "Am"], ["Am", "Em"], ["Em", "C"]]
                }
            }()
            let chords = random.pick(progressions)
            let order = chords.count == 2 ? [chords[0], chords[1], chords[0], chords[1]] : chords + [chords[0]]
            let bars = order.enumerated().map { index, chord -> String in
                if index == order.count - 1 { return "{\(chord)}w" }
                return random.pick(["{\(chord)}w", "{\(chord)}h {\(chord)}h", "{\(chord)} {\(chord)} {\(chord)} {\(chord)}",
                                    "{\(chord)}h {\(chord)} {\(chord)}"])
            }
            return Plan(tab: bars.joined(separator: " | "), tempo: tempo(60, 75), key: key(of: order[0]), kind: .chords,
                        hint: "Strum each chord downward and change right on the beat.")
        case 5:
            let waltz = style == .folk && random.chance(0.35)
            let progressions: [[String]] = {
                switch style {
                case .folk: return [["G", "C", "D", "G"], ["C", "G", "Am", "C"], ["D", "A", "G", "D"], ["G", "Em", "C", "D"]]
                case .rock, .math: return [["Em", "C", "G", "D"], ["Am", "C", "D", "Am"], ["Em", "D", "C", "Em"]]
                case .blues: return [["A", "D", "A", "E"], ["E", "A", "E", "A"], ["A", "A", "D", "E"]]
                case .metal: return [["Em", "C", "D", "Em"], ["Am", "Em", "C", "Em"]]
                }
            }()
            let order = random.pick(progressions)
            let bars = order.map { chord -> String in
                if waltz { return "{\(chord)} {\(chord)}e {\(chord)^}e {\(chord)}e {\(chord)^}e" }
                return random.pick([
                    Array(repeating: "{\(chord)}e {\(chord)^}e", count: 4).joined(separator: " "),
                    "{\(chord)} {\(chord)}e {\(chord)^}e -e {\(chord)^}e {\(chord)}e {\(chord)^}e",
                    "{\(chord)} {\(chord)}e {\(chord)^}e {\(chord)} {\(chord)}e {\(chord)^}e",
                ])
            }
            return Plan(tab: bars.joined(separator: " | "), tempo: tempo(70, 90), beatsPerBar: waltz ? 3 : 4,
                        key: key(of: order[0]), kind: .chords,
                        hint: "Keep your strumming hand moving down and up, even when you skip a strum.")
        case 6:
            return Plan(tab: powerRiff(style: style, heavy: style == .metal, random: &random), tempo: tempo(80, 100), key: .eMinor,
                        kind: .riff, hint: "Power chords: index finger on the low note, ring finger two frets higher on the next string.")
        case 7:
            return Plan(tab: "@5 " + melody(style: style, pool: pentatonicBox, roots: [0, 5, 10], cells: [(.ee, 4), (.q, 2), (.offbeat, 1), (.dottedQuarterEighth, 1)],
                                            bars: 4, ending: 2, random: &random),
                        tempo: tempo(70, 90), key: .aMinor, kind: .riff,
                        hint: "Pentatonic box at fret 5: index on 5, ring finger on 7, little finger on 8.")
        case 8:
            if style == .blues || style == .folk {
                let forms = [[5, 5, 4, 5], [5, 4, 5, 6], [6, 4, 5, 6], [5, 5, 6, 5]]
                let form = random.pick(forms)
                let walk = random.chance(0.5)
                let bars = form.map { low in walk ? walkingBar(low: low) : boogieBar(low: low) }
                return Plan(tab: "@2 " + bars.joined(separator: " | "), tempo: tempo(80, 100), key: .aMajor, kind: .riff,
                            hint: "Keep your index finger on fret 2 and reach fret 4 with your ring finger.")
            }
            return Plan(tab: "@5 " + melody(style: style, pool: bluesBox, roots: [0, 6, 12], cells: [(.ee, 4), (.q, 2), (.offbeat, 1)],
                                            bars: 4, ending: 2, random: &random),
                        tempo: tempo(80, 100), key: .aMinor, kind: .riff,
                        hint: "The blue notes (fret 6 on string 5, fret 8 on string 3) are passing notes: don't stay on them.")
        case 9:
            let folk = style == .folk || style == .blues
            let waltz = random.chance(0.4)
            let pool = folk ? notes("6:3 5:0 5:2 5:3 4:0 4:2 4:4 3:0 3:2 2:0 2:1 2:3 1:0 1:2 1:3")
                            : notes("5:0 5:2 5:3 4:0 4:2 4:3 3:0 3:2 2:0 2:1 2:3 1:0 1:1 1:3")
            return Plan(tab: melody(style: style, pool: pool, roots: folk ? [0, 7, 14] : [0, 7], cells: [(.ee, 3), (.q, 2), (.dottedQuarterEighth, 1)],
                                    bars: 4, beatsPerBar: waltz ? 3 : 4, ending: waltz ? 3 : 2, random: &random),
                        tempo: tempo(80, 100), beatsPerBar: waltz ? 3 : 4, key: folk ? .gMajor : .aMinor, kind: .riff,
                        hint: "Stay in first position and alternate down and up strokes on the eighth notes.")
        default:
            if style == .blues || style == .folk {
                return Plan(tab: "@5 " + melody(style: style, pool: pentatonicBox, roots: [0, 5, 10],
                                                cells: [(.sixteenths, 3), (.ee, 2), (.eighthTwoSixteenths, 1)],
                                                bars: 4, ending: 2, random: &random),
                            tempo: tempo(85, 105), key: .aMinor, kind: .riff,
                            hint: "Alternate picking strictly: down, up, down, up.")
            }
            return Plan(tab: powerRiff(style: style, heavy: true, sixteenths: true, random: &random), tempo: tempo(95, 120), key: .eMinor,
                        kind: .riff, hint: "Gallops are long-short-short: down, down, up. Keep the picking hand loose.")
        }
    }

    // MARK: - Pieces

    private struct Position {
        var string: Int
        var fret: Int
        var token: String { "\(string):\(fret)" }
        var midi: Int { Tuning.standard.open(string) + fret }
    }

    private static func notes(_ text: String) -> [Position] {
        text.split(separator: " ").map { item in
            let parts = item.split(separator: ":")
            return Position(string: Int(parts[0])!, fret: Int(parts[1])!)
        }
        .sorted { $0.midi < $1.midi }
    }

    /// A minor pentatonic, box 1 at fret 5, low to high. A is at 0, 5 and 10.
    private static let pentatonicBox = notes("6:5 6:8 5:5 5:7 4:5 4:7 3:5 3:7 2:5 2:8 1:5 1:8")
    /// The same box with the blue note (E♭). A is at 0, 6 and 12.
    private static let bluesBox = notes("6:5 6:8 5:5 5:6 5:7 4:5 4:7 3:5 3:7 3:8 2:5 2:8 1:5 1:8")

    private enum Cell {
        case q, h, ee, quarterRest, offbeat, dottedQuarterEighth, sixteenths, eighthTwoSixteenths

        /// Lengths in beats; negative lengths are rests.
        var steps: [Double] {
            switch self {
            case .q: return [1]
            case .h: return [2]
            case .ee: return [0.5, 0.5]
            case .quarterRest: return [-1]
            case .offbeat: return [-0.5, 0.5]
            case .dottedQuarterEighth: return [1.5, 0.5]
            case .sixteenths: return [0.25, 0.25, 0.25, 0.25]
            case .eighthTwoSixteenths: return [0.5, 0.25, 0.25]
            }
        }

        var length: Double { steps.reduce(0) { $0 + abs($1) } }
    }

    private static func suffix(_ length: Double) -> String {
        switch length {
        case 4: return "w"
        case 3: return "h."
        case 2: return "h"
        case 1.5: return "q."
        case 1: return "q"
        case 0.75: return "e."
        case 0.5: return "e"
        default: return "s"
        }
    }

    /// Rhythm for `beats` beats from the weighted cells.
    private static func rhythm(beats: Double, cells: [(Cell, Double)], random: inout SeededRandom) -> [Double] {
        var steps: [Double] = []
        var remaining = beats
        while remaining > 0.001 {
            let fitting = cells.filter { $0.0.length <= remaining + 0.001 }
            let cell = fitting.isEmpty ? Cell.q : random.weighted(fitting)
            let chosen = cell.length <= remaining + 0.001 ? cell : .q
            steps += chosen.steps
            remaining -= chosen.length
        }
        // A riff never starts with a rest.
        if let first = steps.first, first < 0 { steps[0] = -first }
        return steps
    }

    /// Single-note riff: a motif, its variation, the motif again and an ending on a root.
    private static func melody(style: RiffStyle, pool: [Position], roots: [Int], cells: [(Cell, Double)], bars: Int,
                               beatsPerBar: Int = 4, ending: Double, random: inout SeededRandom) -> String {
        let barLength = Double(beatsPerBar)
        var index = roots[0]

        func walk(_ steps: [Double], contour: [Int]) -> [String] {
            var tokens: [String] = []
            var noteNumber = 0
            var repeated = 0
            for step in steps {
                if step < 0 {
                    tokens.append("-" + suffix(-step))
                    continue
                }
                let contourStep = contour.isEmpty ? 0 : contour[noteNumber % contour.count]
                let randomStep = random.weighted([(-3, 0.7), (-2, 1.4), (-1, 2.5), (0, 1.0), (1, 2.5), (2, 1.4), (3, 0.7)])
                var delta = random.chance(0.62) ? contourStep : randomStep
                if delta == 0 && repeated >= 2 { delta = random.pick([-2, -1, 1, 2]) }
                index = min(max(index + delta, 0), pool.count - 1)
                repeated = delta == 0 ? repeated + 1 : 0
                tokens.append(pool[index].token + suffix(step))
                noteNumber += 1
            }
            return tokens
        }

        // Give each phrase its own rhythm and melodic contour. Earlier versions copied
        // the first bar almost verbatim and changed only its final note, making generations
        // feel like the same riff with a cosmetic ending change.
        let motifRhythm = rhythm(beats: barLength, cells: cells, random: &random)
        let contourSteps: [Int] = {
            switch style {
            case .folk: return [-2, -1, -1, 1, 1, 2]       // Mostly stepwise, singable movement.
            case .blues: return [-3, -2, -1, 1, 2, 3]     // Wider bends and bluesy call/response.
            case .rock: return [-3, -2, -1, 1, 2, 3, 4]   // Stronger leaps and hooks.
            case .metal: return [-5, -3, -2, 2, 3, 5]     // Angular, wider-register phrases.
            case .math: return [-4, -2, -1, 1, 3, 4]     // Less predictable directional changes.
            }
        }()
        let motifContour = (0..<8).map { _ in random.pick(contourSteps) }
        index = roots[0]
        let motif = walk(motifRhythm, contour: motifContour)

        let answerRhythm = rhythm(beats: barLength, cells: cells, random: &random)
        let answerContour = (0..<8).map { _ in random.pick(contourSteps) }
        index = min(max(roots[0] + random.pick([-3, -1, 1, 3]), 0), pool.count - 1)
        let answer = walk(answerRhythm, contour: answerContour)

        let variationRhythm = rhythm(beats: barLength, cells: cells, random: &random)
        let variationContour = (0..<8).map { _ in random.pick(contourSteps.reversed().map { -$0 }) }
        index = min(max(index + random.pick([-2, 2, 3]), 0), pool.count - 1)
        let variation = walk(variationRhythm, contour: variationContour)

        index = roots[0]
        let leadIn = walk(rhythm(beats: barLength - ending, cells: cells, random: &random),
                          contour: (0..<8).map { _ in random.pick(contourSteps) })
        let nearestRoot = roots.min { abs($0 - index) < abs($1 - index) }!
        let close = leadIn + [pool[nearestRoot].token + suffix(ending)]
        let body: [[String]] = bars <= 2 ? [motif] : [motif, answer, variation]
        return (body + [close]).map { $0.joined(separator: " ") }.joined(separator: " | ")
    }

    /// Chugs on the low E and power chords; with `sixteenths`, gallops and fast runs too.
    private static func powerRiff(style: RiffStyle, heavy: Bool, sixteenths: Bool = false, random: inout SeededRandom) -> String {
        let chords: [String] = {
            switch style {
            case .folk: return ["{G5}", "{C5}", "{D5}", "{G5}"]
            case .blues: return ["{A5}", "{D5}", "{E5}", "{A5}"]
            case .rock: return ["{G5}", "@5 [6:5 5:7]x @1", "{D5}", "{E5}"]
            case .metal: return ["{E5}", "{G5}", "{D5}", "{E5}"]
            case .math: return ["{A5}", "{C5}", "{D5}", "{E5}"]
            }
        }()
        func chord(_ value: String, _ length: String) -> String {
            value.contains("x") ? value.replacingOccurrences(of: "]x", with: "]\(length)") : value + length
        }
        let lowString = style == .folk || style == .blues ? 5 : style == .math ? 4 : 6
        let root = style == .blues ? 5 : style == .folk ? 3 : 0
        var beats: [(String, Double)] = [
            ("\(lowString):\(root)e \(lowString):\(root)e", heavy ? 4 : 2),
            ("\(lowString):\(root)e \(lowString):\(root + 2)e", 1.5),
            ("\(lowString):\(root)e \(lowString - 1):2e", 1),
        ]
        if sixteenths {
            beats += [("6:0e 6:0s 6:0s", 4), ("6:0s 6:0s 6:3s 6:0s", 2), ("5:0s 6:0s 5:2s 6:0s", 1)]
        }
        func bar() -> String {
            var parts: [String] = []
            var remaining = 4
            while remaining > 0 {
                if remaining >= 2 && random.chance(0.25) {
                    parts.append(chord(random.pick(chords), "h"))
                    remaining -= 2
                } else if random.chance(heavy ? 0.25 : 0.4) {
                    parts.append(chord(random.pick(chords), "q"))
                    remaining -= 1
                } else {
                    parts.append(random.weighted(beats))
                    remaining -= 1
                }
            }
            return parts.joined(separator: " ")
        }
        let a = bar(), b = bar()
        var closing: [String] = []
        for _ in 0..<2 { closing.append(random.weighted(beats)) }
        closing.append("{E5}h")
        return [a, b, a, closing.joined(separator: " ")].joined(separator: " | ")
    }

    private static func boogieBar(low: Int) -> String {
        let a = "[\(low):0 \(low - 1):2]e", b = "[\(low):0 \(low - 1):4]e"
        return [a, a, b, b, a, a, b, b].joined(separator: " ")
    }

    private static func walkingBar(low: Int) -> String {
        "\(low):0e \(low):4e \(low - 1):2e \(low - 1):4e \(low - 1):5e \(low - 1):4e \(low - 1):2e \(low):4e"
    }

    private static func key(of chord: String) -> LessonKey {
        switch chord {
        case "Em": return .eMinor
        case "Am": return .aMinor
        case "G": return .gMajor
        case "D": return .dMajor
        case "A", "E": return .aMajor
        default: return .cMajor
        }
    }

    private static func name(style: RiffStyle, random: inout SeededRandom) -> String {
        let adjectives = ["Rusty", "Midnight", "Electric", "Lonesome", "Neon", "Dusty", "Wild", "Silver", "Thunder",
                          "Velvet", "Crooked", "Burning", "Restless", "Golden", "Shadow", "Iron", "Copper", "Lucky"]
        let nouns: [String] = {
            switch style {
            case .rock: return ["Highway", "Engine", "Riot", "Machine", "Stomp", "Rider", "Garage", "Motor"]
            case .blues: return ["Shuffle", "Crossroads", "Rain", "Train", "Porch", "Moan", "Delta", "Boogie"]
            case .folk: return ["River", "Meadow", "Lantern", "Harbor", "Morning", "Waltz", "Valley", "Ballad"]
            case .metal: return ["Anvil", "Storm", "Forge", "Fury", "Dragon", "Avalanche", "Blade", "Inferno"]
            case .math: return ["Theorem", "Paradox", "Polygon", "Fractal", "Equation", "Prime", "Abacus", "Tangent"]
            }
        }()
        return "\(random.pick(adjectives)) \(random.pick(nouns))"
    }
}

private extension RiffStyle {
    var hashSeed: Int {
        switch self {
        case .rock: return 11
        case .blues: return 23
        case .folk: return 37
        case .metal: return 53
        case .math: return 71
        }
    }
}

/// A new riff every day, matched to the player's level. It comes from the date itself, so it
/// appears without a server and stays the same all day.
enum DailyChallenge {
    /// "2026-12-21" for the day `date` falls on in `calendar`'s time zone.
    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// When the next challenge appears: the start of the next day.
    static func nextRelease(after date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(86_400)
    }

    /// The challenge for a day at a level.
    static func make(dayKey: String, level: Int) -> GeneratedRiff {
        let seed = stableHash(dayKey)
        // Odd time joins in once the course has taught it.
        let styles = RiffStyle.allCases.filter { $0 != .math || level >= 14 }
        let style = styles[Int(seed % UInt64(styles.count))]
        let riff = RiffGenerator.make(level: level, style: style, seed: seed)
        let source = riff.lesson
        let lesson = Lesson(id: "daily-\(dayKey)-\(riff.level)", title: source.title,
                            summary: "Today's level \(riff.level) \(style.rawValue) challenge.",
                            kind: source.kind, steps: source.steps, tip: source.tip, tempo: source.tempo,
                            beatsPerBar: source.beatsPerBar, tab: source.tab, position: source.position,
                            repeats: source.repeats, key: source.key)
        return GeneratedRiff(lesson: lesson, level: riff.level, style: style, seed: seed)
    }

    /// The day before `key` ("2026-03-01" → "2026-02-28"), or nil if it isn't a day key.
    static func dayKey(before key: String) -> String? {
        shifted(key, by: -1)
    }

    static func shifted(_ key: String, by days: Int) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let moved = calendar.date(byAdding: .day, value: days, to: date) else { return nil }
        return dayKey(for: moved, calendar: calendar)
    }

    /// FNV-1a: the same on every device and every launch, unlike `hashValue`.
    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

/// Seeded random numbers (SplitMix64), so generated riffs can be made again exactly.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 ..< 1.
    mutating func double() -> Double { Double(next() >> 11) / Double(UInt64(1) << 53) }

    mutating func int(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.count))
    }

    mutating func chance(_ probability: Double) -> Bool { double() < probability }

    mutating func pick<T>(_ items: [T]) -> T { items[int(0...(items.count - 1))] }

    mutating func weighted<T>(_ items: [(T, Double)]) -> T {
        let total = items.reduce(0) { $0 + $1.1 }
        var target = double() * total
        for item in items {
            target -= item.1
            if target < 0 { return item.0 }
        }
        return items[items.count - 1].0
    }
}
