import Foundation

/// A playable position for one detected MIDI note on standard-tuned six-string guitar.
struct GuitarTabPosition: Codable, Equatable {
    /// String number: 1 is high E and 6 is low E.
    let stringNumber: Int
    let fret: Int
    let midiPitch: Int
}

struct TablatureNote: Identifiable, Codable, Equatable {
    let event: GuitarNoteEvent
    let position: GuitarTabPosition?
    var id: UUID { event.id }
}

/// Converts detected pitches into beginner-friendly standard-tuning positions.
/// Simultaneous notes are assigned to different strings when possible.
enum GuitarTabArranger {
    private struct StringTuning {
        let stringNumber: Int
        let openMIDIPitch: Int
    }

    private static let tuning = [
        StringTuning(stringNumber: 6, openMIDIPitch: 40), // E2
        StringTuning(stringNumber: 5, openMIDIPitch: 45), // A2
        StringTuning(stringNumber: 4, openMIDIPitch: 50), // D3
        StringTuning(stringNumber: 3, openMIDIPitch: 55), // G3
        StringTuning(stringNumber: 2, openMIDIPitch: 59), // B3
        StringTuning(stringNumber: 1, openMIDIPitch: 64)  // E4
    ]

    static func arrange(_ events: [GuitarNoteEvent], maximumFret: Int = 15) -> [TablatureNote] {
        let ordered = events.sorted {
            if $0.startTime == $1.startTime { return $0.midiPitch < $1.midiPitch }
            return $0.startTime < $1.startTime
        }
        let groups = Dictionary(grouping: ordered) {
            Int(($0.startTime / 0.045).rounded())
        }

        var result: [TablatureNote] = []
        var previousPosition: GuitarTabPosition?
        for groupKey in groups.keys.sorted() {
            let chord = (groups[groupKey] ?? []).sorted { $0.midiPitch < $1.midiPitch }
            var occupiedStrings = Set<Int>()

            for event in chord {
                let candidates = tuning.compactMap { string -> GuitarTabPosition? in
                    let fret = event.midiPitch - string.openMIDIPitch
                    guard (0...maximumFret).contains(fret),
                          !occupiedStrings.contains(string.stringNumber) else { return nil }
                    return GuitarTabPosition(stringNumber: string.stringNumber, fret: fret, midiPitch: event.midiPitch)
                }
                let selected = candidates.min { lhs, rhs in
                    func score(_ item: GuitarTabPosition) -> Double {
                        let lowFret = Double(item.fret) * 0.15
                        let fretMovement = previousPosition.map { Double(abs(item.fret - $0.fret)) } ?? 0
                        let stringMovement = previousPosition.map { Double(abs(item.stringNumber - $0.stringNumber)) * 0.35 } ?? 0
                        return lowFret + fretMovement + stringMovement
                    }
                    return score(lhs) < score(rhs)
                }
                if let selected {
                    occupiedStrings.insert(selected.stringNumber)
                    previousPosition = selected
                }
                result.append(TablatureNote(event: event, position: selected))
            }
        }
        return result.sorted {
            if $0.event.startTime == $1.event.startTime { return $0.event.midiPitch < $1.event.midiPitch }
            return $0.event.startTime < $1.event.startTime
        }
    }
}
