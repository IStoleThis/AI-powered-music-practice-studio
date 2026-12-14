import SwiftUI

/// A first-pass synchronized score: treble-clef pitch notation above playable guitar tab.
/// Note spacing follows detected audio time; the transcription remains editable in later work.
struct GuitarScoreView: View {
    let events: [GuitarNoteEvent]
    let currentTime: TimeInterval
    let isPlaying: Bool

    private var arranged: [TablatureNote] { GuitarTabArranger.arrange(events) }
    private var scoreWidth: CGFloat {
        let end = events.map { $0.startTime + $0.duration }.max() ?? 4
        return max(620, CGFloat(end * 92 + 100))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Guitar sheet music", systemImage: "music.note")
                    .font(.rounded(.headline, weight: .bold))
                Spacer()
                Text("\(events.count) notes")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }

            Text("Standard notation")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            ScrollView(.horizontal, showsIndicators: true) {
                Canvas { context, size in
                    let lines = (0..<5).map { CGFloat(54 + $0 * 16) }
                    for y in lines {
                        var path = Path()
                        path.move(to: CGPoint(x: 12, y: y))
                        path.addLine(to: CGPoint(x: size.width - 12, y: y))
                        context.stroke(path, with: .color(.white.opacity(0.45)), lineWidth: 1)
                    }
                    context.draw(Text("𝄞").font(.system(size: 42)).foregroundColor(.white.opacity(0.85)),
                                 at: CGPoint(x: 32, y: 91))

                    for event in events {
                        let x = CGFloat(event.startTime * 92 + 78)
                        let (y, accidental) = Self.staffPosition(for: event.midiPitch)
                        if accidental {
                            context.draw(Text("♯").font(.system(size: 14, weight: .medium)).foregroundColor(.white),
                                         at: CGPoint(x: x - 13, y: y))
                        }
                        if y < 54 || y > 118 {
                            let direction: CGFloat = y < 54 ? 1 : -1
                            var ledger = Path()
                            var ledgerY = y
                            while (direction > 0 && ledgerY < 54) || (direction < 0 && ledgerY > 118) {
                                ledgerY += direction * 16
                                ledger.move(to: CGPoint(x: x - 10, y: ledgerY))
                                ledger.addLine(to: CGPoint(x: x + 10, y: ledgerY))
                            }
                            context.stroke(ledger, with: .color(.white.opacity(0.5)), lineWidth: 1)
                        }

                        let note = Path(ellipseIn: CGRect(x: x - 6, y: y - 4.5, width: 12, height: 9))
                        context.fill(note, with: .color(event.confidence < 0.5 ? Theme.accent : .white))
                        var stem = Path()
                        if y >= 88 {
                            stem.move(to: CGPoint(x: x + 5, y: y))
                            stem.addLine(to: CGPoint(x: x + 5, y: y - 34))
                        } else {
                            stem.move(to: CGPoint(x: x - 5, y: y))
                            stem.addLine(to: CGPoint(x: x - 5, y: y + 34))
                        }
                        context.stroke(stem, with: .color(.white.opacity(0.85)), lineWidth: 1.4)
                    }
                    {
                        let cursorX = CGFloat(currentTime * 92 + 78)
                        var cursor = Path()
                        cursor.move(to: CGPoint(x: cursorX, y: 42))
                        cursor.addLine(to: CGPoint(x: cursorX, y: 130))
                        context.stroke(cursor, with: .color(Theme.accent.opacity(isPlaying ? 1 : 0.5)), lineWidth: 2)
                    }
                }
                .frame(width: scoreWidth, height: 176)
            }

            Text("Guitar tablature")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            ScrollView(.horizontal, showsIndicators: true) {
                Canvas { context, size in
                    for string in 0..<6 {
                        let y = CGFloat(40 + string * 19)
                        var line = Path()
                        line.move(to: CGPoint(x: 12, y: y))
                        line.addLine(to: CGPoint(x: size.width - 12, y: y))
                        context.stroke(line, with: .color(.white.opacity(0.42)), lineWidth: 1)
                    }
                    for event in arranged {
                        let x = CGFloat(event.event.startTime * 92 + 78)
                        guard let position = event.position else {
                            context.draw(Text("?").font(.system(size: 13, weight: .bold)).foregroundColor(Theme.accent),
                                         at: CGPoint(x: x, y: 95))
                            continue
                        }
                        let y = CGFloat(40 + (position.stringNumber - 1) * 19)
                        let label = event.event.confidence < 0.5 ? "\(position.fret)?" : "\(position.fret)"
                        let text = Text(label)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.accent)
                        context.draw(text, at: CGPoint(x: x, y: y))
                    }
                    {
                        let cursorX = CGFloat(currentTime * 92 + 78)
                        var cursor = Path()
                        cursor.move(to: CGPoint(x: cursorX, y: 30))
                        cursor.addLine(to: CGPoint(x: cursorX, y: 145))
                        context.stroke(cursor, with: .color(Theme.accent.opacity(isPlaying ? 1 : 0.5)), lineWidth: 2)
                    }
                    for string in 0..<6 {
                        let y = CGFloat(40 + string * 19)
                        context.draw(Text("\(string + 1)").font(.system(size: 9, weight: .medium))
                            .foregroundColor(.white.opacity(0.6)), at: CGPoint(x: 10, y: y - 9))
                    }
                }
                .frame(width: scoreWidth, height: 154)
            }

            HStack(spacing: 12) {
                Label("Lower-confidence notes have a ?", systemImage: "questionmark.circle")
                Spacer()
                Text("Time-aligned to the guitar recording")
            }
            .font(.caption2)
            .foregroundStyle(Theme.tertiaryText)
        }
        .card()
    }

    private static func staffPosition(for midi: Int) -> (CGFloat, Bool) {
        let pitchClass = ((midi % 12) + 12) % 12
        let letters = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6]
        let sharp = [false, true, false, true, false, false, true, false, true, false, true, false]
        let octave = midi / 12 - 1
        let diatonicStep = octave * 7 + letters[pitchClass] - (4 * 7 + 2) // E4 is bottom line.
        return (CGFloat(118 - diatonicStep * 8), sharp[pitchClass])
    }
}
