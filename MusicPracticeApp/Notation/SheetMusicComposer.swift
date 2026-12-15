import Foundation

struct ScoreEvent: Identifiable, Equatable {
    let id = UUID()
    var midiPitch: Int?
    var startBeat: Double
    var durationBeats: Double
    var isRest: Bool
    var confidence: Double
    var chordTone: Bool
    var tieFromPrevious: Bool
    var tieToNext: Bool
}

struct ScoreMeasure: Identifiable, Equatable {
    var id: Int { number }
    var number: Int
    var events: [ScoreEvent]
}

struct SpelledPitch: Equatable {
    var step: String
    var octave: Int
    var alter: Int
    var staffLetterIndex: Int

    var accidentalSymbol: String? {
        switch alter {
        case -2: return "♭♭"
        case -1: return "♭"
        case 0: return nil
        case 1: return "♯"
        case 2: return "𝄪"
        default: return nil
        }
    }

    var accidentalName: String? {
        switch alter {
        case -2: return "flat-flat"
        case -1: return "flat"
        case 0: return "natural"
        case 1: return "sharp"
        case 2: return "double-sharp"
        default: return nil
        }
    }
}

enum SheetMusicComposer {
    static let divisionsPerQuarter = 8
    static let gridBeats = 0.25 // Sixteenth-note grid.

    static func measures(for arrangement: SheetMusicArrangement) -> [ScoreMeasure] {
        let meterLength = Double(arrangement.timeNumerator * 4) / Double(arrangement.timeDenominator)
        let safeMeterLength = max(gridBeats, meterLength)
        let quarterSeconds = 60.0 / Double(min(max(arrangement.tempoBPM, 40), 240))

        let quantized = arrangement.events.map { event -> QuantizedEvent in
            let start = max(0, quantize(event.startTime / quarterSeconds))
            let detectedDuration = arrangement.instrument == .drums ? 0.5 : event.duration / quarterSeconds
            let duration = standardDuration(quantize(detectedDuration))
            return QuantizedEvent(midi: event.midiPitch, start: start, duration: duration, confidence: event.confidence)
        }.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return ($0.midi ?? 0) < ($1.midi ?? 0)
        }

        guard !quantized.isEmpty else { return [ScoreMeasure(number: 1, events: [])] }

        // Limit a note to the next onset in its voice. Notes at the same onset form a chord.
        var onsetGroups: [[QuantizedEvent]] = []
        for item in quantized {
            if let last = onsetGroups.last, last.first?.start == item.start {
                onsetGroups[onsetGroups.count - 1].append(item)
            } else {
                onsetGroups.append([item])
            }
        }
        var normalized: [QuantizedEvent] = []
        for index in onsetGroups.indices {
            let group = onsetGroups[index]
            let nextStart = index + 1 < onsetGroups.count ? onsetGroups[index + 1][0].start : Double.infinity
            let groupDuration = group.map { $0.duration }.max() ?? gridBeats
            let available = max(gridBeats, nextStart - group[0].start)
            let trimmedDuration = groupDuration <= available ? groupDuration : largestStandardDuration(notExceeding: available)
            normalized.append(contentsOf: group.map {
                QuantizedEvent(midi: $0.midi, start: $0.start, duration: trimmedDuration, confidence: $0.confidence)
            })
        }

        let finalBeat = normalized.map { $0.start + $0.duration }.max() ?? safeMeterLength
        let measureCount = max(1, Int(ceil(finalBeat / safeMeterLength)))
        var result: [ScoreMeasure] = []

        for measureIndex in 0..<measureCount {
            let measureStart = Double(measureIndex) * safeMeterLength
            let measureEnd = measureStart + safeMeterLength
            var fragments: [(event: QuantizedEvent, start: Double, duration: Double, tieIn: Bool, tieOut: Bool)] = []
            for event in normalized {
                let eventEnd = event.start + event.duration
                let fragmentStart = max(event.start, measureStart)
                let fragmentEnd = min(eventEnd, measureEnd)
                guard fragmentEnd - fragmentStart >= gridBeats - 0.001 else { continue }
                fragments.append((event, fragmentStart, fragmentEnd - fragmentStart,
                                 fragmentStart > event.start, fragmentEnd < eventEnd))
            }

            let fragmentGroups = Dictionary(grouping: fragments, by: { $0.start })
            let orderedStarts = fragmentGroups.keys.sorted()
            var events: [ScoreEvent] = []
            var cursor = measureStart
            for absoluteStart in orderedStarts {
                guard let group = fragmentGroups[absoluteStart] else { continue }
                let start = absoluteStart - measureStart
                if absoluteStart > cursor + 0.001 {
                    events.append(contentsOf: rests(from: cursor - measureStart, length: absoluteStart - cursor))
                }
                let groupDuration = group.map { $0.duration }.min() ?? gridBeats
                let parts = decompose(groupDuration)
                var partStart = start
                for (partIndex, partDuration) in parts.enumerated() {
                    for (noteIndex, fragment) in group.enumerated() {
                        events.append(ScoreEvent(
                            midiPitch: fragment.event.midi,
                            startBeat: partStart,
                            durationBeats: partDuration,
                            isRest: false,
                            confidence: fragment.event.confidence,
                            chordTone: noteIndex > 0,
                            tieFromPrevious: fragment.tieIn || partIndex > 0,
                            tieToNext: fragment.tieOut || partIndex < parts.count - 1
                        ))
                    }
                    partStart += partDuration
                }
                cursor = max(cursor, absoluteStart + groupDuration)
            }
            if cursor < measureEnd - 0.001 {
                events.append(contentsOf: rests(from: cursor - measureStart, length: measureEnd - cursor))
            }
            result.append(ScoreMeasure(number: measureIndex + 1, events: events.sorted {
                if $0.startBeat != $1.startBeat { return $0.startBeat < $1.startBeat }
                if $0.isRest != $1.isRest { return $0.isRest }
                if $0.chordTone != $1.chordTone { return !$0.chordTone }
                return ($0.midiPitch ?? 0) < ($1.midiPitch ?? 0)
            }))
        }
        return result
    }

    static func measureLength(for arrangement: SheetMusicArrangement) -> Double {
        Double(arrangement.timeNumerator * 4) / Double(arrangement.timeDenominator)
    }

    static func writtenMIDI(_ midi: Int, for instrument: InstrumentStem) -> Int {
        if instrument == .guitar || instrument == .bass { return midi + 12 }
        return midi
    }

    static func spell(_ midi: Int, keyFifths: Int) -> SpelledPitch {
        let pitchClass = ((midi % 12) + 12) % 12
        let octave = midi / 12 - 1
        let naturalSemitones = [0, 2, 4, 5, 7, 9, 11]
        let letters = ["C", "D", "E", "F", "G", "A", "B"]
        var best: (letter: Int, alteration: Int, cost: Int)?

        for letter in 0..<7 {
            for alteration in -1...1 where ((naturalSemitones[letter] + alteration + 12) % 12) == pitchClass {
                let signatureAlteration = keyAlteration(for: letter, fifths: keyFifths)
                let directionPenalty = keyFifths < 0 && alteration > 0 ? 2 : (keyFifths > 0 && alteration < 0 ? 2 : 0)
                let cost = abs(alteration - signatureAlteration) * 10 + directionPenalty
                if best == nil || cost < best!.cost { best = (letter, alteration, cost) }
            }
        }
        let chosen = best ?? (0, 0, 0)
        return SpelledPitch(step: letters[chosen.letter], octave: octave,
                            alter: chosen.alteration, staffLetterIndex: chosen.letter)
    }

    static func keyAlteration(for letter: Int, fifths: Int) -> Int {
        let sharpOrder = [3, 0, 4, 1, 5, 2, 6] // F C G D A E B
        let flatOrder = [6, 2, 5, 1, 4, 0, 3]  // B E A D G C F
        if fifths > 0, sharpOrder.prefix(fifths).contains(letter) { return 1 }
        if fifths < 0, flatOrder.prefix(-fifths).contains(letter) { return -1 }
        return 0
    }

    static func keyLabel(for fifths: Int) -> String {
        let names = ["C major", "G major", "D major", "A major", "E major", "B major", "F♯ major", "C♯ major",
                     "F major", "B♭ major", "E♭ major", "A♭ major", "D♭ major", "G♭ major", "C♭ major"]
        let index = fifths >= 0 ? fifths : 7 + abs(fifths)
        return names[min(max(index, 0), names.count - 1)]
    }

    static func rhythm(for beats: Double) -> (type: String, dots: Int) {
        let values: [(Double, String, Int)] = [
            (8, "breve", 0), (4, "whole", 0), (3, "half", 1), (2, "half", 0),
            (1.5, "quarter", 1), (1, "quarter", 0), (0.75, "eighth", 1),
            (0.5, "eighth", 0), (0.375, "16th", 1), (0.25, "16th", 0), (0.125, "32nd", 0)
        ]
        return values.min(by: { abs($0.0 - beats) < abs($1.0 - beats) }).map { ($0.1, $0.2) } ?? ("16th", 0)
    }

    private static func quantize(_ beats: Double) -> Double {
        (beats / gridBeats).rounded() * gridBeats
    }

    private static let standardDurations: [Double] = [8, 4, 3, 2, 1.5, 1, 0.75, 0.5, 0.375, 0.25, 0.125]

    private static func standardDuration(_ beats: Double) -> Double {
        standardDurations.min(by: { abs($0 - beats) < abs($1 - beats) }) ?? gridBeats
    }

    private static func largestStandardDuration(notExceeding beats: Double) -> Double {
        standardDurations.first(where: { $0 <= beats + 0.001 }) ?? gridBeats
    }

    private static func decompose(_ beats: Double) -> [Double] {
        var remaining = beats
        var parts: [Double] = []
        while remaining >= gridBeats - 0.001 {
            let part = largestStandardDuration(notExceeding: remaining)
            parts.append(part)
            remaining -= part
        }
        return parts
    }

    private static func rests(from start: Double, length: Double) -> [ScoreEvent] {
        let values: [Double] = [4, 3, 2, 1.5, 1, 0.75, 0.5, 0.375, 0.25]
        var remaining = max(0, (length / gridBeats).rounded() * gridBeats)
        var position = start
        var output: [ScoreEvent] = []
        while remaining >= gridBeats - 0.001 {
            let duration = values.first(where: { $0 <= remaining + 0.001 }) ?? gridBeats
            output.append(ScoreEvent(midiPitch: nil, startBeat: position, durationBeats: duration,
                                     isRest: true, confidence: 1, chordTone: false,
                                     tieFromPrevious: false, tieToNext: false))
            position += duration
            remaining -= duration
        }
        return output
    }

    private struct QuantizedEvent {
        var midi: Int?
        var start: Double
        var duration: Double
        var confidence: Double
    }
}
