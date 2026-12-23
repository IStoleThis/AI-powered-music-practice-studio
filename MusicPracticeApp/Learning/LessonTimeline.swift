import Foundation

/// When everything in a lesson happens, in seconds: a bar of clicks to count in, the music as many
/// times as it repeats, and a moment for the last note to ring.
struct LessonTimeline: Sendable {
    let piece: TabPiece
    let secondsPerBeat: Double
    let repeats: Int

    init(lesson: Lesson, piece: TabPiece) {
        self.piece = piece
        secondsPerBeat = 60 / Double(max(lesson.tempo, 20))
        repeats = max(lesson.repeats, 1)
    }

    /// The time signature the music starts in, and of the count-in.
    private var opening: Meter? { piece.bars.first?.meter }

    /// One bar of clicks before the music, in beats; two when a bar is very short.
    var countInBeats: Double { Double(countInBars) * (opening?.beats ?? 4) }
    private var countInBars: Int { (opening?.beats ?? 4) < 2.4 ? 2 : 1 }
    var musicBeats: Double { piece.totalBeats * Double(repeats) }
    /// Music plus two quiet beats to let the last note ring.
    var duration: Double { (countInBeats + musicBeats + 2) * secondsPerBeat }

    func time(ofBeat beat: Double, pass: Int) -> Double {
        (countInBeats + Double(pass) * piece.totalBeats + beat) * secondsPerBeat
    }

    // MARK: - Click

    struct Click: Equatable, Sendable {
        enum Weight: Sendable {
            /// The first beat of a bar.
            case bar
            /// A beat, or the first count of a group in odd time.
            case beat
            /// The counts in between.
            case light
        }

        var time: Double
        var weight: Weight
    }

    /// The metronome that goes with the music: every beat in 4/4, and in odd time every eighth note,
    /// with the groups standing out (7/8 is ONE two ONE two ONE two three).
    var clicks: [Click] {
        var result: [Click] = []
        func add(_ meter: Meter, at start: Double) {
            var count = 0
            for (index, group) in meter.groups.enumerated() {
                for offset in 0..<group {
                    // Sixteenth-note counts would run into each other: their groups are enough.
                    if offset == 0 || meter.unit != 16 {
                        let weight: Click.Weight = offset > 0 ? .light : index == 0 ? .bar : .beat
                        result.append(Click(time: start + Double(count) * meter.countLength * secondsPerBeat, weight: weight))
                    }
                    count += 1
                }
            }
        }
        if let opening {
            for bar in 0..<countInBars { add(opening, at: Double(bar) * opening.beats * secondsPerBeat) }
        }
        for pass in 0..<repeats {
            for bar in piece.bars { add(bar.meter, at: time(ofBeat: bar.start, pass: pass)) }
        }
        return result
    }
}

extension ScoreDocument.Bar {
    /// Seconds from the last click of the metronome in this bar to the bar line.
    var lastCount: Double {
        guard let meter, meter.count == 2, meter[0] > 0 else { return (end - start) / 4 }
        let count = (end - start) / Double(meter[0])
        return meter[1] == 16 ? count * Double(groups?.last ?? 1) : count
    }
}

/// Writes a lesson out as a score, straight from its tab: exact note values, tuplets, changing time
/// signatures and techniques. (Songs go through `ScoreBuilder`, which has to work the notes out
/// from the recording.)
enum LessonScore {
    static func document(for lesson: Lesson) throws -> ScoreDocument {
        let piece = try lesson.piece()
        let timeline = LessonTimeline(lesson: lesson, piece: piece)
        let key = MusicalKey(tonic: lesson.key.tonic, mode: lesson.key.isMinor ? .minor : .major)
        let events = Dictionary(grouping: piece.events, by: \.bar)

        var bars: [ScoreDocument.Bar] = []
        for pass in 0..<timeline.repeats {
            for (index, bar) in piece.bars.enumerated() {
                let beats = (events[index] ?? []).map { event in
                    ScoreDocument.Beat(
                        duration: event.value.duration, dots: event.value.dots, rest: event.isRest,
                        time: timeline.time(ofBeat: event.beat, pass: pass),
                        notes: event.notes.map { note(for: $0) },
                        tuplet: event.value.tuplet.flatMap { count in
                            TabEvent.Value.tuplets[count].map { [count, $0] }
                        },
                        pick: event.pick?.rawValue)
                }
                let sync = bar.meter.groupStarts.map { offset in
                    ScoreDocument.SyncPoint(ratio: offset / bar.meter.beats,
                                            time: timeline.time(ofBeat: bar.start + offset, pass: pass))
                }
                bars.append(ScoreDocument.Bar(beats: beats, sync: sync,
                                              start: timeline.time(ofBeat: bar.start, pass: pass),
                                              end: timeline.time(ofBeat: bar.end, pass: pass),
                                              meter: [bar.meter.count, bar.meter.unit],
                                              groups: bar.meter.grouping == nil ? nil : bar.meter.groups))
            }
        }
        let first = piece.bars[0].meter
        return ScoreDocument(
            title: lesson.title, tempo: lesson.tempo, beatsPerBar: first.count, beatUnit: first.unit,
            keyFifths: key.fifths, keyMinor: lesson.key.isMinor, keyName: key.name,
            tuning: lesson.tuning.midi.reversed(), bars: bars, duration: timeline.duration,
            noteCount: piece.events.reduce(0) { $0 + $1.notes.count } * timeline.repeats,
            tuningName: lesson.tuning == .standard ? nil : lesson.tuning.name)
    }

    private static func note(for note: FrettedNote) -> ScoreDocument.Note {
        ScoreDocument.Note(string: 7 - note.string, fret: note.fret, midi: note.midi, tied: note.isTied, confidence: 1,
                           finger: note.finger,
                           technique: note.techniques.isEmpty ? nil : Technique.allCases.filter(note.techniques.contains).map(\.rawValue))
    }
}
