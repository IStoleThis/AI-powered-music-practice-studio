import SwiftUI

/// Names for places on the neck. Strings count from 0 = low E to 5 = high E.
enum Fretboard {
    static let openMIDI = GuitarFingering.standardTuning
    static let stringNames = ["E", "A", "D", "G", "B", "e"]

    /// "Open low E string", "A string · 3rd fret".
    static func title(string: Int, fret: Int) -> String {
        let name = string == 5 ? "high E" : (string == 0 ? "low E" : stringNames[string])
        guard fret > 0 else { return "Open \(name) string" }
        return "\(name.prefix(1).uppercased())\(name.dropFirst()) string · \(ordinal(fret)) fret"
    }

    static func ordinal(_ number: Int) -> String {
        let suffix: String
        switch number % 100 {
        case 11, 12, 13: suffix = "th"
        default:
            switch number % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(number)\(suffix)"
    }

    static func frequency(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }
}

/// Where everything is on the drawn neck, with the nut at the top and the low E on the left.
/// The drawing, the tap targets and the live lights all share it.
struct NeckLayout {
    static let strings = Fretboard.openMIDI.count
    static let rows = FretboardTimeline.visibleFrets

    var size: CGSize
    /// Fret in the top row; between two whole numbers while the neck slides.
    var firstFret: CGFloat = 1

    /// Room for the fret numbers on the left and the string names underneath.
    let labelWidth: CGFloat = 26
    let nameHeight: CGFloat = 20
    let nut: CGFloat = 9

    var boardHeight: CGFloat { max(1, size.height - nameHeight) }
    /// Space above the nut, where open strings light up.
    var openRow: CGFloat { min(44, max(30, boardHeight * 0.071)) }
    var fretsTop: CGFloat { openRow + nut }
    var row: CGFloat { max(1, boardHeight - fretsTop) / CGFloat(Self.rows) }
    var stringSpacing: CGFloat { max(1, size.width - labelWidth) / CGFloat(Self.strings) }

    func x(ofString string: Int) -> CGFloat {
        labelWidth + stringSpacing * (CGFloat(string) + 0.5)
    }

    func center(string: Int, fret: Int) -> CGPoint {
        CGPoint(x: x(ofString: string),
                y: fret == 0 ? openRow / 2 : fretsTop + row * (CGFloat(fret) - firstFret + 0.5))
    }

    /// Whether at least half of a fret's row is in view.
    func shows(fret: Int) -> Bool {
        let offset = CGFloat(fret) - firstFret
        return fret == 0 || (offset >= -0.5 && offset <= CGFloat(Self.rows) - 0.5)
    }

    func place(at point: CGPoint) -> (string: Int, fret: Int)? {
        let string = Int(((point.x - labelWidth) / stringSpacing).rounded(.down))
        guard (0..<Self.strings).contains(string), point.y >= 0, point.y <= boardHeight else { return nil }
        guard point.y > fretsTop else { return (string, 0) }
        return (string, max(1, Int(((point.y - fretsTop) / row + firstFret).rounded(.down))))
    }
}

/// The guitar neck itself: wood, nut, inlays, frets and strings, with numbers and names.
struct FretboardNeck: View {
    var firstFret: CGFloat = 1

    private static let inlays: Set<Int> = [3, 5, 7, 9, 12, 15, 17, 19, 21, 24]

    var body: some View {
        Canvas { context, size in
            Self.draw(NeckLayout(size: size, firstFret: firstFret), in: &context)
        }
        .accessibilityHidden(true)
    }

    private static func draw(_ layout: NeckLayout, in context: inout GraphicsContext) {
        let left = layout.labelWidth
        let width = layout.size.width - left
        let wood = CGRect(x: left + 2, y: layout.openRow, width: width - 4,
                          height: layout.boardHeight - layout.openRow)
        context.fill(
            Path(roundedRect: wood, cornerRadius: 10, style: .continuous),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.30, green: 0.18, blue: 0.11),
                                  Color(red: 0.20, green: 0.11, blue: 0.07),
                                  Color(red: 0.26, green: 0.15, blue: 0.09)]),
                startPoint: CGPoint(x: wood.minX, y: 0), endPoint: CGPoint(x: wood.maxX, y: 0))
        )

        // The nut, gone once the neck has slid past the first fret.
        let nutOpacity = Double(min(1, max(0, 2 - layout.firstFret)))
        if nutOpacity > 0 {
            context.fill(Path(roundedRect: CGRect(x: left, y: layout.openRow, width: width, height: layout.nut),
                              cornerRadius: 3),
                         with: .color(Color(red: 0.95, green: 0.91, blue: 0.82).opacity(nutOpacity)))
        }

        // Everything that slides: fret numbers, inlay dots and fret wires.
        let top = Int(layout.firstFret.rounded(.down))
        let last = min(GuitarFingering.maximumFret, top + NeckLayout.rows)
        context.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: 0, y: layout.fretsTop - 2, width: layout.size.width,
                                       height: layout.boardHeight - layout.fretsTop + 4)))
            let inlay = Color(red: 0.93, green: 0.90, blue: 0.84).opacity(0.85)
            for fret in top...last {
                let y = layout.center(string: 0, fret: fret).y
                let marked = inlays.contains(fret)
                layer.draw(Text("\(fret)")
                    .font(.system(size: 11, weight: marked ? .heavy : .medium, design: .rounded))
                    .foregroundColor(marked ? Theme.secondaryText : Theme.tertiaryText),
                           at: CGPoint(x: left / 2, y: y))
                guard marked else { continue }
                let xs = fret % 12 == 0 ? [layout.stringSpacing * 2, layout.stringSpacing * 4] : [width / 2]
                for x in xs {
                    layer.fill(Path(ellipseIn: CGRect(x: left + x - 6, y: y - 6, width: 12, height: 12)),
                               with: .color(inlay))
                }
            }
            for fret in max(1, top - 1)...last {
                let y = layout.center(string: 0, fret: fret).y + layout.row / 2
                layer.fill(Path(CGRect(x: left + 2, y: y - 1.5, width: width - 4, height: 3)),
                           with: .linearGradient(
                            Gradient(colors: [Color(white: 0.55), Color(white: 0.92), Color(white: 0.55)]),
                            startPoint: CGPoint(x: 0, y: y - 1.5), endPoint: CGPoint(x: 0, y: y + 1.5)))
            }
        }

        // Strings: wound bronze for E A D, plain steel for G B e.
        for string in 0..<NeckLayout.strings {
            let x = layout.x(ofString: string)
            let thickness = 3.2 - CGFloat(string) * 0.38
            let color = string < 3 ? Color(red: 0.86, green: 0.70, blue: 0.48) : Color(white: 0.86)
            context.fill(Path(CGRect(x: x - thickness / 2, y: 0, width: thickness, height: layout.boardHeight)),
                         with: .color(color))
            context.draw(Text(Fretboard.stringNames[string])
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.tertiaryText),
                         at: CGPoint(x: x, y: layout.boardHeight + 12.5))
        }
    }
}
