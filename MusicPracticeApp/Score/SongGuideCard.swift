import SwiftUI

/// How to play a song's guitar part: how to count it, the chord shapes the hand holds and what the
/// signs in the tab mean. Closed until it is needed, like a lesson's guide.
struct SongGuideCard: View {
    let document: ScoreDocument
    @Binding var isExpanded: Bool

    private var notes: [ScoreDocument.Note] { document.bars.flatMap { $0.beats.flatMap(\.notes) } }

    private var chords: [GuitarChord] {
        (document.shapes ?? []).map { GuitarChord(name: $0.name, frets: $0.frets, fingers: $0.fingers) }
    }

    /// The techniques used, in the order `Technique` lists them.
    private var techniques: [Technique] {
        let used = Set(notes.flatMap { $0.technique ?? [] })
        return Technique.allCases.filter { used.contains($0.rawValue) }
    }

    /// Every place on the neck the part uses.
    private var positions: [FrettedNote] {
        var seen = Set<Int>()
        return notes.filter { seen.insert($0.string * 100 + $0.fret).inserted }
            .map { FrettedNote(string: 7 - $0.string, fret: $0.fret, finger: $0.finger) }
    }

    var body: some View {
        GuideCard(isExpanded: $isExpanded) {
            let hints = document.countingHints, chords = self.chords, positions = self.positions
            if !hints.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(hints, id: \.self) { hint in
                        Label {
                            Text(hint)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "metronome").foregroundStyle(Theme.accentGold)
                        }
                    }
                }
            }
            if !chords.isEmpty {
                ChordRow(chords: chords)
            } else if positions.count <= 32 {
                // Parts that use the whole neck would only show a wall of dots.
                NeckDiagram(notes: positions).frame(height: 156)
            }
            TechniqueLegend(techniques: techniques)
            Text("The strings, frets and fingers are a comfortable way to play what the app hears. The guitarist may play it somewhere else on the neck.")
                .font(.caption)
                .foregroundStyle(Theme.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
