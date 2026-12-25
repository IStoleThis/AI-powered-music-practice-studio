import Foundation

/// Riffs beyond level 10. Each level has its own way of building bars, from what that level teaches:
/// legato runs, bends, odd time, taps, sweeps, polyrhythms and so on up to all of it at once.
extension RiffGenerator {
    static func writeAdvancedPlan(level: Int, style: RiffStyle, random: inout SeededRandom) -> Plan {
        var plan = basicPlan(level: level, style: style, random: &random)
        if style == .math, let shortened = everySecondBarShortened(plan.tab) {
            plan.tab = shortened
            plan.hint += " Every second bar is cut short."
        }
        return plan
    }

    private static func basicPlan(level: Int, style: RiffStyle, random: inout SeededRandom) -> Plan {
        switch level {
        case 11: return legato(style, random: &random)
        case 12: return bends(style, random: &random)
        case 13: return fastPicking(style, random: &random)
        case 14: return oddTime(style, random: &random)
        case 15: return colors(style, random: &random)
        case 16: return tapping(style, random: &random)
        case 17: return changingBars(style, random: &random)
        case 18: return sweeps(style, random: &random)
        case 19: return polyrhythm(style, random: &random)
        case 20: return showpiece(style, random: &random)
        case 21: return shred(style, random: &random)
        case 22: return sixteenthMeters(style, random: &random)
        case 23: return twoHands(style, random: &random)
        case 24: return virtuoso(style, random: &random)
        default: return godMode(style: style, random: &random)
        }
    }

    // MARK: - Helpers

    /// Takes the end off every second bar (but not the last): half a beat where the notes allow it,
    /// otherwise a whole one. 4/4 and 7/8 take turns then. Nil when the tab has odd time already.
    static func everySecondBarShortened(_ tab: String) -> String? {
        guard let piece = try? TabScript.parse(tab), piece.meters.allSatisfy({ $0.unit == 4 }) else { return nil }
        let bars = tab.components(separatedBy: " | ")
        guard bars.count == piece.barCount, bars.count > 2 else { return nil }
        var result: [String] = []
        for (index, bar) in bars.enumerated() {
            // Every bar says its own time signature from here on.
            let tokens = TabScript.tokenize(bar).filter { $0.hasPrefix("@") || TabScript.length(of: $0) != nil }
            let count = piece.bars[index].meter.count
            var written = "\(count)/4 " + tokens.joined(separator: " ")
            if index % 2 == 1, index < bars.count - 1 {
                for cut in [0.5, 1, 2] where cut < Double(count) {
                    var kept = tokens, removed = 0.0
                    while removed < cut - 0.001, let last = kept.popLast() { removed += TabScript.length(of: last) ?? 0 }
                    if abs(removed - cut) < 0.001 {
                        let meter = cut == 0.5 ? "\(2 * count - 1)/8" : "\(count - Int(cut))/4"
                        written = meter + " " + kept.joined(separator: " ")
                        break
                    }
                }
            }
            result.append(written)
        }
        return result.joined(separator: " | ")
    }

    /// Chords that follow each other well, starting from one of `starts`.
    private static func progression(_ count: Int, starts: [String], moves: [String: [String]],
                                    random: inout SeededRandom) -> [String] {
        var chords = [random.pick(starts)]
        while chords.count < count { chords.append(random.pick(moves[chords.last!]!)) }
        return chords
    }

    private static func tempo(_ range: ClosedRange<Int>, _ random: inout SeededRandom) -> Int {
        range.lowerBound + 2 * random.int(0...((range.upperBound - range.lowerBound) / 2))
    }

    /// A pentatonic box: two frets on every string, thickest string first.
    private struct Box {
        let rows: [(string: Int, low: Int, high: Int)]
        let position: Int
        let key: LessonKey
        /// Where a phrase comes to rest.
        let root: String

        /// E minor with open strings.
        static let open = Box(rows: [(6, 0, 3), (5, 0, 2), (4, 0, 2), (3, 0, 2), (2, 0, 3), (1, 0, 3)],
                              position: 1, key: .eMinor, root: "4:2")

        /// The box with the index finger at a fret: A minor at 5.
        static func at(_ fret: Int) -> Box {
            Box(rows: [(6, 0, 3), (5, 0, 2), (4, 0, 2), (3, 0, 2), (2, 0, 3), (1, 0, 3)].map { ($0.0, $0.1 + fret, $0.2 + fret) },
                position: fret, key: LessonKey(tonic: (4 + fret) % 12, isMinor: true), root: "4:\(fret + 2)")
        }

        /// All twelve notes, from low to high.
        var notes: [String] { rows.flatMap { ["\($0.string):\($0.low)", "\($0.string):\($0.high)"] } }
    }

    private static func box(for style: RiffStyle, random: inout SeededRandom) -> Box {
        switch style {
        case .folk, .math: return .open
        case .metal: return .at(12)
        case .rock, .blues: return .at(random.pick([3, 5, 5, 7]))
        }
    }

    /// Moves every fretted note of a tab up or down the neck. For tabs without open strings.
    private static func moved(_ tab: String, by frets: Int) -> String {
        guard frets != 0 else { return tab }
        var result = ""
        var digits = ""
        var isFret = false
        func flush() {
            if !digits.isEmpty { result += "\(Int(digits)! + frets)" }
            digits = ""
            isFret = false
        }
        for character in tab {
            if isFret, character.isNumber {
                digits.append(character)
            } else {
                flush()
                result.append(character)
                isFret = character == ":" || character == "@"
            }
        }
        flush()
        return result
    }

    private static func bars(_ list: [String]) -> String { list.joined(separator: " | ") }
    private static func sixteenths(_ notes: String) -> String {
        notes.split(separator: " ").map { $0 + "s" }.joined(separator: " ")
    }

    // MARK: - Advanced

    private static func legato(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let box = box(for: style, random: &random)
        func bar(beats: Int, random: inout SeededRandom) -> String {
            var row = random.int(1...4)
            var parts: [String] = []
            for _ in 0..<beats {
                let (string, low, high) = box.rows[row]
                let below = box.rows[row - 1]
                if style == .blues {
                    parts.append(random.pick(["\(string):\(low)e3 h\(string):\(high)e3 h\(string):\(low)e3",
                                              "\(string):\(high)e3 h\(string):\(low)e3 \(below.string):\(below.high)e3"]))
                } else {
                    parts.append(random.pick(["\(string):\(low)e h\(string):\(high)e", "\(string):\(high)e h\(string):\(low)e",
                                              "\(string):\(low)s h\(string):\(high)s h\(string):\(low)e",
                                              "\(string):\(high)s h\(string):\(low)s \(below.string):\(below.high)e"]))
                }
                row = min(max(row + random.pick([-1, -1, 1, 1, 2]), 1), 5)
            }
            return parts.joined(separator: " ")
        }
        let motif = bar(beats: 4, random: &random)
        let answer = bar(beats: 4, random: &random)
        let tab = bars([motif, answer, motif, bar(beats: 2, random: &random) + " \(box.root)h"])
        return Plan(tab: tab, tempo: tempo(76...96, &random), key: box.key, kind: .riff,
                    hint: "Pick the first note on each string and let the fretting hand sound the rest.",
                    position: box.position)
    }

    /// Phrases for the box at fret 5, four beats each.
    private static let bendLicks = [
        "2:5 b3:7/3 2:5e3 h2:8e3 h2:5e3 v3:7/3", "r3:7/3 3:5e3 4:7e3 h4:5e3 v4:7/3h",
        "1:8e3 h1:5e3 2:8e3 2:5e3 h2:8e3 h2:5e3 b3:7/3h", "b2:8/3 2:5e 3:7e 3:5e h3:7e v3:5",
        "-e 1:5e b2:8/3 2:5e h2:8e h2:5e 3:7e", "j3:7/3 3:5e 4:7e r3:7/3h",
        "4:5e h4:7e 3:5e h3:7e b3:7/3 2:5", "1:5e 1:8e h1:5e 2:8e b2:8/3 v1:5",
        "3:5e h3:7e h3:5e 4:7e j3:5/1 v4:7/3", "2:8/3e h2:5e 3:7/3e 2:5e b3:7/3h",
    ]
    private static let bendEndings = [
        "3:7e h3:5e 4:7e h4:5e v4:7/3h", "r3:7/3 3:5e 4:7e v4:7/3h",
        "5:7e 4:5e h4:7e 3:5e v4:7/3h", "2:5e 3:7e h3:5e 4:7e v4:7/3h",
    ]

    private static func bends(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let shift = style == .metal ? 7 : random.pick([-2, 0, 0, 2])
        var licks: [String] = []
        while licks.count < 3 {
            let lick = random.pick(bendLicks)
            if !licks.contains(lick) { licks.append(lick) }
        }
        let tab = moved(bars(licks + [random.pick(bendEndings)]), by: shift)
        let speed: ClosedRange<Int> = style == .blues || style == .folk ? 60...76 : 74...96
        return Plan(tab: tab, tempo: tempo(speed, &random), key: LessonKey(tonic: (9 + shift + 12) % 12, isMinor: true),
                    kind: .riff, hint: "Bend up to the note you hear in your head, and let the long notes shake.",
                    position: 5 + shift)
    }

    /// Groups of four sixteenths climbing up or down through a box.
    private static func sequence(_ notes: [String], beats: Int, random: inout SeededRandom) -> String {
        let shape = random.pick([[0, 1, 2, 3], [0, 1, 2, 1], [0, 2, 1, 3], [3, 2, 1, 0]])
        let isUp = random.chance(0.5)
        var start = isUp ? random.int(0...2) : notes.count - 4 - random.int(0...2)
        var result: [String] = []
        for _ in 0..<beats {
            result += shape.map { notes[start + (isUp ? $0 : 3 - $0)] + "s" }
            start = min(max(start + (isUp ? random.int(1...2) : -random.int(1...2)), 0), notes.count - 4)
        }
        return result.joined(separator: " ")
    }

    private static func fastPicking(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let box = style == .folk ? Box.open : box(for: style == .math ? .rock : style, random: &random)
        let motif = sequence(box.notes, beats: 4, random: &random)
        let tab = bars([motif, sequence(box.notes, beats: 4, random: &random), motif,
                        sequence(box.notes, beats: 2, random: &random) + " \(box.root)h"])
        return Plan(tab: tab, tempo: tempo(76...96, &random), key: box.key, kind: .riff,
                    hint: "Strict alternate picking: down, up, down, up, whatever the strings do.", position: box.position)
    }

    /// Eighth notes with an accent at the start of every group.
    private static func groupedBar(_ groups: [Int], anchor: String, pool: [String], length: String,
                                   mute: Bool = false, random: inout SeededRandom) -> [String] {
        var tokens: [String] = []
        for (index, group) in groups.enumerated() {
            for offset in 0..<group {
                if offset == 0 {
                    tokens.append("a" + (index == 0 || random.chance(0.4) ? anchor : random.pick(pool)) + length)
                } else {
                    let isAnchor = random.chance(0.55)
                    tokens.append((mute && isAnchor ? "m" : "") + (isAnchor ? anchor : random.pick(pool)) + length)
                }
            }
        }
        return tokens
    }

    private static func written(_ meter: (name: String, groups: [Int])) -> String {
        meter.name + "=" + meter.groups.map(String.init).joined(separator: "+")
    }

    private static func oddTime(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let meters: [(name: String, groups: [Int])] = [
            ("7/8", [2, 2, 3]), ("7/8", [3, 2, 2]), ("5/8", [3, 2]), ("9/8", [2, 2, 2, 3]), ("10/8", [3, 3, 2, 2]),
        ]
        let meter = random.pick(meters)
        let isBright = style == .folk
        let pool = isBright ? ["3:0", "3:2", "2:0", "2:1", "2:3", "1:0"] : style == .blues ? ["5:3", "4:0", "4:2", "5:0"] : ["6:3", "5:0", "5:2", "5:3", "4:0", "4:2"]
        let anchor = isBright ? "4:0" : style == .blues ? "5:0" : "6:0"
        let motif = groupedBar(meter.groups, anchor: anchor, pool: pool, length: "e", random: &random)
        var answer = motif
        let last = meter.groups.last!
        answer.replaceSubrange((answer.count - last)..., with: groupedBar([last], anchor: anchor, pool: pool, length: "e", random: &random))
        let chords = isBright ? ["{D}", "{G}", "{C}", "{Em}"] : style == .blues ? ["{A5}", "{C5}", "{D5}"] : ["{E5}", "{G5}", "{A5}", "{D5}"]
        let ending = meter.groups.map { random.pick(chords) + ($0 == 3 ? "q." : "q") }
        let tab = written(meter) + " " + bars([motif, answer, motif, ending].map { $0.joined(separator: " ") })
        return Plan(tab: tab, tempo: tempo(92...120, &random), key: isBright ? .gMajor : style == .blues ? .aMinor : .eMinor, kind: .riff,
                    hint: "Count the groups, \(meter.groups.map(String.init).joined(separator: "+")), and lean on every orange note.")
    }

    /// Bass note and three thin strings, for rolling.
    private static let rollChords = [
        "C": "5:3/3 3:0 2:1/1 1:0", "Am": "5:0 3:2/3 2:1/1 1:0", "F": "4:3/3 3:2/2 2:1/1 1:1/1", "Dm": "4:0 3:2/2 2:3/3 1:1/1",
        "Em": "6:0 3:0 2:0 1:0", "G": "6:3/3 3:0 2:0 1:3/4", "D": "4:0 3:2/1 2:3/3 1:2/2", "E": "6:0 3:1/1 2:0 1:0",
        "A7": "5:0 3:0 2:2/2 1:0", "D7": "4:0 3:2/2 2:1/1 1:2/3", "G/B": "5:2/1 3:0 2:0 1:3/4", "Am/G": "6:3/4 3:2/3 2:1/1 1:0",
    ]

    private static func colors(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        if style == .metal {
            func beat(_ random: inout SeededRandom) -> String {
                random.pick(["m6:0e m6:0s m6:0s", "a{G5}e m6:0s m6:0s", "a{A5}e m6:0e", "m6:0s m6:0s m6:0s m6:0s", "a{D5}e a{A5}e"])
            }
            func bar(_ random: inout SeededRandom) -> String { (0..<4).map { _ in beat(&random) }.joined(separator: " ") }
            let riff = bar(&random)
            return Plan(tab: bars([riff, bar(&random), riff, beat(&random) + " " + beat(&random) + " a{E5}h"]),
                        tempo: tempo(92...116, &random), key: .eMinor, kind: .riff,
                        hint: "P.M.: keep the edge of your picking hand on the strings, and lift it for the chords.")
        }
        let progressions: [[String]] = style == .blues
            ? [["A7", "D7", "A7", "E"], ["Am", "Dm", "Am", "E"]]
            : [["C", "G/B", "Am", "Am/G"], ["Am", "F", "C", "G"], ["Em", "C", "G", "D"], ["C", "Am", "F", "G"], ["G", "Em", "C", "D"], ["Am", "Am/G", "F", "E"]]
        let progression = random.pick(progressions)
        let order = random.pick([[0, 1, 2, 3, 2, 1, 3, 2], [0, 2, 1, 3, 2, 1, 3, 1], [0, 3, 2, 1, 2, 3, 2, 1], [0, 1, 3, 2, 1, 3, 2, 1]])
        let rolled = progression.map { name -> String in
            let strings = rollChords[name]!.split(separator: " ")
            return Array(repeating: order.map { "l\(strings[$0])s" }.joined(separator: " "), count: 2).joined(separator: " ")
        }
        let bells = random.pick(["[n4:12 n3:12 n2:12]w", "[n4:12 n3:12 n2:12]h [n4:7 n3:7 n2:7]h"])
        let key: LessonKey = progression.contains("A7") ? .aMajor : progression.contains("E") ? .aMinor : progression.contains("D") ? .gMajor : .cMajor
        return Plan(tab: bars(rolled + [bells]), tempo: tempo(66...84, &random), key: key, kind: .riff,
                    hint: "Hold each chord and let it ring. The last bar is harmonics: touch, don't press.")
    }

    // MARK: - Master

    /// Notes on string 1 for the left hand (low, high) and the tap above them.
    private static let tapShapes: [String: (low: Int, high: Int, tap: Int)] = [
        "Am": (5, 8, 12), "C": (3, 8, 12), "Dm": (5, 10, 13), "Em": (3, 7, 12), "F": (5, 8, 13), "G": (7, 10, 15), "A": (8, 12, 17),
    ]

    private static let tapMoves = [
        "Am": ["F", "G", "C", "Dm", "Em"], "C": ["G", "Am", "Dm", "Em"], "Dm": ["Am", "F", "G"], "Em": ["F", "Am", "C"],
        "F": ["G", "Am", "Dm"], "G": ["Am", "A", "F", "Em"], "A": ["G", "F", "Am"],
    ]

    private static func tappedBeat(_ name: String, order: Int) -> String {
        let shape = tapShapes[name]!
        let low = "h1:\(shape.low)/1e3", high = "h1:\(shape.high)/4e3", tap = "t1:\(shape.tap)e3"
        return order == 0 ? "\(tap) \(low) \(high)" : "\(tap) \(high) \(low)"
    }

    private static func tapping(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let starts: [String] = style == .folk ? ["C", "C", "F", "G"] : style == .blues ? ["Am", "Dm", "Em"] : style == .metal ? ["Em", "Am"] : style == .rock ? ["Am", "Em", "G"] : ["Am", "Dm", "F"]
        let chords = progression(4, starts: starts, moves: tapMoves, random: &random)
        let order = random.int(0...1)
        let half = random.chance(0.4)
        var list = chords.enumerated().map { index, name -> String in
            let second = half ? chords[(index + 1) % chords.count] : name
            return [name, name, second, second].map { tappedBeat($0, order: order) }.joined(separator: " ")
        }
        let last = chords.last!
        list[3] = [last, last].map { tappedBeat($0, order: order) }.joined(separator: " ") + " v1:\(tapShapes[last]!.low)/1h"
        return Plan(tab: bars(list), tempo: tempo(84...108, &random), key: .aMinor, kind: .riff,
                    hint: "Tap with your picking hand (T), then let the fretting hand pull off and hammer on.")
    }

    /// Five-note chords that ring, lowest string first.
    private static let ringingShapes: [[String]] = [
        ["5:0", "4:6/2", "3:6/3", "2:5/1", "1:0"], ["5:5/2", "4:4/1", "3:6/4", "2:5/3", "1:0"], ["6:2/1", "4:2/2", "3:2/3", "2:0", "1:0"],
        ["6:0", "5:2/1", "4:4/3", "2:0", "1:0"], ["5:4/1", "4:6/3", "3:4/1", "2:5/2", "1:4/1"], ["5:2/1", "4:4/3", "3:2/1", "2:3/2", "1:2/1"],
    ]

    private static func changingBars(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let lengths = random.pick([[7, 7, 7, 5], [7, 5, 7, 8], [5, 5, 5, 7], [6, 7, 6, 5], [7, 8, 7, 6], [9, 7, 9, 5]])
        let groups = [5: [3, 2], 6: [3, 3], 7: [2, 2, 3], 8: [3, 3, 2], 9: [2, 2, 2, 3]]
        if style == .rock || style == .metal {
            let pool = ["6:3", "5:0", "5:2", "5:3", "4:0", "4:2"]
            let list = lengths.map { length -> String in
                written((name: "\(length)/8", groups: groups[length]!)) + " "
                    + groupedBar(groups[length]!, anchor: "6:0", pool: pool, length: "e", mute: style == .metal, random: &random).joined(separator: " ")
            }
            return Plan(tab: bars(list), tempo: tempo(100...124, &random), key: .eMinor, kind: .riff,
                        hint: "Every bar has its own length: \(lengths.map(String.init).joined(separator: ", ")) eighths. The accents show the way.")
        }
        let wave = random.pick([[0, 1, 2, 3, 4, 3, 2, 1, 2], [0, 2, 1, 3, 2, 4, 3, 1, 2], [0, 3, 2, 4, 3, 2, 4, 3, 1], [0, 1, 3, 2, 4, 3, 2, 4, 3]])
        var shapes: [Int] = []
        while shapes.count < lengths.count {
            let next = random.int(0...(ringingShapes.count - 1))
            if shapes.last != next { shapes.append(next) }
        }
        let list = zip(lengths, shapes).map { length, shape in
            "\(length)/8 " + wave.prefix(length).enumerated().map { ($0.offset == 0 ? "al" : "l") + ringingShapes[shape][$0.element] + "e" }.joined(separator: " ")
        }
        return Plan(tab: bars(list), tempo: tempo(96...120, &random), key: .aMajor, kind: .riff,
                    hint: "Hold each chord for its bar and let it shimmer. The bars are \(lengths.map(String.init).joined(separator: ", ")) eighths long.")
    }

    /// Three strings and a hammer-on, for one sweep up and down per beat.
    private static let sweepShapes: [String: [String]] = [
        "Am": ["5/1", "5/1", "5/1", "8/4"], "F": ["5/1", "6/2", "5/1", "8/4"], "G": ["7/1", "8/2", "7/1", "10/4"], "C": ["9/2", "8/1", "8/1", "12/4"],
        "Dm": ["7/3", "6/2", "5/1", "10/4"], "Em": ["9/3", "8/2", "7/1", "12/4"], "E": ["4/1", "5/2", "4/1", "7/4"],
    ]

    private static func sweep(_ name: String, length: String) -> String {
        let shape = sweepShapes[name]!
        return "d3:\(shape[0])\(length) d2:\(shape[1])\(length) d1:\(shape[2])\(length) h1:\(shape[3])\(length) h1:\(shape[2])\(length) u2:\(shape[1])\(length)"
    }

    private static let sweepMoves = [
        "Am": ["F", "Dm", "G", "Em"], "F": ["G", "Am", "Dm", "E"], "G": ["Am", "C", "Em", "F"], "C": ["G", "Em", "Dm"],
        "Dm": ["E", "Am", "F", "G"], "Em": ["F", "Am", "C", "G"], "E": ["Am", "F"],
    ]

    private static func sweeps(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let starts: [String] = style == .folk ? ["C", "F", "G"] : style == .blues ? ["Am", "Dm", "E"] : style == .metal ? ["Em", "E"] : style == .rock ? ["Am", "G", "Em"] : ["Dm", "Am", "F"]
        let chords = progression(6, starts: starts, moves: sweepMoves, random: &random) + ["E"]
        let list = chords.map { sweep($0, length: "s6") + " " + sweep($0, length: "s6") }
        return Plan(tab: "2/4 " + bars(list + ["v1:5/1h"]), tempo: tempo(56...72, &random), key: .aMinor, kind: .riff,
                    hint: "One down-stroke through three strings, hammer, pull, one up-stroke. Never let two notes ring together.",
                    position: 5)
    }

    /// Sixteenths split into odd groups, each starting with a chord (or first with the open string,
    /// which gives the hand time to get there).
    private static func accents(_ groups: [Int], opening: String = "a{E5}s", random: inout SeededRandom) -> String {
        var tokens: [String] = []
        for (index, group) in groups.enumerated() {
            tokens.append(index == 0 ? opening : random.pick(["a{G5}s", "a{A5}s", "a{E5}s", "a{D5}s", "a{C5}s"]))
            tokens += Array(repeating: "m6:0s", count: group - 1)
        }
        return tokens.joined(separator: " ")
    }

    private static let oddSplits = [[3, 3, 3, 3, 2, 2], [5, 5, 3, 3], [3, 3, 5, 5], [7, 7, 2], [5, 3, 5, 3], [3, 5, 3, 5], [5, 5, 6], [7, 3, 3, 3], [3, 3, 3, 7]]

    private static func fives(random: inout SeededRandom) -> String {
        let notes = Box.at(7).notes.map { $0 == "2:7" ? "2:8" : $0 }   // E minor from fret 7
        let start = random.int(2...4)
        let up = (0..<5).map { notes[start + $0] + "s5" }.joined(separator: " ")
        let more = (0..<5).map { notes[start + 2 + $0] + "s5" }.joined(separator: " ")
        return up + " " + more
    }

    private static func polyrhythm(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        if style == .folk || style == .blues || (style == .math && random.chance(0.5)) {
            // Three against two: the melody in triplets over the bass's two.
            let basses = ["C": "5:3/3", "Am": "5:0", "F": "4:3/3", "G": "6:3/3", "Dm": "4:0", "Em": "6:0"]
            let melody = ["3:0", "2:0", "2:1/1", "2:3/4", "1:0"]
            let chords = random.pick([["Am", "F", "C", "G"], ["C", "Am", "F", "G"], ["Dm", "Am", "F", "C"], ["Em", "C", "G", "Am"]])
            var index = 2
            func step(_ random: inout SeededRandom) -> String {
                index = min(max(index + random.pick([-1, -1, 1, 1, 2, -2]), 0), melody.count - 1)
                return melody[index]
            }
            let list = chords.map { name -> String in
                let bass = basses[name]!
                func half(_ random: inout SeededRandom) -> String {
                    "[l\(bass) \(step(&random))]q3 \(step(&random))e3 l\(bass)e3 \(step(&random))q3"
                }
                return half(&random) + " " + half(&random)
            }
            return Plan(tab: bars(list), tempo: tempo(66...84, &random), key: .cMajor, kind: .riff,
                        hint: "\u{201C}Not dif-fi-cult\u{201D}: both, finger, thumb, finger. Three notes on top of two.")
        }
        let first = accents(random.pick(oddSplits), random: &random)
        let list = [first, accents(random.pick(oddSplits), random: &random), first, accents([5, 3], random: &random) + " a{E5}h"]
        return Plan(tab: bars(list), tempo: tempo(84...104, &random), key: .eMinor, kind: .riff,
                    hint: "The sixteenths never stop. Only the chords jump around: threes, fives and sevens against the beat.")
    }

    private static func showpiece(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let first = accents(random.pick(oddSplits), opening: style == .folk ? "a{C5}s" : style == .blues ? "a{A5}s" : style == .metal ? "a{E5}s" : "a{G5}s", random: &random)
        let tapOptions: [[String]] = style == .folk ? [["C", "G"], ["F", "C"], ["G", "Am"]] : style == .blues ? [["Am", "Dm"], ["Am", "Em"], ["Dm", "Am"]] : style == .metal ? [["Em", "Am"], ["Em", "C"]] : [["Em", "C"], ["Am", "Em"], ["G", "Em"], ["C", "G"]]
        let taps = random.pick(tapOptions)
        let tapped = taps.flatMap { [$0, $0] }.map { tappedBeat($0, order: 0) }.joined(separator: " ")
        let chords = random.pick([["Em", "C"], ["Am", "Em"], ["C", "G"], ["G", "Em"]])
        let swept = chords.map { sweep($0, length: "s6") + " " + sweep($0, length: "s6") }
        let tab = "4/4 \(first) | \(tapped) | 2/4 \(swept[0]) | \(swept[1]) | 4/4 \(accents([3, 5], opening: "a6:0s", random: &random)) a{E5}h"
        return Plan(tab: tab, tempo: tempo(64...80, &random), key: .eMinor, kind: .riff,
                    hint: "Accents, taps and sweeps, one bar of each. Practice the jumps between them.")
    }

    // MARK: - God

    /// Three notes on every string of a major scale, for its first position at fret 3 (G).
    private static let threeUp = ["6:3/1", "6:5/2", "6:7/4", "5:3/1", "5:5/2", "5:7/4", "4:4/1", "4:5/2", "4:7/4",
                                  "3:4/1", "3:5/2", "3:7/4", "2:5/1", "2:7/3", "2:8/4", "1:5/1", "1:7/3", "1:8/4"]

    private static func shred(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let shift = random.pick([0, 2, 4, 5])
        let key = LessonKey(tonic: (7 + shift) % 12, isMinor: false)
        if style == .metal || style == .rock || style == .math {
            // Sixteenths in groups that keep turning back.
            func run(from start: Int, up: Bool, beats: Int) -> String {
                (0..<beats).flatMap { beat -> [String] in
                    let base = start + (up ? beat * 3 : -beat * 3)
                    return (up ? [0, 1, 2, 3] : [0, -1, -2, -3]).map { threeUp[min(max(base + $0, 0), 17)] + "s" }
                }.joined(separator: " ")
            }
            let up = run(from: random.int(0...2), up: true, beats: 4)
            let down = run(from: 17 - random.int(0...2), up: false, beats: 4)
            let list = random.chance(0.5) ? [up, down] : [down, up]
            let ending = run(from: 14, up: false, beats: 2) + " v4:5/2h"
            return Plan(tab: moved(bars(list + [list[0], ending]), by: shift), tempo: tempo(104...132, &random), key: key, kind: .riff,
                        hint: "Three notes per string, strict alternate picking. Relax the arm: the wrist does it all.", position: 3 + shift)
        }
        // Sextuplets up and down, mostly hammered and pulled.
        func six(_ indexes: [Int]) -> String {
            var last = ""
            return indexes.map { index -> String in
                let note = threeUp[index]
                let string = String(note.prefix(1))
                defer { last = string }
                return (string == last ? "h" : "") + note + "s6"
            }.joined(separator: " ")
        }
        let offset = 3 * random.int(0...1)
        let up = six(Array(offset..<(offset + 12)))
        let down = six(Array((offset..<(offset + 12)).reversed()))
        let list = random.chance(0.5) ? [up, down, up] : [down, up, down]
        return Plan(tab: "2/4 " + moved(bars(list + ["v4:5/2h"]), by: shift), tempo: tempo(72...92, &random), key: key, kind: .riff,
                    hint: "Pick once per string, then hammer or pull the other two. Six even notes on every click.", position: 3 + shift)
    }

    private static let sixteenthMeters: [(name: String, groups: [Int])] = [
        ("7/16", [2, 2, 3]), ("9/16", [2, 2, 2, 3]), ("11/16", [3, 3, 3, 2]), ("11/16", [4, 4, 3]), ("13/16", [4, 4, 3, 2]), ("15/16", [4, 4, 4, 3]),
        ("10/16", [3, 3, 2, 2]), ("13/16", [3, 3, 3, 2, 2]),
    ]

    private static func lowBar(_ meter: (name: String, groups: [Int]), style: RiffStyle, random: inout SeededRandom) -> String {
        let anchor = style == .folk ? "5:3" : style == .blues ? "5:0" : style == .metal ? "6:0" : style == .rock ? "6:3" : "6:0"
        let pool = style == .folk ? ["5:3", "4:0", "4:2", "3:0"] : style == .blues ? ["5:0", "5:3", "4:0", "4:2"] : style == .metal ? ["6:0", "6:3", "5:0", "5:2", "4:0"] : ["6:0", "6:3", "5:0", "5:2", "5:3", "4:0", "4:2"]
        return "@1 " + written(meter) + " " + groupedBar(meter.groups, anchor: anchor, pool: pool, length: "s", random: &random)
            .joined(separator: " ")
    }

    private static func sixteenthMeters(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let list: [String]
        if random.chance(0.5) {
            // One meter, looped until it grooves.
            let meter = random.pick(sixteenthMeters)
            let riff = lowBar(meter, style: style, random: &random)
            list = [riff, lowBar(meter, style: style, random: &random), riff, lowBar(meter, style: style, random: &random)]
        } else {
            list = (0..<4).map { _ in lowBar(random.pick(sixteenthMeters), style: style, random: &random) }
        }
        return Plan(tab: bars(list + ["4/4 a{E5}e a{E5}e a{G5} a{E5}h"]), tempo: tempo(76...96, &random), key: .eMinor, kind: .riff,
                    hint: "The sixteenth note is your clock. Follow the orange notes and let the bar lines fall where they want.")
    }

    /// A left hand of root and octave (or fifth), and three notes for the right hand to tap.
    private static let twoHandShapes: [String: [String]] = [
        "Em": ["5:7", "4:9", "3:12", "2:12", "1:12"], "C": ["5:3", "4:5", "3:12", "2:13", "1:12"], "G": ["6:3", "5:5", "3:12", "2:12", "1:10"],
        "D": ["5:5", "4:7", "3:11", "2:10", "1:10"], "Am": ["6:5", "5:7", "3:14", "2:13", "1:12"],
    ]
    private static let twoHandMoves = [
        "Em": ["C", "G", "D", "Am"], "C": ["G", "D", "Em", "Am"], "G": ["D", "Em", "C"], "D": ["Em", "G", "C"], "Am": ["Em", "C", "D"],
    ]

    private static func twoHands(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let starts: [String] = style == .folk ? ["C", "G", "Am"] : style == .blues ? ["Am", "Em", "C"] : style == .metal ? ["Em", "G"] : style == .rock ? ["Em", "G", "D"] : ["Em", "Am", "C"]
        let chords = progression(4, starts: starts, moves: twoHandMoves, random: &random)
        // Bass on the first, fourth and seventh sixteenth; taps in between.
        let taps = random.pick([[2, 3, 4, 3, 2], [4, 3, 2, 3, 4], [2, 4, 3, 2, 4], [3, 2, 4, 2, 3]])
        let list = chords.map { name -> String in
            let shape = twoHandShapes[name]!
            let half = ["k\(shape[0])/1s", "t\(shape[taps[0]])s", "t\(shape[taps[1]])s", "k\(shape[1])/3s", "t\(shape[taps[2]])s", "t\(shape[taps[3]])s",
                        "k\(shape[0])/1s", "t\(shape[taps[4]])s"].joined(separator: " ")
            return half + " " + half
        }
        let root = twoHandShapes[chords[0]]!
        let final = "[k\(root[0])/1 k\(root[1])/3 t\(root[2]) t\(root[3]) t\(root[4])]w"
        return Plan(tab: bars(list + [final]), tempo: tempo(72...88, &random), key: .eMinor, kind: .riff,
                    hint: "The left hand hammers the bass (Ⓣ), the right hand taps the chord (T): 3+3+2.")
    }

    /// Bars for the harmonic minor scale and beyond, in A minor around fret 5. Sixteen notes each.
    private static let virtuosoBars = [
        "1:8/4 1:7/3 1:5/2 1:4/1 2:6/3 2:5/2 3:7/4 3:5/2 3:4/1 3:5/2 3:7/4 2:5/2 2:6/3 1:4/1 1:5/2 1:7/3",
        "1:8/4 2:5/1 1:7/3 2:5/1 1:5/1 2:5/1 1:4/1 2:5/2 1:5/2 2:5/2 1:7/3 2:5/2 1:8/4 2:5/2 1:7/3 2:5/2",
        "4:7/3 3:5/1 2:5/1 1:5/1 1:8/4 1:5/1 2:5/1 3:5/1 4:6/3 3:4/1 2:5/2 1:4/1 1:7/4 1:4/1 2:5/2 3:4/1",
        "4:7/4 3:4/1 3:5/2 3:7/4 2:5/2 2:6/3 1:4/1 1:5/2 1:7/4 1:5/2 1:4/1 2:6/3 2:5/2 3:7/4 3:5/2 3:4/1",
        "1:8/4 1:7/3 1:6/2 1:5/1 2:9/4 2:8/3 2:7/2 2:6/1 3:9/4 3:8/3 3:7/2 3:6/1 4:10/4 4:9/3 4:8/2 4:7/1",
        "4:7/1 4:8/2 4:9/3 4:10/4 3:6/1 3:7/2 3:8/3 3:9/4 2:6/1 2:7/2 2:8/3 2:9/4 1:5/1 1:6/2 1:7/3 1:8/4",
    ]

    private static func virtuoso(_ style: RiffStyle, random: inout SeededRandom) -> Plan {
        let shifts: [Int] = style == .folk ? [0, 2, 5] : style == .blues ? [0, 3, 5] : style == .metal ? [0, 2, 7] : style == .rock ? [0, 2, 3, 5] : [0, 0, 2, 3, 5, 7]
        let shift = random.pick(shifts)
        var order: [Int] = []
        while order.count < 3 {
            let next = random.int(0...(virtuosoBars.count - 1))
            if !order.contains(next) { order.append(next) }
        }
        let list = order.map { sixteenths(virtuosoBars[$0]) }
        return Plan(tab: moved(bars(list + ["[4:7/3 3:5/1 2:5/1 1:5/1]h v4:7/3h"]), by: shift), tempo: tempo(100...124, &random),
                    key: LessonKey(tonic: (9 + shift) % 12, isMinor: true), kind: .riff,
                    hint: "Harmonic minor wheels, arpeggios and chromatic dives. Learn it a beat at a time.", position: 4 + shift)
    }

    private static func godMode(style: RiffStyle, random: inout SeededRandom) -> Plan {
        // Level 25 is a composition, not one template with a few randomized decorations.
        // Each genre gets a different musical vocabulary and section order. Avoid copying
        // a bar verbatim: every phrase is independently generated from the current seed.
        switch style {
        case .folk:
            // A rolling chord progression, then a picked open-position melody and a cadence.
            let accompaniment = colors(.folk, random: &random)
            let box = Box.open
            let melodyA = sequence(box.notes, beats: 4, random: &random)
            let melodyB = sequence(box.notes, beats: 4, random: &random)
            let tab = bars(accompaniment.tab.components(separatedBy: " | ")
                + [melodyA, melodyB, "4:2q 3:0q 2:0q 1:0q"])
            return Plan(tab: tab, tempo: tempo(76...104, &random), key: accompaniment.key,
                        kind: .riff, hint: "Let the arpeggiated chords ring, then bring out the picked melody.", position: 1)

        case .blues:
            // Bend-led call and response over a triplet bass/melody conversation.
            let lickSection = bends(.blues, random: &random)
            let grooveSection = polyrhythm(.blues, random: &random)
            let lickBars = lickSection.tab.components(separatedBy: " | ")
            let grooveBars = grooveSection.tab.components(separatedBy: " | ")
            let selectedGroove = random.pick([
                Array(grooveBars.prefix(4)),
                Array(grooveBars.suffix(4)),
                [grooveBars[1], grooveBars[3], grooveBars[0], grooveBars[2]]
            ])
            let tab = bars(lickBars + selectedGroove)
            return Plan(tab: tab, tempo: tempo(72...108, &random), key: lickSection.key,
                        kind: .riff, hint: "Make the bends sing; answer each phrase with the rolling triplet groove.", position: lickSection.position)

        case .rock:
            // Hook-driven single-note runs, power-chord punches and a syncopated finish.
            let box = Box.at(random.pick([3, 5, 7, 9]))
            let runs = (0..<4).map { _ in sequence(box.notes, beats: 4, random: &random) }
            let groupsA = random.pick(oddSplits)
            let openingA = random.pick(["a{E5}s", "a{G5}s", "a{A5}s"])
            let groupsB = random.pick(oddSplits)
            let openingB = random.pick(["a{D5}s", "a{C5}s", "a{E5}s"])
            let accentsA = accents(groupsA, opening: openingA, random: &random)
            let accentsB = accents(groupsB, opening: openingB, random: &random)
            let ending = random.pick(["a{E5}q 6:0e 5:2e {G5}h", "a{A5}q 6:0e 6:3e {E5}h", "a{D5}h a{A5}h"])
            let tab = bars(runs + [accentsA, accentsB, ending])
            return Plan(tab: tab, tempo: tempo(96...124, &random), key: box.key, kind: .riff,
                        hint: "Make the lead runs punchy, then hit the power-chord accents hard.", position: box.position)

        case .metal:
            // Low-string palm-muted attacks, chromatic-feeling runs and changing accent groups.
            let box = Box.at(12)
            let runs = (0..<3).map { _ in sequence(Array(box.notes.reversed()), beats: 4, random: &random) }
            func chugBar(_ random: inout SeededRandom) -> String {
                let groups = random.pick(oddSplits)
                let attacks = groups.map { count in
                    (0..<count).map { offset in
                        offset == 0
                            ? random.pick(["a{E5}s", "a{G5}s", "a{D5}s"])
                            : random.pick(["m6:0s", "m6:3s", "m5:0s", "m5:2s"])
                    }
                }.flatMap { $0 }
                return "4/4 " + attacks.joined(separator: " ")
            }
            let chugs = (0..<3).map { _ in chugBar(&random) }
            let tab = bars(chugs + runs + ["a{E5}q m6:0e m6:0e a{G5}q a{E5}q"])
            return Plan(tab: tab, tempo: tempo(108...132, &random), key: .eMinor, kind: .riff,
                        hint: "Keep the low chugs tight and muted; open up for the high-register runs.", position: 12)

        case .math:
            // No stable four-bar loop: independently chosen meters, accents and two-hand taps.
            let oddBars = (0..<4).map { _ in lowBar(random.pick(sixteenthMeters), style: .math, random: &random) }
            let tapped = twoHands(.math, random: &random).tab.components(separatedBy: " | ")
            // The odd-time bars above leave their meter active in the parser. Mark every
            // two-hand bar explicitly as 4/4 so its eight sixteenth-note attacks are not
            // accidentally interpreted using the preceding 7/16–15/16 signature.
            let tappedFourFour = tapped.map { "4/4 " + $0 }
            let extra = lowBar(random.pick(sixteenthMeters), style: .math, random: &random)
            let tab = bars(oddBars + Array(tappedFourFour.prefix(2)) + [extra, tappedFourFour.last ?? "4/4 a{E5}h"])
            return Plan(tab: tab, tempo: tempo(76...112, &random), key: .eMinor, kind: .riff,
                        hint: "Treat each bar as a new puzzle: count its grouping, then coordinate the two hands.")
        }
    }
}
