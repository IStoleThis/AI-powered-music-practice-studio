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
/// This is deliberately separate from audio transcription: pitch detection and
/// string/fret inference are different problems.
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
        var previousFret: Int?
        return ordered.map { event in
            let candidates = tuning.compactMap { string -> GuitarTabPosition? in
                let fret = event.midiPitch - string.openMIDIPitch
                guard (0...maximumFret).contains(fret) else { return nil }
                return GuitarTabPosition(stringNumber: string.stringNumber, fret: fret, midiPitch: event.midiPitch)
            }
            let selected = candidates.min { lhs, rhs in
                func score(_ item: GuitarTabPosition) -> Double {
                    let lowFret = Double(item.fret) * 0.15
                    let movement = previousFret.map { Double(abs(item.fret - $0)) } ?? 0
                    return lowFret + movement
                }
                return score(lhs) < score(rhs)
            }
            if let selected { previousFret = selected.fret }
            return TablatureNote(event: event, position: selected)
        }
    }
}
