import Foundation

/// A playable position for one detected MIDI note on standard-tuned six-string guitar.
struct GuitarTabPosition: Codable, Equatable {
    /// Guitar string number: 1 is high E, 6 is low E.
    let stringNumber: Int
    let fret: Int
    let midiPitch: Int
}

/// A detected note together with its suggested guitar tablature position.
/// Unplayable notes are retained with a nil position rather than silently discarded.
struct TablatureNote: Identifiable, Codable, Equatable {
    let event: GuitarNoteEvent
    let position: GuitarTabPosition?

    var id: UUID { event.id }
}

/// Converts timestamped MIDI note events into beginner-friendly positions on a
/// standard-tuned guitar. This is an arrangement stage, not an audio transcription model.
enum GuitarTabArranger {
    private struct StringTuning {
        let stringNumber: Int
        let openMIDIPitch: Int
    }

    // Standard tuning, from the lowest (6th) string to the highest (1st).
    private static let tuning = [
        StringTuning(stringNumber: 6, openMIDIPitch: 40), // E2
        StringTuning(stringNumber: 5, openMIDIPitch: 45), // A2
        StringTuning(stringNumber: 4, openMIDIPitch: 50), // D3
        StringTuning(stringNumber: 3, openMIDIPitch: 55), // G3
        StringTuning(stringNumber: 2, openMIDIPitch: 59), // B3
        StringTuning(stringNumber: 1, openMIDIPitch: 64)  // E4
    ]

    /// Arrange notes in time order while preferring low frets and small hand movement.
    ///
    /// - Parameters:
    ///   - events: Transcribed note events from a future or external transcription service.
    ///   - maximumFret: Highest fret the arrangement may use (defaults to 12).
    ///   - minimumConfidence: Optional confidence gate. Events below it are omitted;
    ///     the default keeps every event so uncertain notes remain reviewable.
    static func arrange(
        _ events: [GuitarNoteEvent],
        maximumFret: Int = 12,
        minimumConfidence: Double = 0
    ) -> [TablatureNote] {
        let fretLimit = max(0, maximumFret)
        let confidenceLimit = min(1, max(0, minimumConfidence))
        let ordered = events
            .filter { $0.confidence >= confidenceLimit }
            .sorted {
                if $0.startTime == $1.startTime {
                    return $0.midiPitch > $1.midiPitch
                }
                return $0.startTime < $1.startTime
            }

        var previous: GuitarTabPosition?
        return ordered.map { event in
            let candidates = positions(for: event.midiPitch, maximumFret: fretLimit)
            let selected = candidates.min { lhs, rhs in
                score(lhs, after: previous) < score(rhs, after: previous)
            }
            if let selected {
                previous = selected
            }
            return TablatureNote(event: event, position: selected)
        }
    }

    private static func positions(for midiPitch: Int, maximumFret: Int) -> [GuitarTabPosition] {
        tuning.compactMap { string in
            let fret = midiPitch - string.openMIDIPitch
            guard (0...maximumFret).contains(fret) else { return nil }
            return GuitarTabPosition(
                stringNumber: string.stringNumber,
                fret: fret,
                midiPitch: midiPitch
            )
        }
    }

    private static func score(_ candidate: GuitarTabPosition, after previous: GuitarTabPosition?) -> Double {
        // Prefer low frets, then minimize shifts in fret-hand position and string changes.
        let lowFretPreference = Double(candidate.fret) * 0.12
        guard let previous else { return lowFretPreference }
        let fretMovement = Double(abs(candidate.fret - previous.fret))
        let stringMovement = Double(abs(candidate.stringNumber - previous.stringNumber))
        return lowFretPreference + fretMovement + stringMovement * 0.65
    }
}
