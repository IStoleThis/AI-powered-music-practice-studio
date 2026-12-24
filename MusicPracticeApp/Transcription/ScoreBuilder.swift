import Foundation

/// The score as the web renderer (alphaTab) draws it: bars of beats, each beat a chord or a
/// rest with a written note value, plus the audio time of every beat so playback can follow.
struct ScoreDocument: Codable, Equatable, Sendable {
    struct Note: Codable, Equatable, Sendable {
        /// alphaTab numbering: 1 = lowest string.
        var string: Int
        var fret: Int
        var midi: Int
        /// Continues the same note from the previous beat (drawn with a tie).
        var tied: Bool
        /// Detection confidence 0...1.
        var confidence: Double
        /// Fretting finger (1 index ... 4 little): what the lesson says, or a suggestion for a song.
        var finger: Int? = nil
        /// How it is played, by the names of `Technique` ("tap", "slide"...), which `score.js` knows.
        var technique: [String]? = nil
    }

    struct Beat: Codable, Equatable, Sendable {
        /// 1 whole, 2 half, 4 quarter, 8 eighth, 16 sixteenth, 32 thirty-second.
        var duration: Int
        var dots: Int
        var rest: Bool
        /// Where this beat starts in the song, in seconds.
        var time: Double
        var notes: [Note]
        /// [3, 2] for a triplet: three notes in the time of two.
        var tuplet: [Int]? = nil
        /// "down" or "up", when the stroke is written.
        var pick: String? = nil
        /// The name of the chord that begins here ("F♯m7").
        var chord: String? = nil
    }

    /// Ties a position in a bar (0 = its start, 0.5 = halfway) to a time in the recording,
    /// so the cursor follows the real performance even when the tempo drifts.
    struct SyncPoint: Codable, Equatable, Sendable {
        var ratio: Double
        var time: Double
    }

    struct Bar: Codable, Equatable, Sendable {
        var beats: [Beat]
        var sync: [SyncPoint]
        var start: Double
        var end: Double
        /// Its own time signature ([7, 8]), for music that changes it.
        var meter: [Int]? = nil
        /// How odd time is felt and beamed ([2, 2, 3]).
        var groups: [Int]? = nil
    }

    var title: String
    var tempo: Int
    var beatsPerBar: Int
    var beatUnit: Int
    var keyFifths: Int
    var keyMinor: Bool
    var keyName: String
    /// Highest string first, as alphaTab expects.
    var tuning: [Int]
    var bars: [Bar]
    /// Length of the recording in seconds.
    var duration: Double
    var noteCount: Int
    /// A chord shape the hand holds somewhere in the music.
    struct Shape: Codable, Equatable, Sendable {
        /// What it sounds like ("F♯m7").
        var name: String
        /// A fret for each string, low E first. Nil for a string that isn't played.
        var frets: [Int?]
        var fingers: [Int?]
    }

    /// "Drop D", when it isn't standard tuning.
    var tuningName: String? = nil
    /// "swing" when eighth notes are written even but played long and short.
    var feel: String? = nil
    /// The chord shapes a song uses most, in the order they come up.
    var shapes: [Shape]? = nil

    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self), let text = String(data: data, encoding: .utf8) else { return "null" }
        return text
    }
}

/// Turns detected notes, beats and chords into bars of written music.
///
/// The rhythm is read first: how every beat is divided, whether eighths swing, whether beats go in
/// threes (`RhythmReader`). Notes struck together form a chord, which lasts until the next one unless
/// it clearly stopped earlier; then a rest fills the gap. Lengths are split at bar lines with ties and
/// written with note values that show the beats. Strums get the frets of the chord shape they come
/// from (`StrumShapes`), everything else a comfortable place on the neck (`GuitarFingering`).
enum ScoreBuilder {
    private static let beatTicks = RhythmReader.ticksPerBeat

    static func build(_ transcription: GuitarTranscription, title: String, songDuration: Double) -> ScoreDocument {
        let settings = transcription.settings, key = transcription.key, tuning = transcription.tuning
        let strums = StrumShapes.struckTogether(playable(transcription))
        let meter = transcription.fixedMeter
        // 7/8 and the like: bars are counted in even eighth notes.
        let isOdd = meter.map { $0.unit != 4 && $0.count % 3 != 0 } ?? (transcription.beatUnit == 8 && settings.tempoMultiplier <= 1)

        // 1. The written place of everything that is played.
        let feel: RhythmReader.Feel = isOdd ? .straight : meter.map { $0.unit == 4 ? .twos : .threes } ?? .unknown
        let rhythm = RhythmReader.read(strums.map(heard), beats: transcription.effectiveBeats, feel: feel)
        let grid = BeatGrid(beats: rhythm.beats)
        var events: [Event] = []
        let written = zip(strums, rhythm.ticks).compactMap { strum, tick in tick.map { (strum, $0) } }
        for (strum, tick) in written.sorted(by: { $0.1 < $1.1 }) {
            if events.last?.tick == tick { events[events.count - 1].add(strum) } else { events.append(Event(tick: tick, notes: strum)) }
        }
        for index in events.indices { events[index].notes.sort { ($0.start, $0.midi) < ($1.start, $1.midi) } }
        var lengths = writtenLengths(of: events, grid: grid, isCompound: rhythm.isCompound)
        var measures = layOutBars(transcription, meter: meter, isCompound: rhythm.isCompound, isOdd: isOdd,
                                  from: events.first?.tick ?? 0, to: (events.last?.tick ?? 0) + (lengths.last ?? 1) - 1)
        if let last = events.last, let bar = measures.last, last.tick < bar.start,
           last.tick + lengths[lengths.count - 1] - bar.start < beatTicks {
            // No bar of its own for the tail of the last note.
            lengths[lengths.count - 1] = bar.start - last.tick
            measures.removeLast()
        }

        // 2. Strings, frets and fingers.
        let chords = transcription.chords ?? []
        place(&events, tuning: tuning.midi, chords: chords)
        markStrokes(&events)
        markRinging(&events)

        // 3. Rests fill what is left of the bars, and beats with something at a third are divided in three.
        let spans = withRests(events, lengths, in: measures)
        var triple = Set<Int>()
        if !rhythm.isCompound {
            for span in spans {
                for tick in [span.start, span.start + span.length] where floorMod(tick, beatTicks) % 3 != 0 {
                    triple.insert(RhythmReader.floorDivide(tick, beatTicks))
                }
            }
        }
        func time(_ tick: Int) -> Double {
            let beat = RhythmReader.floorDivide(tick, beatTicks)
            let place = Double(floorMod(tick, beatTicks)) / Double(beatTicks)
            let isEven = rhythm.isCompound || triple.contains(beat)
            let seconds = grid.time(at: Double(beat) + (isEven ? place : RhythmReader.played(place, swing: rhythm.swing)))
            return (seconds * 10_000).rounded() / 10_000
        }

        // 4. The bars.
        var bars: [ScoreDocument.Bar] = [], ticks: [[Int]] = [], next = 0, noteCount = 0
        for measure in measures {
            var beats: [ScoreDocument.Beat] = [], places: [Int] = []
            while next > 0 && spans[next - 1].start + spans[next - 1].length > measure.start { next -= 1 }
            while next < spans.count && spans[next].start < measure.end {
                let span = spans[next]
                next += 1
                let from = max(span.start, measure.start), to = min(span.start + span.length, measure.end)
                guard from < to else { continue }
                for piece in pieces(from: from - measure.start, length: to - from, in: measure, isRest: span.event == nil,
                                    isTriple: { triple.contains(measure.start / beatTicks + $0) }) {
                    let tick = measure.start + piece.start, isFirst = tick == span.start
                    var beat = ScoreDocument.Beat(duration: piece.duration, dots: piece.dots, rest: true, time: time(tick), notes: [])
                    if piece.isTriplet { beat.tuplet = [3, 2] }
                    if let index = span.event {
                        beat.notes = written(events[index], after: index > 0 ? events[index - 1] : nil, isFirst: isFirst,
                                             hidesTechniques: settings.hidesTechniques == true)
                        beat.rest = beat.notes.isEmpty
                        if isFirst {
                            noteCount += beat.notes.count
                            if settings.hidesTechniques != true && !beat.rest { beat.pick = events[index].stroke }
                        }
                    }
                    beats.append(beat)
                    places.append(tick)
                }
            }
            let sync = measure.pulses.map { ScoreDocument.SyncPoint(ratio: Double($0) / Double(measure.length), time: time(measure.start + $0)) }
            bars.append(ScoreDocument.Bar(beats: beats, sync: sync, start: time(measure.start), end: time(measure.end),
                                          meter: [measure.meter.count, measure.meter.unit],
                                          groups: measure.meter.unit == 4 ? nil : measure.meter.groups))
            ticks.append(places)
        }
        if settings.hidesChordNames != true {
            nameChords(chords, in: &bars, ticks: ticks, measures: measures, grid: grid, key: key)
        }

        var used: [[Int]: Int] = [:]
        for bar in bars { used[bar.meter ?? [4, 4], default: 0] += 1 }
        let usual = bars.compactMap(\.meter).max { used[$0]! < used[$1]! } ?? [4, 4]
        return ScoreDocument(
            title: title, tempo: Int((60 / grid.period * (rhythm.isCompound ? 1.5 : 1)).rounded()),
            beatsPerBar: usual[0], beatUnit: usual[1], keyFifths: key.fifths, keyMinor: key.mode == .minor, keyName: key.name,
            tuning: tuning.midi.reversed(), bars: bars, duration: songDuration, noteCount: noteCount,
            tuningName: tuning == .standard ? nil : tuning.name, feel: rhythm.swing > 0 ? "swing" : nil,
            shapes: usualShapes(of: events, tuning: tuning.midi, key: key))
    }

    // MARK: - Notes

    /// A note on its way into the score.
    private final class Sound: StruckNote {
        let midi: Int
        let start: Double
        var end: Double
        var amplitude: Double
        let certainty: Double?
        let technique: [String]
        /// Where it is played, when the notes say or a chord shape does.
        var position: GuitarFingering.Position?
        var finger: Int?

        init(_ note: DetectedNote, midi: Int) {
            self.midi = midi
            start = note.start
            end = note.end
            amplitude = note.amplitude
            certainty = note.certainty
            technique = note.technique ?? []
            if let string = note.string, let fret = note.fret, (0..<6).contains(string), fret >= 0 {
                position = GuitarFingering.Position(string: string, fret: fret)
                finger = note.finger
            }
        }

        var isSlid: Bool { technique.contains("slide") }
        /// Struck by the picking hand, not hammered, pulled or slid to.
        var isPicked: Bool { !isSlid && !technique.contains("legato") }
        var hasVibrato: Bool { technique.contains("vibrato") }
        /// Half steps it is bent.
        var bend: Int {
            for name in technique {
                switch name {
                case "halfBend", "halfBendRelease", "halfPreBendRelease": return 1
                case "bend", "bendRelease", "preBendRelease": return 2
                case "wideBend", "wideBendRelease": return 3
                default: break
                }
            }
            return 0
        }
    }

    /// The notes to write, by start and pitch. What is too low for the tuning goes up an octave.
    private static func playable(_ transcription: GuitarTranscription) -> [Sound] {
        let lowest = transcription.tuning.midi[0]
        var notes = transcription.notes
            .filter { $0.end > $0.start && $0.midi >= 0 && $0.midi < 128 }
            .map { note -> Sound in
                var midi = note.midi
                while note.string == nil && midi < lowest { midi += 12 }
                return Sound(note, midi: midi)
            }
            .sorted { ($0.start, $0.midi) < ($1.start, $1.midi) }
        if transcription.isBasic { notes = withoutOvertones(notes) }
        return notes
    }

    /// Earlier versions of the app also saved overtones as notes: an octave, twelfth or double octave
    /// above another note that starts with it, and much weaker.
    private static func withoutOvertones(_ notes: [Sound]) -> [Sound] {
        var first = 0
        return notes.enumerated().filter { index, note in
            guard note.position == nil else { return true }
            while notes[first].start < note.start - 0.06 { first += 1 }
            var other = first
            while other < notes.count && notes[other].start <= note.start + 0.06 {
                if [12, 19, 24].contains(note.midi - notes[other].midi) && note.amplitude < 0.7 * notes[other].amplitude { return false }
                other += 1
            }
            return true
        }.map(\.element)
    }

    /// What the rhythm goes by.
    private static func heard(_ strum: [Sound]) -> RhythmReader.Strum {
        // The ear follows the middle of a strum.
        let first = strum[0].start, last = strum[strum.count - 1].start
        let certainties = strum.compactMap(\.certainty)
        return RhythmReader.Strum(
            moment: first + (strum.count < 3 ? 0.5 : 0.3) * (last - first), pitches: PitchSet(strum.map(\.midi)),
            // What is known to be played somewhere on the neck was really played.
            isPicked: strum.allSatisfy { $0.isPicked && $0.position == nil }, loudness: strum.map(\.amplitude).max()!,
            certainty: certainties.count == strum.count ? certainties.max() : nil, noteCount: strum.count)
    }

    /// Everything that falls on one place of the grid.
    private struct Event {
        var tick: Int
        var notes: [Sound]
        var positions: [GuitarFingering.Position?] = []
        var fingers: [Int?] = []
        /// The chord shape its notes belong to.
        var shape: ChordShape?
        /// "down" or "up".
        var stroke: String?
        /// The notes here ring into the ones after them.
        var ringsOn = false

        init(tick: Int, notes: [Sound]) {
            self.tick = tick
            self.notes = notes
        }

        mutating func add(_ strum: [Sound]) {
            for note in strum {
                if let same = notes.first(where: { $0.midi == note.midi }) {
                    same.end = max(same.end, note.end)
                } else {
                    notes.append(note)
                }
            }
        }
    }

    // MARK: - Rhythm and bars

    /// A bar on the grid.
    struct Measure: Equatable, Sendable {
        /// Ticks from the first beat of the song.
        var start: Int
        var meter: Meter
        /// Its beats go in threes, as in 6/8: a beat of the grid is three eighth notes long.
        var isCompound = false

        private var countTicks: Int { isCompound ? 8 : 4 * RhythmReader.ticksPerBeat / meter.unit }
        var length: Int { meter.count * countTicks }
        var end: Int { start + length }
        /// Where its beats are, in ticks from its start.
        var pulses: [Int] {
            var place = 0
            return meter.groups.map { group in
                defer { place += group * countTicks }
                return place
            }
        }
    }

    /// The bars from the first note to the last: as they were found, or all alike.
    private static func layOutBars(_ transcription: GuitarTranscription, meter: Meter?, isCompound: Bool, isOdd: Bool,
                                   from first: Int, to last: Int) -> [Measure] {
        let settings = transcription.settings, starts = transcription.barStarts ?? []
        let step = isOdd ? beatTicks / 2 : beatTicks, shift = settings.barOffset * step
        // The time signature of a bar of so many detected beats.
        func sign(_ beats: Int) -> Meter {
            let meter: Meter?
            if transcription.beatUnit == 8 && settings.tempoMultiplier <= 1 {
                meter = beats % 2 == 0 ? Meter(count: beats / 2, unit: 4) : Meter(count: beats, unit: 8)
            } else {
                meter = isCompound ? Meter(count: 3 * beats, unit: 8) : Meter(count: beats, unit: 4)
            }
            return meter ?? Meter(count: 4, unit: 4)!
        }
        var count: [Int: Int] = [:]
        for (start, end) in zip(starts, starts.dropFirst()) { count[end - start, default: 0] += 1 }
        let usual = count.max { ($0.value, -abs($0.key - 4)) < ($1.value, -abs($1.key - 4)) }?.key ?? 4
        var lines = transcription.barLines.map { Int(($0 * Double(beatTicks)).rounded()) + shift }

        func measure(_ start: Int, _ meter: Meter) -> Measure {
            Measure(start: start, meter: meter, isCompound: meter.unit != 4 && !isOdd)
        }

        if meter != nil || settings.tempoMultiplier != 1 || lines.isEmpty {
            let meter = meter ?? sign(usual), anchor = lines.first ?? shift, length = measure(0, meter).length
            var measures: [Measure] = [], number = RhythmReader.floorDivide(first - anchor, length)
            repeat {
                measures.append(measure(anchor + number * length, meter))
                number += 1
            } while measures[measures.count - 1].end <= last
            return measures
        }

        while lines[0] > first { lines.insert(lines[0] - usual * step, at: 0) }
        while lines[lines.count - 1] <= last { lines.append(lines[lines.count - 1] + usual * step) }
        return zip(lines, lines.dropFirst()).compactMap { start, end in
            end > first && start <= last ? measure(start, sign((end - start) / step)) : nil
        }
    }

    /// Writes the name of every chord where it begins, on the first beat of the bar that is written there.
    private static func nameChords(_ chords: [SongChord], in bars: inout [ScoreDocument.Bar], ticks: [[Int]],
                                   measures: [Measure], grid: BeatGrid, key: MusicalKey) {
        func tick(_ time: Double) -> Int { Int((grid.position(of: time) + 0.5).rounded(.down)) * beatTicks }
        var last: String?, bar = 0
        for chord in chords {
            let name = chord.name(in: key)
            guard name != last, let first = measures.first?.start, tick(chord.end) > first else { continue }
            // A chord that sounds before the score begins is written on its first beat.
            let place = max(first, tick(chord.start))
            while bar < measures.count && measures[bar].end <= place { bar += 1 }
            guard bar < measures.count else { return }
            guard let beat = ticks[bar].firstIndex(where: { $0 >= place }), bars[bar].beats[beat].chord == nil else { continue }
            bars[bar].beats[beat].chord = name
            last = name
        }
    }

    // MARK: - On the neck

    private static func place(_ events: inout [Event], tuning: [Int], chords: [SongChord]) {
        // Strums come from a chord shape.
        let strums = events.indices.filter { index in
            events[index].notes.count >= 2 && events[index].notes.allSatisfy { $0.position == nil }
        }
        let heard = strums.map { index in
            StrumShapes.Strum(time: events[index].notes[0].start, heard: Dictionary(
                events[index].notes.map { ($0.midi, min(2.2, max(0.3, 4 * $0.amplitude - 0.8))) }, uniquingKeysWith: max))
        }
        let choices = StrumShapes.choose(heard, tuning: tuning, chords: chords, reaching: false) { _, _ in (-1.2, false) }
        for (index, choice) in zip(strums, choices) {
            guard let choice else { continue }
            events[index].shape = choice.shape
            for note in events[index].notes {
                guard let string = choice.strings.last(where: { choice.pitches[$0] == note.midi }),
                      let fret = choice.shape.frets[string] else { continue }
                note.position = GuitarFingering.Position(string: string, fret: fret)
                note.finger = choice.shape.fingers[string]
            }
        }
        // Chords picked string by string: the hand holds the shape as long as the chord lasts.
        let groups = events.map(\.notes)
        for (note, string, shape) in StrumShapes.held(groups.map { $0.map { note in
            StrumShapes.Picked(midi: note.midi, start: note.start, end: note.end, isFree: note.position == nil && note.bend == 0)
        } }, chords: chords, tuning: tuning) {
            let sound = groups[note.group][note.index]
            sound.position = GuitarFingering.Position(string: string, fret: shape.frets[string]!)
            sound.finger = shape.fingers[string]
            events[note.group].shape = shape
        }

        let inputs = events.indices.map { index -> GuitarFingering.ChordInput in
            let notes = events[index].notes, before = index > 0 ? events[index - 1].notes : []
            let playing = notes.map { note -> GuitarFingering.Playing in
                var source: Int?
                if !note.isPicked {
                    var nearest = 13
                    for (other, old) in before.enumerated() where abs(old.midi - note.midi) < nearest {
                        nearest = abs(old.midi - note.midi)
                        source = other
                    }
                    if nearest < 1 || nearest > 12 { source = nil }
                }
                let ringing = before.indices.filter { other in
                    before[other].end > note.start + 0.09 && before[other].midi != note.midi && other != source
                }
                return GuitarFingering.Playing(source: source, isSlid: note.isSlid, bend: note.bend, hasVibrato: note.hasVibrato, ringing: ringing)
            }
            return GuitarFingering.ChordInput(pitches: notes.map(\.midi), weights: notes.map(\.amplitude), time: notes[0].start,
                                              fixed: notes.map(\.position), playing: playing)
        }
        let positions = GuitarFingering.assign(inputs, tuning: tuning)
        for index in events.indices { events[index].positions = positions[index] }
        let known = events.map { event in
            zip(event.notes, event.positions).map { note, position in note.position != nil && note.position == position ? note.finger : nil }
        }
        let fingers = GuitarFingering.fingers(for: inputs, positions: positions, known: known)
        for index in events.indices { events[index].fingers = fingers[index] }
    }

    /// The chord shapes worth a picture: the ones used most, in the order they come up.
    private static func usualShapes(of events: [Event], tuning: [Int], key: MusicalKey) -> [ScoreDocument.Shape]? {
        var count: [[Int?]: Int] = [:], shapes: [ChordShape] = []
        for case let shape? in events.map(\.shape) {
            if count[shape.frets] == nil { shapes.append(shape) }
            count[shape.frets, default: 0] += 1
        }
        let least = max(2, count.values.sorted(by: >).prefix(10).last ?? 0)
        let usual = shapes.filter { count[$0.frets]! >= least }.prefix(10)
        guard !usual.isEmpty else { return nil }
        let shift = tuning[1] - GuitarFingering.standardTuning[1]
        return usual.map { ScoreDocument.Shape(name: $0.name(shift: shift, in: key), frets: $0.frets, fingers: $0.fingers) }
    }

    /// Finds down and up strokes: a downstroke reaches the thick strings first. Where that can't be
    /// heard, the place in the beat decides.
    private static func markStrokes(_ events: inout [Event]) {
        let strums = events.indices.filter { events[$0].notes.count >= 3 }
        guard Double(strums.count) >= max(4, 0.3 * Double(events.count)) else { return }
        for index in strums {
            let notes = events[index].notes.sorted { $0.midi < $1.midi }
            let middle = Double(notes.count - 1) / 2, mean = notes.reduce(0) { $0 + $1.start } / Double(notes.count)
            var rise = 0.0, spread = 0.0
            for (place, note) in notes.enumerated() {
                rise += (Double(place) - middle) * (note.start - mean)
                spread += (Double(place) - middle) * (Double(place) - middle)
            }
            let milliseconds = rise / spread * 1000, tick = floorMod(events[index].tick, beatTicks)
            let habit = tick == 0 ? 1.5 : tick == 12 ? -1.5 : tick % 6 == 0 ? -1 : 0
            events[index].stroke = milliseconds / 3 + habit > 0 ? "down" : "up"
        }
    }

    /// Finds stretches where single notes keep ringing into each other.
    private static func markRinging(_ events: inout [Event]) {
        let rings = events.indices.map { index in
            events[index].notes.count <= 2 && index + 2 < events.count
                && events[index].notes.map(\.end).max()! > events[index + 2].notes[0].start + 0.05
        }
        for index in events.indices {
            let around = rings[max(0, index - 3)..<min(rings.count, index + 4)]
            events[index].ringsOn = 2 * around.filter { $0 }.count >= around.count
        }
    }

    /// The notes of an event as the score shows them, where it begins or tied on from there.
    private static func written(_ event: Event, after before: Event?, isFirst: Bool, hidesTechniques: Bool) -> [ScoreDocument.Note] {
        event.notes.indices.compactMap { index in
            guard let position = event.positions[index] else { return nil }
            let note = event.notes[index]
            var technique: [String] = []
            if !hidesTechniques {
                technique = note.technique
                if !isFirst { technique.removeAll { $0 != "vibrato" && $0 != "palmMute" } }
                // An open string can't be bent or shaken.
                if position.fret == 0 { technique.removeAll { $0 == "vibrato" || $0.lowercased().contains("bend") } }
                let comesFrom = before.map { before in
                    zip(before.notes, before.positions).contains { $0.midi != note.midi && $1?.string == position.string }
                }
                if comesFrom != true { technique.removeAll { $0 == "legato" || $0 == "slide" } }
                if event.ringsOn { technique.append("letRing") }
            }
            return ScoreDocument.Note(string: position.string + 1, fret: position.fret, midi: note.midi, tied: !isFirst,
                                      confidence: (note.amplitude * 100).rounded() / 100, finger: event.fingers[index],
                                      technique: technique.isEmpty ? nil : technique)
        }
    }

    // MARK: - Written lengths

    /// A stretch of the grid: an event, or a rest.
    private struct Span {
        var start: Int
        var length: Int
        var event: Int?
    }

    /// Notes last until the next ones unless they clearly stopped early. Then they end on the simplest
    /// place close by.
    private static func writtenLengths(of events: [Event], grid: BeatGrid, isCompound: Bool) -> [Int] {
        events.enumerated().map { index, event in
            let start = event.tick, next = index + 1 < events.count ? events[index + 1].tick : nil
            let end = event.notes.map { Int((grid.position(of: $0.end) * Double(beatTicks) + 0.5).rounded(.down)) }.max()!
            let held = end - start
            if let next, next - start <= 12 || 2 * held >= next - start { return next - start }

            let inBeat = floorMod(start, beatTicks)
            let isTripleBeat = isCompound || inBeat % 3 != 0 || next.map { next in
                next % 3 != 0 && RhythmReader.floorDivide(next, beatTicks) == RhythmReader.floorDivide(start, beatTicks)
            } == true
            let step: Int
            if isCompound && inBeat % 4 != 0 {
                step = inBeat % 6 == 0 ? 6 : 3        // four in the time of three
            } else if isTripleBeat {
                step = inBeat % 8 == 0 ? 8 : 4
            } else if inBeat % 12 == 0 && held >= 10 {
                step = inBeat == 0 && held >= 36 ? 24 : 12
            } else {
                step = inBeat % 6 == 0 ? 6 : 3
            }
            func nearest(_ tick: Int, _ step: Int) -> Int { Int((Double(tick) / Double(step) + 0.5).rounded(.down)) * step }
            var place = max(nearest(end, step), (RhythmReader.floorDivide(start, step) + 1) * step)
            // Where the next notes divide a beat in three, this one can only end on a third of it.
            if !isCompound, let next, next % 3 != 0, RhythmReader.floorDivide(next, beatTicks) == RhythmReader.floorDivide(place, beatTicks),
               RhythmReader.floorDivide(start, beatTicks) != RhythmReader.floorDivide(place, beatTicks) {
                place = nearest(place, 8)
            }
            return min(place - start, next.map { $0 - start } ?? 96)
        }
    }

    private static func withRests(_ events: [Event], _ lengths: [Int], in measures: [Measure]) -> [Span] {
        var spans: [Span] = [], place = measures.first?.start ?? 0
        for (index, event) in events.enumerated() {
            if event.tick > place { spans.append(Span(start: place, length: event.tick - place)) }
            spans.append(Span(start: event.tick, length: lengths[index], event: index))
            place = event.tick + lengths[index]
        }
        if let end = measures.last?.end, place < end { spans.append(Span(start: place, length: end - place)) }
        return spans
    }

    struct Piece: Equatable, Sendable {
        /// Ticks from the start of the bar.
        var start: Int
        var length: Int
        /// 4 is a quarter note.
        var duration: Int
        var dots: Int
        var isTriplet: Bool
    }

    /// Splits a stretch of a bar into standard note values that keep the beats visible: values shorter
    /// than a beat stay inside their beat, longer ones start on a beat, plus the common syncopations
    /// (an off-beat quarter or dotted quarter that doesn't hide the middle of a 4/4 bar). `isTriple`
    /// says which beats of the bar are divided in three.
    static func pieces(from start: Int, length: Int, in measure: Measure, isRest: Bool, isTriple: (Int) -> Bool = { _ in false }) -> [Piece] {
        typealias Value = (ticks: Int, duration: Int, dots: Int)
        let plain: [Value] = [(96, 1, 0), (72, 2, 1), (48, 2, 0), (36, 4, 1), (24, 4, 0), (18, 8, 1), (12, 8, 0), (6, 16, 0), (3, 32, 0)]
        let triplet: [Value] = [(16, 4, 0), (8, 8, 0), (4, 16, 0), (2, 32, 0)]
        // In 6/8 a beat is a dotted quarter.
        let compound: [Value] = [(96, 1, 1), (48, 2, 1), (24, 4, 1), (16, 4, 0), (12, 8, 1), (8, 8, 0), (6, 16, 1), (4, 16, 0),
                                 (3, 32, 1), (2, 32, 0)]

        let meter = measure.meter, count = meter.count, isCompound = measure.isCompound
        let barLength = measure.length, marks = measure.pulses + [barLength], last = start + length

        func fits(_ length: Int, at place: Int) -> Bool {
            let end = place + length
            guard end <= barLength else { return false }
            if meter.unit != 4 && !isCompound {
                // Odd time: inside one of its groups.
                guard let group = marks.last(where: { $0 <= place }), let next = marks.first(where: { $0 > place }), end <= next else { return false }
                let rest = place - group
                switch length {
                case 36: return rest == 0
                case 24, 18: return rest % 12 == 0
                case 12: return rest % 6 == 0
                case 6: return rest % 3 == 0
                default: return length == 3
                }
            }
            let rest = place % beatTicks, beat = place / beatTicks
            if isCompound {
                if length >= 24 {
                    guard rest == 0 else { return false }
                    return length == 24 || (length == 48 && beat % 2 == 0 && count != 9) || (length == 96 && place == 0)
                }
                guard rest + length <= 24 else { return false }
                if rest % 4 != 0 || (last / beatTicks == beat && last % 4 != 0) {
                    return length % 3 == 0 && rest % length == 0        // four in the time of three
                }
                switch length {
                case 16: return rest == 0 || rest == 8
                case 12: return rest == 0 || rest == 12
                case 8: return rest % 4 == 0
                default: return length % 2 == 0 && length != 6 && rest % 2 == 0
                }
            }
            if isTriple(beat) {
                guard rest + length <= 24 else { return false }
                switch length {
                case 16: return rest == 0 || rest == 8
                case 8: return rest % 4 == 0
                case 4: return rest % 2 == 0
                default: return length == 2
                }
            }
            guard length % 3 == 0 else { return false }
            // It may run on into later beats, but not end inside one that is divided in three.
            if end % beatTicks != 0 && end / beatTicks != beat && isTriple(end / beatTicks) { return false }
            if length < 24 {
                guard rest + length <= 24 else { return false }
                switch length {
                case 18: return rest == 0 || rest == 6
                case 12: return rest % 6 == 0
                case 6: return rest % 3 == 0
                default: return true
                }
            }
            if rest == 0 {
                switch length {
                case 96: return place == 0
                case 72: return count == 4 ? beat <= 1 : count == 3 ? place == 0 : count >= 5
                case 48: return count != 2 || place == 0
                default: return true
                }
            }
            // An off-beat quarter or dotted quarter, as long as the middle of a 4/4 bar stays visible.
            guard !isRest, rest == 12, length == 24 || length == 36 else { return false }
            if count == 4 && place < 48 && end > 48 { return false }
            return length == 24 || end % 48 == 0
        }

        let sizes = (isCompound ? compound : plain + triplet).map(\.ticks).sorted(by: >)
        var pieces: [Piece] = [], place = start, left = length
        while left > 0 {
            let size = sizes.first { $0 <= left && fits($0, at: place) } ?? min(left, isCompound ? 2 : 3)
            let isTriplet = meter.unit == 4 && size < 24 && isTriple(place / beatTicks)
            let value = (isCompound ? compound : isTriplet ? triplet : plain).first { $0.ticks == size }
            pieces.append(Piece(start: place, length: size, duration: value?.duration ?? 32, dots: value?.dots ?? 0, isTriplet: isTriplet))
            place += size
            left -= size
        }
        return pieces
    }

    private static func floorMod(_ a: Int, _ b: Int) -> Int { ((a % b) + b) % b }
}
