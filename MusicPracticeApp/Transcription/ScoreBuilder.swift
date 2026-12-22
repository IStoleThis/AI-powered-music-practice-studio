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
        /// Fretting finger (1 index ... 4 little), when the music says.
        var finger: Int? = nil
        /// How it is played, by the names `score.js` knows ("tap", "slide"...). Lessons only.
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
        /// [3, 2] for a triplet: three notes in the time of two. Lessons only.
        var tuplet: [Int]? = nil
        /// "down" or "up", when the stroke is written.
        var pick: String? = nil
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
        /// Its own time signature ([7, 8]), for music that changes it. Lessons only.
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
    /// "Drop D", when it isn't standard tuning.
    var tuningName: String? = nil

    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self), let text = String(data: data, encoding: .utf8) else { return "null" }
        return text
    }
}

/// Turns detected notes and beats into bars of written notes and rests.
///
/// Note starts snap to a sixteenth-note grid laid over the tracked beats (so the grid bends
/// with the performer's tempo). Notes starting together form a chord. A chord lasts until the
/// next one unless it clearly stopped earlier, in which case a rest fills the gap. Values are
/// split at bar lines with ties and written with standard note values that show the beats.
enum ScoreBuilder {
    struct Options: Sendable {
        /// Grid steps per beat (4 = sixteenth notes).
        var subdivisions = 4
        /// Drop an octave, twelfth or double octave above another note starting at the same time
        /// when it is this much weaker. Such notes are usually overtones of the lower note.
        var overtoneRatio = 0.7
        var maximumChordSize = 6
    }

    static func build(_ transcription: GuitarTranscription, title: String, songDuration: Double,
                      options: Options = Options()) -> ScoreDocument {
        let settings = transcription.settings
        let beatsPerBar = min(max(settings.beatsPerBar, 2), 7)
        let key = transcription.key
        let s = options.subdivisions
        let barSlots = beatsPerBar * s

        let notes = transcription.notes
            .filter { $0.end > $0.start && $0.midi >= 0 && $0.midi < 128 }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.midi < $1.midi }
        let grid = BeatGrid(beats: transcription.effectiveBeats, fallbackStart: notes.first?.start ?? 0)
        let offsetSlots = ((settings.barOffset % beatsPerBar) + beatsPerBar) % beatsPerBar * s

        func slot(_ time: Double) -> Int { Int((grid.position(of: time) * Double(s)).rounded()) }
        func time(ofSlot value: Int) -> Double { grid.time(at: Double(value) / Double(s)) }
        func bar(ofSlot value: Int) -> Int { floorDiv(value - offsetSlots, barSlots) }
        func barStart(_ index: Int) -> Int { index * barSlots + offsetSlots }

        // 1. Snap notes to the grid and group the ones that start together into chords.
        var groups: [Int: [QuantizedNote]] = [:]
        for note in notes {
            let onset = slot(note.start)
            let release = max(onset + 1, slot(note.end))
            var position: GuitarFingering.Position?
            if let string = note.string, let fret = note.fret, (0..<6).contains(string), fret >= 0 {
                position = GuitarFingering.Position(string: string, fret: fret)
            }
            groups[onset, default: []].append(QuantizedNote(midi: note.midi, onset: onset, release: release,
                                                            amplitude: note.amplitude, position: position,
                                                            finger: note.finger))
        }
        let onsets = groups.keys.sorted()
        var chords: [Chord] = []
        for onset in onsets {
            let cleaned = clean(groups[onset]!, options: options)
            if !cleaned.isEmpty { chords.append(Chord(onset: onset, notes: cleaned)) }
        }

        let tuningLowFirst = GuitarFingering.standardTuning
        let document = { (bars: [ScoreDocument.Bar], count: Int) in
            ScoreDocument(title: title, tempo: Int(BeatGrid.tempoBPM(of: grid.beats).rounded()),
                          beatsPerBar: beatsPerBar, beatUnit: 4, keyFifths: key.fifths,
                          keyMinor: key.mode == .minor, keyName: key.name,
                          tuning: tuningLowFirst.reversed(), bars: bars, duration: songDuration, noteCount: count)
        }
        guard !chords.isEmpty else {
            let start = barStart(bar(ofSlot: slot(0)))
            return document([emptyBar(startSlot: start, barSlots: barSlots, beatsPerBar: beatsPerBar,
                                      subdivisions: s, time: time(ofSlot:))], 0)
        }

        // 2. Strings and frets for every chord (as written, when the notes say where).
        let positions = GuitarFingering.assign(chords.map { chord in
            GuitarFingering.ChordInput(pitches: chord.notes.map(\.midi), weights: chord.notes.map(\.amplitude),
                                       time: time(ofSlot: chord.onset),
                                       fixed: chord.notes.allSatisfy { $0.position != nil } ? chord.notes.map(\.position) : nil)
        })
        for index in chords.indices {
            chords[index].positions = positions[index]
        }
        chords = chords.compactMap { chord in
            var kept = chord
            let pairs = zip(chord.notes, chord.positions).filter { $0.1 != nil }
            kept.notes = pairs.map(\.0)
            kept.positions = pairs.map(\.1)
            return kept.notes.isEmpty ? nil : kept
        }
        guard !chords.isEmpty else {
            return document([emptyBar(startSlot: barStart(0), barSlots: barSlots, beatsPerBar: beatsPerBar,
                                      subdivisions: s, time: time(ofSlot:))], 0)
        }

        // 3. Written lengths: legato up to the next chord unless the notes clearly stopped early.
        var events: [Event] = []
        for (index, chord) in chords.enumerated() {
            let held = chord.notes.map { $0.release - chord.onset }.max() ?? 1
            let length: Int
            if index + 1 < chords.count {
                let gap = chords[index + 1].onset - chord.onset
                length = (gap <= s / 2 || held * 2 >= gap) ? gap : max(1, held)
                events.append(Event(start: chord.onset, length: length, chord: index))
                if length < gap { events.append(Event(start: chord.onset + length, length: gap - length, chord: nil)) }
            } else {
                length = min(max(1, held), barSlots)
                events.append(Event(start: chord.onset, length: length, chord: index))
            }
        }

        // 4. Lay the events into bars.
        let firstBar = bar(ofSlot: chords[0].onset)
        let lastEvent = events[events.count - 1]
        let lastBar = bar(ofSlot: lastEvent.start + lastEvent.length - 1)
        var barBeats = [[ScoreDocument.Beat]](repeating: [], count: lastBar - firstBar + 1)
        var cursor = barStart(firstBar)

        func place(start: Int, length: Int, chord: Int?, continuing: Bool) {
            var position = start
            var remaining = length
            var tied = continuing
            while remaining > 0 {
                let barIndex = bar(ofSlot: position)
                let localStart = position - barStart(barIndex)
                let inBar = min(remaining, barSlots - localStart)
                for piece in decompose(start: localStart, length: inBar, barSlots: barSlots, beatsPerBar: beatsPerBar,
                                       subdivisions: s, isRest: chord == nil) {
                    let absolute = barStart(barIndex) + piece.start
                    let value = noteValue(slots: piece.length, subdivisions: s)
                    var beat = ScoreDocument.Beat(duration: value.duration, dots: value.dots, rest: chord == nil,
                                                  time: time(ofSlot: absolute), notes: [])
                    if let chord {
                        beat.notes = zip(chords[chord].notes, chords[chord].positions).map { note, position in
                            ScoreDocument.Note(string: position!.string + 1, fret: position!.fret, midi: note.midi,
                                               tied: tied, confidence: (note.amplitude * 100).rounded() / 100,
                                               finger: note.finger)
                        }
                        tied = true
                    }
                    barBeats[barIndex - firstBar].append(beat)
                }
                position += inBar
                remaining -= inBar
            }
        }

        for event in events {
            if event.start > cursor { place(start: cursor, length: event.start - cursor, chord: nil, continuing: false) }
            place(start: event.start, length: event.length, chord: event.chord, continuing: false)
            cursor = event.start + event.length
        }
        let end = barStart(lastBar + 1)
        if cursor < end { place(start: cursor, length: end - cursor, chord: nil, continuing: false) }

        // 5. Bars with sync points on every beat.
        var bars: [ScoreDocument.Bar] = []
        for (offset, beats) in barBeats.enumerated() {
            let start = barStart(firstBar + offset)
            let sync = (0..<beatsPerBar).map { pulse in
                ScoreDocument.SyncPoint(ratio: Double(pulse) / Double(beatsPerBar), time: time(ofSlot: start + pulse * s))
            }
            bars.append(ScoreDocument.Bar(beats: beats.isEmpty ? emptyBar(startSlot: start, barSlots: barSlots,
                                                                          beatsPerBar: beatsPerBar, subdivisions: s,
                                                                          time: time(ofSlot:)).beats : beats,
                                          sync: sync, start: time(ofSlot: start), end: time(ofSlot: start + barSlots)))
        }
        return document(bars, chords.reduce(0) { $0 + $1.notes.count })
    }

    // MARK: - Pieces

    struct QuantizedNote: Sendable {
        var midi: Int
        var onset: Int
        var release: Int
        var amplitude: Double
        /// Where it's played, when the notes say (lessons).
        var position: GuitarFingering.Position? = nil
        var finger: Int? = nil
    }

    private struct Chord {
        var onset: Int
        var notes: [QuantizedNote]
        var positions: [GuitarFingering.Position?] = []
    }

    private struct Event {
        var start: Int
        var length: Int
        var chord: Int?
    }

    /// Merges repeated pitches, drops likely overtones and keeps at most six notes.
    static func clean(_ notes: [QuantizedNote], options: Options) -> [QuantizedNote] {
        var byPitch: [Int: QuantizedNote] = [:]
        for note in notes {
            if var existing = byPitch[note.midi] {
                existing.release = max(existing.release, note.release)
                existing.amplitude = max(existing.amplitude, note.amplitude)
                byPitch[note.midi] = existing
            } else {
                byPitch[note.midi] = note
            }
        }
        var sorted = byPitch.values.sorted { $0.midi < $1.midi }
        sorted = sorted.filter { upper in
            // Written notes are never overtones.
            upper.position != nil || !sorted.contains { lower in
                [12, 19, 24].contains(upper.midi - lower.midi) && upper.amplitude < options.overtoneRatio * lower.amplitude
            }
        }
        if sorted.count > options.maximumChordSize {
            let strongest = Set(sorted.sorted { $0.amplitude > $1.amplitude }.prefix(options.maximumChordSize).map(\.midi))
            sorted = sorted.filter { strongest.contains($0.midi) }
        }
        return sorted
    }

    private static func emptyBar(startSlot: Int, barSlots: Int, beatsPerBar: Int, subdivisions: Int,
                                 time: (Int) -> Double) -> ScoreDocument.Bar {
        let beats = decompose(start: 0, length: barSlots, barSlots: barSlots, beatsPerBar: beatsPerBar,
                              subdivisions: subdivisions, isRest: true).map { piece -> ScoreDocument.Beat in
            let value = noteValue(slots: piece.length, subdivisions: subdivisions)
            return ScoreDocument.Beat(duration: value.duration, dots: value.dots, rest: true,
                                      time: time(startSlot + piece.start), notes: [])
        }
        let sync = (0..<beatsPerBar).map {
            ScoreDocument.SyncPoint(ratio: Double($0) / Double(beatsPerBar), time: time(startSlot + $0 * subdivisions))
        }
        return ScoreDocument.Bar(beats: beats, sync: sync, start: time(startSlot), end: time(startSlot + barSlots))
    }

    /// Splits `length` grid steps starting `start` steps into a bar into standard note values
    /// that keep the beats visible: values shorter than a beat stay inside their beat, longer
    /// ones start on a beat, plus the common syncopations (an off-beat quarter or dotted quarter
    /// that doesn't hide the middle of a 4/4 bar).
    static func decompose(start: Int, length: Int, barSlots: Int, beatsPerBar: Int, subdivisions s: Int,
                          isRest: Bool) -> [(start: Int, length: Int)] {
        // Lengths in grid steps: whole, dotted half, half, dotted quarter, quarter, dotted eighth, eighth, sixteenth.
        let values = [4 * s, 3 * s, 2 * s, 3 * s / 2, s, 3 * s / 4, s / 2, s / 4].filter { $0 > 0 }
        let halfBar = beatsPerBar == 4 ? 2 * s : nil

        func allowed(_ d: Int, at p: Int) -> Bool {
            let end = p + d
            guard end <= barSlots else { return false }
            let inBeat = p % s
            if d < s { return inBeat + d <= s }
            if inBeat == 0 {
                let beat = p / s
                let beats = d / s
                switch (beatsPerBar, d) {
                case (_, 4 * s): return p == 0
                case (4, 3 * s): return beat <= 1
                case (3, 3 * s): return p == 0
                case (_, 2 * s): return beatsPerBar == 2 ? p == 0 : true
                default: return beats >= 1 || d == 3 * s / 2
                }
            }
            // Off-beat values longer than a beat are written out for rests.
            if isRest { return false }
            if inBeat == s / 2 && (d == s || d == 3 * s / 2) {
                if let halfBar, p < halfBar && end > halfBar { return false }
                return d == s || end % (2 * s) == 0
            }
            return false
        }

        var pieces: [(start: Int, length: Int)] = []
        var position = start
        var remaining = length
        while remaining > 0 {
            let d = values.first { $0 <= remaining && allowed($0, at: position) } ?? 1
            pieces.append((position, d))
            position += d
            remaining -= d
        }
        return pieces
    }

    /// alphaTab duration and dots for a length in grid steps.
    static func noteValue(slots: Int, subdivisions s: Int) -> (duration: Int, dots: Int) {
        switch slots * 4 / s {          // in sixteenths
        case 16: return (1, 0)
        case 12: return (2, 1)
        case 8: return (2, 0)
        case 6: return (4, 1)
        case 4: return (4, 0)
        case 3: return (8, 1)
        case 2: return (8, 0)
        default: return (16, 0)
        }
    }

    private static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }
}
