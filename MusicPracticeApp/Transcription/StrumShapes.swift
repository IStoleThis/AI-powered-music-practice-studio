import Foundation

/// The chord a band plays for a while.
struct SongChord: Codable, Equatable, Hashable, Sendable {
    /// What kind of chord it is, by the names the chord model uses.
    enum Quality: String, Codable, CaseIterable, Sendable {
        case major = "maj", minor = "min", diminished = "dim", augmented = "aug", minorSixth = "min6", sixth = "maj6",
             minorSeventh = "min7", minorMajorSeventh = "minmaj7", majorSeventh = "maj7", seventh = "7",
             diminishedSeventh = "dim7", halfDiminished = "hdim7", suspendedSecond = "sus2", suspendedFourth = "sus4"

        /// Half steps from the root to every note.
        var intervals: [Int] {
            switch self {
            case .major: return [0, 4, 7]
            case .minor: return [0, 3, 7]
            case .diminished: return [0, 3, 6]
            case .augmented: return [0, 4, 8]
            case .minorSixth: return [0, 3, 7, 9]
            case .sixth: return [0, 4, 7, 9]
            case .minorSeventh: return [0, 3, 7, 10]
            case .minorMajorSeventh: return [0, 3, 7, 11]
            case .majorSeventh: return [0, 4, 7, 11]
            case .seventh: return [0, 4, 7, 10]
            case .diminishedSeventh: return [0, 3, 6, 9]
            case .halfDiminished: return [0, 3, 6, 10]
            case .suspendedSecond: return [0, 2, 7]
            case .suspendedFourth: return [0, 5, 7]
            }
        }

        /// What follows the root in the chord's name.
        var suffix: String {
            switch self {
            case .major: return ""
            case .minor: return "m"
            case .diminished: return "dim"
            case .augmented: return "aug"
            case .minorSixth: return "m6"
            case .sixth: return "6"
            case .minorSeventh: return "m7"
            case .minorMajorSeventh: return "m(maj7)"
            case .majorSeventh: return "maj7"
            case .seventh: return "7"
            case .diminishedSeventh: return "dim7"
            case .halfDiminished: return "m7♭5"
            case .suspendedSecond: return "sus2"
            case .suspendedFourth: return "sus4"
            }
        }

        var isMinor: Bool {
            switch self {
            case .minor, .minorSixth, .minorSeventh, .minorMajorSeventh: return true
            default: return isDiminished
            }
        }

        var isDiminished: Bool { self == .diminished || self == .diminishedSeventh || self == .halfDiminished }
    }

    /// Seconds into the song.
    var start: Double
    var end: Double
    /// Pitch class of the root, 0 = C ... 11 = B.
    var root: Int
    var quality: Quality

    /// "F♯m7", spelled the way it is in a key.
    func name(in key: MusicalKey) -> String {
        key.rootName(root, isDiminished: quality.isDiminished) + quality.suffix
    }

    /// The chord at a moment. A chord counts from a little before it starts: strums are rarely late.
    static func at(_ time: Double, in chords: [SongChord]) -> SongChord? {
        var low = 0, high = chords.count
        while low < high {
            let middle = (low + high) / 2
            if chords[middle].start - 0.06 <= time { low = middle + 1 } else { high = middle }
        }
        guard low > 0, time < chords[low - 1].end - 0.06 else { return nil }
        return chords[low - 1]
    }

    // Short keys, as for the notes.
    private enum CodingKeys: String, CodingKey { case start = "s", end = "e", root = "r", quality = "q" }
}

/// A chord shape a hand may hold: the frets, and what they are in standard tuning.
struct ChordShape: Equatable, Sendable {
    enum Kind: Sendable { case open, barre, power }

    let name: String
    /// A fret for each string, low E first. Nil for a string that isn't played.
    let frets: [Int?]
    let fingers: [Int?]
    let kind: Kind
    /// Pitch class of the root, and of every note, in standard tuning.
    let root: Int
    let classes: Set<Int>
    let lowestFret: Int

    init(name: String, frets: [Int?], fingers: [Int?], kind: Kind) {
        self.name = name
        self.frets = frets
        self.fingers = fingers
        self.kind = kind
        root = Self.pitchClass(of: name)
        let open = GuitarFingering.standardTuning
        classes = Set(frets.indices.compactMap { index in frets[index].map { (open[index] + $0) % 12 } })
        lowestFret = frets.compactMap { $0 }.min() ?? 0
    }

    /// The pitch class of the note a name starts with.
    private static func pitchClass(of name: some StringProtocol) -> Int {
        let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        let sign = name.dropFirst().first
        return ((letters[name.first ?? "C"] ?? 0) + (sign == "♯" ? 1 : sign == "♭" ? 11 : 0)) % 12
    }

    /// What the shape sounds like on a guitar tuned `shift` half steps from standard ("F♯m7"),
    /// spelled the way it is in a key.
    func name(shift: Int, in key: MusicalKey) -> String {
        name.split(separator: "/").map { part in
            let rest = part.dropFirst(part.dropFirst().first.map { $0 == "♯" || $0 == "♭" } == true ? 2 : 1)
            return key.rootName((Self.pitchClass(of: part) + shift + 24) % 12, isDiminished: rest.hasPrefix("dim") || rest == "m7♭5") + rest
        }.joined(separator: "/")
    }

    /// Every shape worth trying: the chord library, its movable shapes on every fret, and power chords.
    static let all: [ChordShape] = {
        var shapes: [ChordShape] = [], seen = Set<[Int?]>()
        func add(_ shape: ChordShape) {
            if seen.insert(shape.frets).inserted { shapes.append(shape) }
        }
        for group in ChordLibrary.groups {
            for chord in group.chords {
                add(ChordShape(name: chord.name, frets: chord.frets, fingers: chord.fingers,
                               kind: group.title == "Power" ? .power : chord.frets.contains(0) ? .open : .barre))
            }
        }
        let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
        let onE: [(suffix: String, frets: [Int], fingers: [Int])] = [
            ("", [0, 2, 2, 1, 0, 0], [1, 3, 4, 2, 1, 1]), ("m", [0, 2, 2, 0, 0, 0], [1, 3, 4, 1, 1, 1]),
            ("7", [0, 2, 0, 1, 0, 0], [1, 3, 1, 2, 1, 1]), ("m7", [0, 2, 0, 0, 0, 0], [1, 3, 1, 1, 1, 1]),
            ("maj7", [0, 2, 1, 1, 0, 0], [1, 4, 2, 3, 1, 1])
        ]
        let onA: [(suffix: String, frets: [Int], fingers: [Int])] = [
            ("", [0, 2, 2, 2, 0], [1, 2, 3, 4, 1]), ("m", [0, 2, 2, 1, 0], [1, 3, 4, 2, 1]),
            ("7", [0, 2, 0, 2, 0], [1, 3, 1, 4, 1]), ("m7", [0, 2, 0, 1, 0], [1, 3, 1, 2, 1]),
            ("maj7", [0, 2, 1, 2, 0], [1, 3, 2, 4, 1])
        ]
        for fret in 1...12 {
            for form in onE {
                add(ChordShape(name: names[(4 + fret) % 12] + form.suffix, frets: form.frets.map { $0 + fret },
                               fingers: form.fingers, kind: .barre))
            }
            for form in onA {
                add(ChordShape(name: names[(9 + fret) % 12] + form.suffix, frets: [nil] + form.frets.map { $0 + fret },
                               fingers: [nil] + form.fingers, kind: .barre))
            }
        }
        let open = GuitarFingering.standardTuning
        for fret in 0..<15 {
            for string in 0..<4 {
                for count in 2...3 where string + count <= 6 {
                    var frets = [Int?](repeating: nil, count: 6), fingers = frets
                    frets[string] = fret
                    fingers[string] = fret > 0 ? 1 : nil
                    for step in 1..<count {
                        let place = fret + open[string] + (step == 1 ? 7 : 12) - open[string + step]
                        frets[string + step] = place
                        fingers[string + step] = place > 0 ? (fret > 0 ? step + 2 : step) : nil
                    }
                    guard frets.allSatisfy({ $0.map { (0...16).contains($0) } ?? true }) else { continue }
                    add(ChordShape(name: names[(open[string] + fret) % 12] + "5", frets: frets, fingers: fingers, kind: .power))
                }
            }
        }
        return shapes
    }()

    /// The shapes that work in a tuning. When only the lowest string is dropped, shapes do without it,
    /// and one finger is enough for a power chord.
    static func all(for tuning: [Int]) -> [ChordShape] {
        guard tuning[0] - tuning[1] != -5 else { return all }
        var shapes: [ChordShape] = [], seen = Set<[Int?]>()
        for shape in all {
            var frets = shape.frets, fingers = shape.fingers
            if frets[0] != nil {
                guard frets.compactMap({ $0 }).count >= 4 else { continue }
                frets[0] = nil
                fingers[0] = nil
            }
            guard seen.insert(frets).inserted else { continue }
            shapes.append(ChordShape(name: shape.name, frets: frets, fingers: fingers, kind: shape.kind))
        }
        let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
        for fret in 0..<13 {
            for count in 2...3 {
                let frets: [Int?] = [fret, fret, count == 3 ? fret : nil, nil, nil, nil]
                shapes.append(ChordShape(name: names[(2 + fret) % 12] + "5", frets: frets,
                                         fingers: frets.map { $0.flatMap { $0 > 0 ? 1 : nil } }, kind: .power))
            }
        }
        return shapes
    }

    /// How well the shape goes with the chord the whole band plays. `shift` is how far the strings are
    /// from standard tuning.
    func agreement(with chord: SongChord?, shift: Int) -> Double {
        guard let chord else { return 0 }
        let wanted = Set(chord.quality.intervals.map { (chord.root + $0) % 12 })
        let sameRoot = (root + shift + 24) % 12 == chord.root
        let own = Set(classes.map { ($0 + shift + 24) % 12 })
        if kind == .power { return sameRoot ? 0.5 : own.isSubset(of: wanted) ? 0.1 : -0.6 }
        let third = (chord.root + chord.quality.intervals[1]) % 12
        if sameRoot && own.contains(third) { return own.isSubset(of: wanted) ? 1.6 : 1 }
        if own.intersection(wanted).count >= 3 { return 0.5 }
        return sameRoot ? 0.2 : -0.9
    }
}

/// Finds the shape the hand holds for every strum. The hand stays where it is unless there is reason
/// to move, and the chord the band plays counts as well.
enum StrumShapes {
    /// Notes struck together.
    struct Strum {
        var time: Double
        /// The notes that were noticed, with how much each one counts.
        var heard: [Int: Double]
    }

    /// The part of a shape a strum crosses.
    struct Choice {
        var shape: ChordShape
        /// Lowest and highest string struck, 0 = low E.
        var strings: ClosedRange<Int>
        /// The pitch on every string.
        var pitches: [Int?]
    }

    /// What there is to say about a pitch nobody noticed: how likely it is there after all, and
    /// whether it only rings on from before.
    typealias Evidence = (_ strum: Int, _ midi: Int) -> (value: Double, ringsOn: Bool)

    /// Nil where no shape fits better than the bare notes. With `reaching`, strums may go on over
    /// strings that weren't noticed.
    static func choose(_ strums: [Strum], tuning: [Int], chords: [SongChord], reaching: Bool,
                       evidence: Evidence) -> [Choice?] {
        guard !strums.isEmpty else { return [] }
        let shapes = ChordShape.all(for: tuning), shift = tuning[1] - GuitarFingering.standardTuning[1]
        let none = shapes.count
        let pitches = shapes.map { shape in shape.frets.indices.map { index in shape.frets[index].map { tuning[index] + $0 } } }

        var scores: [[Double]] = [], ranges: [[ClosedRange<Int>?]] = []
        for (index, strum) in strums.enumerated() {
            let chord = SongChord.at(strum.time, in: chords), heard = strum.heard
            var row = [Double](repeating: -50, count: shapes.count + 1)
            var reach = [ClosedRange<Int>?](repeating: nil, count: shapes.count)
            for (j, strings) in pitches.enumerated() {
                let hits = strings.indices.filter { strings[$0].map { heard[$0] != nil } ?? false }
                guard hits.count >= 2, Double(hits.count) >= 0.6 * Double(heard.count),
                      var low = hits.first, var high = hits.last else { continue }
                let shape = shapes[j], isPower = shape.kind == .power
                var score = 0.0
                for string in low...high {
                    guard let midi = strings[string] else { continue }
                    if let value = heard[midi] {
                        score += value
                    } else {
                        let value = evidence(index, midi).value
                        score += hits.count < 3 && !isPower ? max(value, -1) : value
                    }
                }
                if reaching {
                    for string in stride(from: high + 1, to: 6, by: 1) {
                        guard let midi = strings[string] else { continue }
                        let more = evidence(index, midi)
                        guard more.value > -0.8, isPower || !more.ringsOn else { break }
                        score += more.value * 0.5 + 0.1
                        high = string
                    }
                    for string in stride(from: low - 1, through: 0, by: -1) {
                        guard let midi = strings[string] else { continue }
                        let more = evidence(index, midi)
                        guard more.value > -0.5, isPower || !more.ringsOn else { break }
                        score += more.value * 0.5
                        low = string
                    }
                }
                for (midi, value) in heard where !(low...high).contains(where: { strings[$0] == midi }) {
                    score -= max(0.3, value) * 1.3 + 0.7
                }
                score += shape.agreement(with: chord, shift: shift)
                score += shape.kind == .open ? 0.5 : shape.kind == .barre ? 0.15 : 0
                score -= 0.05 * Double(shape.lowestFret)
                row[j] = score
                reach[j] = low...high
            }
            // Just the notes as they are.
            row[none] = heard.values.reduce(0, +) - (heard.count < 3 ? 0.6 : 0.85) * Double(heard.count)
            scores.append(row)
            ranges.append(reach)
        }

        var total = scores[0], back: [[Int]] = []
        for index in 1..<max(1, strums.count) {
            let cost = strums[index].time - strums[index - 1].time < 1.2 ? 2.2 : 1.0
            let best = firstLargest(total), moving = total[best] - cost
            var links = [Int](repeating: 0, count: total.count)
            for j in total.indices {
                links[j] = total[j] >= moving ? j : best
                total[j] = max(total[j], moving) + scores[index][j]
            }
            back.append(links)
        }
        var place = firstLargest(total), path = [place]
        for links in back.reversed() {
            place = links[place]
            path.append(place)
        }
        path.reverse()
        return path.enumerated().map { index, j in
            guard j != none, scores[index][j] >= -20, let strings = ranges[index][j] else { return nil }
            return Choice(shape: shapes[j], strings: strings, pitches: pitches[j])
        }
    }

    static func firstLargest(_ values: [Double]) -> Int {
        var best = 0
        for index in values.indices where values[index] > values[best] { best = index }
        return best
    }

    // MARK: - Completing strums

    /// Fills in the strings of a strum that the model missed, and drops what no hand could play along
    /// with the chord.
    static func complete(_ notes: [NoteReader.Note], proposals: [NoteReader.Note], hearing: NoteReader.Hearing,
                         tuning: [Int], chords: [SongChord]) -> [NoteReader.Note] {
        let all = struckTogether(notes), groups = all.filter { $0.count >= 2 }
        guard !groups.isEmpty else { return notes }

        func votes(_ probability: Double) -> Double { log(probability / (1 - probability)) }
        var strums: [Strum] = [], frames: [Int] = [], nearby: [[Int: Double]] = []
        var first = 0
        for group in groups {
            let time = SoundPicture.median(group.map(\.start))
            var heard: [Int: Double] = [:]
            for note in group { heard[note.midi] = min(4, votes(min(0.98, max(0.35, note.certainty))) + 1) }
            strums.append(Strum(time: time, heard: heard))
            frames.append(Int(SoundPicture.median(group.map { Double($0.startFrame) })))
            // Proposals are sorted by start, and so are the strums.
            while first < proposals.count && proposals[first].start < time - 0.07 { first += 1 }
            var near: [Int: Double] = [:], index = first
            while index < proposals.count && proposals[index].start <= time + 0.07 {
                near[proposals[index].midi] = max(near[proposals[index].midi] ?? 0, proposals[index].certainty)
                index += 1
            }
            nearby.append(near)
        }
        var known: [Int: (value: Double, ringsOn: Bool)] = [:]
        func evidence(_ strum: Int, _ midi: Int) -> (value: Double, ringsOn: Bool) {
            if let answer = known[strum * 128 + midi] { return answer }
            let frame = frames[strum], heard = strums[strum].heard
            let level = hearing.mean(midi, frame, 2, 9)
            let before = frame - 1 <= 0 ? hearing.mean(midi, 0, 0, 1) : hearing.mean(midi, frame, -6, -1)
            var value = level < 0.2 ? -2.6 : level < 0.3 ? -1.6 : level < 0.45 ? -0.7 : 0.1
            let proposal = nearby[strum][midi]
            if let proposal { value = max(value, min(1, votes(min(0.97, max(0.03, proposal))) * 0.6 + 0.3)) }
            // An octave hides in the note below it.
            if value < -0.6 && (heard[midi - 12] != nil || heard[midi - 24] != nil) { value = max(value, -0.9) }
            let answer = (value: value, ringsOn: proposal == nil && level >= 0.3 && before >= 0.75 * level)
            known[strum * 128 + midi] = answer
            return answer
        }

        let choices = choose(strums, tuning: tuning, chords: chords, reaching: true, evidence: evidence)
        var added: [NoteReader.Note] = [], dropped = Set<ObjectIdentifier>()
        for (index, choice) in choices.enumerated() {
            guard let choice else { continue }
            let group = groups[index], heard = strums[index].heard
            let inside = Set(choice.strings.compactMap { choice.pitches[$0] })
            let hits = inside.filter { heard[$0] != nil }.count
            if hits >= 3 {
                for note in group where !inside.contains(note.midi) && note.certainty < 0.8 {
                    dropped.insert(ObjectIdentifier(note))
                }
            }
            guard hits >= 3 || choice.shape.kind == .power else { continue }
            for string in choice.strings {
                guard let midi = choice.pitches[string], heard[midi] == nil,
                      evidence(index, midi).value > -1.7 || (string > choice.strings.lowerBound && string < choice.strings.upperBound)
                else { continue }
                let note = NoteReader.Note(midi: midi, startFrame: frames[index], endFrame: group.map(\.endFrame).max()!,
                                           amplitude: 0.4, certainty: 0.5)
                note.start = group.map(\.start).min()!
                note.end = SoundPicture.median(group.map(\.end))
                note.isFilledIn = true
                added.append(note)
            }
        }
        return (all.joined().filter { !dropped.contains(ObjectIdentifier($0)) } + added)
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.midi < $1.midi }
    }

    // MARK: - Chords picked string by string

    /// A note as `held` sees it.
    struct Picked {
        var midi: Int
        var start: Double
        var end: Double
        /// Not bent, and not on a known string yet.
        var isFree: Bool
    }

    /// When a chord is picked string by string, the hand holds its shape for as long as it lasts.
    /// Returns the string and shape for every note (by group and place in it) that belongs to one.
    static func held(_ groups: [[Picked]], chords: [SongChord], tuning: [Int])
        -> [(note: (group: Int, index: Int), string: Int, shape: ChordShape)] {
        let shapes = ChordShape.all(for: tuning).filter { $0.kind != .power }
        let strings = shapes.map { shape -> [Int: Int] in
            var strings: [Int: Int] = [:]
            for (string, fret) in shape.frets.enumerated() { if let fret { strings[tuning[string] + fret] = string } }
            return strings
        }
        var result: [(note: (group: Int, index: Int), string: Int, shape: ChordShape)] = []
        var first = 0
        for chord in chords {
            while first < groups.count && groups[first][0].start < chord.start - 0.05 { first += 1 }
            var notes: [(group: Int, index: Int, note: Picked)] = [], group = first
            while group < groups.count && groups[group][0].start < chord.end - 0.05 {
                for (index, note) in groups[group].enumerated() where note.isFree { notes.append((group, index, note)) }
                group += 1
            }
            let pitches = Set(notes.map(\.note.midi))
            guard pitches.count >= 3, notes.count >= 4 else { continue }
            // The notes of a melody end when the next one starts.
            let inOrder = notes.map(\.note).sorted { ($0.start, $0.midi) < ($1.start, $1.midi) }
            let ringing = zip(inOrder, inOrder.dropFirst()).filter { $0.midi != $1.midi && $0.end > $1.start + 0.08 }.count
            guard Double(ringing) >= 0.4 * Double(notes.count - 1) else { continue }

            var best: Int?, highest = -Double.infinity
            for (number, shape) in shapes.enumerated() {
                let own = strings[number]
                let covered = Double(notes.filter { own[$0.note.midi] != nil }.count) / Double(notes.count)
                let hits = pitches.filter { own[$0] != nil }.count
                guard covered >= 0.75, hits >= 3 else { continue }
                let position = shape.frets.compactMap { $0 }.filter { $0 > 0 }.min() ?? 0
                let score = covered * 10 + 0.4 * Double(min(hits, 4)) - 0.06 * Double(position)
                    + (shape.kind == .open ? 0.5 : 0) - 0.12 * Double(own.count - hits)
                if score > highest {
                    highest = score
                    best = number
                }
            }
            guard let best else { continue }
            for (group, index, note) in notes {
                if let string = strings[best][note.midi] { result.append(((group, index), string, shapes[best])) }
            }
        }
        return result
    }
}

/// A note as far as strumming is concerned.
protocol StruckNote: AnyObject {
    var midi: Int { get }
    var start: Double { get }
    var end: Double { get set }
    /// Struck by the picking hand, not hammered, pulled or slid to.
    var isPicked: Bool { get }
}

extension StrumShapes {
    /// Groups what is struck together, the strings of a slow strum included. Notes that were only
    /// noticed twice are left out.
    static func struckTogether<Note: StruckNote>(_ notes: [Note]) -> [[Note]] {
        var close: [[Note]] = []
        for note in notes.sorted(by: { ($0.start, $0.midi) < ($1.start, $1.midi) }) {
            if let group = close.last, note.isPicked, note.start - group[group.count - 1].start <= 0.059,
               note.start - group[0].start <= 0.135, !group.contains(where: { $0.midi == note.midi }) {
                close[close.count - 1].append(note)
            } else {
                close.append([note])
            }
        }
        var groups: [[Note]] = []
        for group in close {
            if let before = groups.last, group.allSatisfy(\.isPicked) {
                let old = before.map(\.midi), new = group.map(\.midi).filter { !old.contains($0) }
                let gap = group[0].start - before[before.count - 1].start, whole = group[group.count - 1].start - before[0].start
                // A slow strum with a string missing in the middle: its two halves lie on both sides of the gap.
                let isOtherHalf = !new.isEmpty && old.count + new.count >= 3 && gap <= 0.09 && whole <= 0.17
                    && (new.min()! > old.max()! || new.max()! < old.min()!)
                // Nobody strums twice this fast: the same strings were only noticed again.
                let isRepeat = new.isEmpty && old.count >= 3 && whole <= 0.135
                if isOtherHalf || isRepeat {
                    for note in group {
                        if let same = groups[groups.count - 1].first(where: { $0.midi == note.midi }) {
                            same.end = max(same.end, note.end)
                        } else {
                            groups[groups.count - 1].append(note)
                        }
                    }
                    continue
                }
            }
            groups.append(group)
        }
        return groups
    }
}

/// Works out how the guitar is tuned: the lowest notes say how far down it goes, the chords say
/// whether only the lowest string is lower or all of them.
enum TuningFinder {
    static func find(_ notes: [NoteReader.Note], chords: [SongChord]) -> Tuning {
        var count: [Int: Int] = [:]
        for note in notes where note.midi < 40 && note.certainty >= 0.55 && note.amplitude >= 0.42 && note.end - note.start >= 0.09 {
            count[note.midi, default: 0] += 1
        }
        let total = count.values.reduce(0, +)
        guard Double(total) >= max(4, 0.015 * Double(notes.count)),
              let lowest = count.filter({ Double($0.value) >= max(3, 0.15 * Double(total)) }).keys.min() else { return .standard }
        switch lowest {
        case 39: return .halfStepDown
        case 37: return .dropCSharp
        case 36: return .dropC
        case 35: return .dropB
        case 38:
            let groups = StrumShapes.struckTogether(notes).filter { $0.count >= 2 }
            func fit(_ tuning: Tuning) -> Double {
                let strums = groups.map { group in
                    StrumShapes.Strum(time: group[0].start, heard: Dictionary(group.map { ($0.midi, 1.0) }, uniquingKeysWith: { a, _ in a }))
                }
                let choices = StrumShapes.choose(strums, tuning: tuning.midi, chords: chords, reaching: false) { _, _ in (-1.2, false) }
                let fitted = zip(groups, choices).reduce(0) { $0 + ($1.1 != nil ? $1.0.count : 0) }
                let open = notes.filter { tuning.midi.dropFirst().contains($0.midi) }.count
                return Double(fitted) + 0.35 * Double(open)
            }
            return fit(.dropD) >= fit(.wholeStepDown) ? .dropD : .wholeStepDown
        default: return .standard
        }
    }
}
