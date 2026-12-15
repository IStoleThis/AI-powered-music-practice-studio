import SwiftUI

/// A conventional, measure-based score view. Audio timing is quantized to sixteenths;
/// guitar and bass notes use their standard written-octave convention.
struct InstrumentSheetMusicView: View {
    let arrangement: SheetMusicArrangement
    let currentTime: TimeInterval

    private let lineSpacing: CGFloat = 14
    private var systemHeight: CGFloat { arrangement.instrument == .piano ? 196 : 150 }

    private var measures: [ScoreMeasure] { SheetMusicComposer.measures(for: arrangement) }

    var body: some View {
        GeometryReader { geometry in
            let measuresPerSystem = geometry.size.width < 480 ? 1 : 2
            let systems = max(1, Int(ceil(Double(measures.count) / Double(measuresPerSystem))))
            ScrollView(.vertical, showsIndicators: true) {
                Canvas { context, size in
                    drawScore(in: &context, size: size, measuresPerSystem: measuresPerSystem)
                }
                .frame(width: geometry.size.width, height: CGFloat(systems) * systemHeight + 12)
            }
            .frame(maxWidth: .infinity, maxHeight: 430)
        }
        .frame(height: 430)
        .accessibilityLabel("\(arrangement.instrument.title) sheet music, \(arrangement.timeNumerator) over \(arrangement.timeDenominator), \(arrangement.tempoBPM) beats per minute")
    }

    private func drawScore(in context: inout GraphicsContext, size: CGSize, measuresPerSystem: Int) {
        let ink = Color.white.opacity(0.9)
        let staffInk = Color.white.opacity(0.6)
        let measureLength = CGFloat(SheetMusicComposer.measureLength(for: arrangement))
        let systemCount = max(1, Int(ceil(Double(measures.count) / Double(measuresPerSystem))))

        for system in 0..<systemCount {
            let firstMeasureIndex = system * measuresPerSystem
            let systemY = CGFloat(system) * systemHeight
            let pianoGrandStaff = arrangement.instrument == .piano
            let staffTop = systemY + (pianoGrandStaff ? 31 : 49)
            let staffBottom = staffTop + 4 * lineSpacing
            let bassStaffTop = pianoGrandStaff ? staffBottom + 20 : nil
            let bassStaffBottom = bassStaffTop.map { $0 + 4 * lineSpacing }
            let scoreBottom = bassStaffBottom ?? staffBottom
            let keyWidth = CGFloat(arrangement.instrument == .drums ? 0 : abs(arrangement.keySignatureFifths)) * 8
            let musicStartX = 86 + keyWidth
            let measureWidth = max(90, (size.width - musicStartX - 8) / CGFloat(measuresPerSystem))
            let systemEndX = musicStartX + measureWidth * CGFloat(measuresPerSystem)

            context.draw(
                Text(system == 0 ? "\(arrangement.instrument.title) · \(arrangement.tempoBPM) BPM" : "\(arrangement.instrument.title)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(Color.white.opacity(0.58)),
                at: CGPoint(x: 12, y: systemY + 12),
                anchor: .leading
            )

            var staff = Path()
            for top in [staffTop] + (bassStaffTop.map { [$0] } ?? []) {
                for line in 0..<5 {
                    let y = top + CGFloat(line) * lineSpacing
                    staff.move(to: CGPoint(x: 10, y: y))
                    staff.addLine(to: CGPoint(x: min(size.width - 6, systemEndX), y: y))
                }
            }
            context.stroke(staff, with: .color(staffInk), lineWidth: 0.85)

            let upperClef: ScoreClef = arrangement.instrument == .drums ? .percussion : .treble
            drawClef(in: &context, x: 28, y: (staffTop + staffBottom) / 2, clef: upperClef, color: ink)
            drawKeySignature(in: &context, x: 54, staffBottom: staffBottom, color: ink)
            let meterX = 54 + keyWidth + 5
            if let bassStaffTop, let bassStaffBottom {
                drawClef(in: &context, x: 28, y: (bassStaffTop + bassStaffBottom) / 2, clef: .bass, color: ink)
                drawKeySignature(in: &context, x: 54, staffBottom: bassStaffBottom, bassClef: true, color: ink)
                drawGrandStaffBrace(in: &context, x: 10, top: staffTop, bottom: bassStaffBottom, color: staffInk)
                drawGrandTimeSignature(in: &context, x: meterX, top: staffTop, bottom: bassStaffBottom, color: ink)
            } else {
                drawTimeSignature(in: &context, x: meterX, staffTop: staffTop, color: ink)
            }

            for localMeasure in 0..<measuresPerSystem {
                let measureIndex = firstMeasureIndex + localMeasure
                guard measureIndex < measures.count else { continue }
                let measure = measures[measureIndex]
                let left = musicStartX + CGFloat(localMeasure) * measureWidth
                let right = left + measureWidth
                var barline = Path()
                barline.move(to: CGPoint(x: left, y: staffTop))
                barline.addLine(to: CGPoint(x: left, y: scoreBottom))
                context.stroke(barline, with: .color(staffInk.opacity(0.7)), lineWidth: 0.8)
                context.draw(
                    Text("\(measure.number)")
                        .font(.system(size: 8, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundColor(Color.white.opacity(0.45)),
                    at: CGPoint(x: left + 2, y: staffTop - 9),
                    anchor: .leading
                )

                var accidentals: [String: Int] = [:]
                let groups = Dictionary(grouping: measure.events, by: { $0.startBeat })
                for beat in groups.keys.sorted() {
                    guard let events = groups[beat] else { continue }
                    let x = left + 6 + CGFloat(beat / measureLength) * (measureWidth - 12)
                    for event in events {
                        if event.isRest {
                            drawRest(event, at: CGPoint(x: x, y: staffTop + 2 * lineSpacing), in: &context, color: ink)
                        } else {
                            let noteUsesBassClef = arrangement.instrument == .bass ||
                                (arrangement.instrument == .piano && (event.midiPitch ?? 60) < 60)
                            let noteStaffBottom = noteUsesBassClef ? (bassStaffBottom ?? staffBottom) : staffBottom
                            drawNote(event, atX: x, staffBottom: noteStaffBottom,
                                     bassClef: noteUsesBassClef,
                                     accidentals: &accidentals, in: &context, color: ink)
                        }
                    }
                }

                var rightBarline = Path()
                rightBarline.move(to: CGPoint(x: right, y: staffTop))
                rightBarline.addLine(to: CGPoint(x: right, y: scoreBottom))
                context.stroke(rightBarline, with: .color(staffInk), lineWidth: 0.95)
            }

            let playbackBeat = currentTime * Double(arrangement.tempoBPM) / 60
            let playbackMeasure = Int(playbackBeat / Double(measureLength))
            if playbackMeasure >= firstMeasureIndex && playbackMeasure < firstMeasureIndex + measuresPerSystem,
               playbackMeasure < measures.count {
                let localMeasure = playbackMeasure - firstMeasureIndex
                let left = musicStartX + CGFloat(localMeasure) * measureWidth
                let beatInMeasure = playbackBeat - Double(playbackMeasure) * Double(measureLength)
                let x = left + 6 + CGFloat(beatInMeasure / Double(measureLength)) * (measureWidth - 12)
                var playhead = Path()
                playhead.move(to: CGPoint(x: x, y: staffTop - 4))
                playhead.addLine(to: CGPoint(x: x, y: scoreBottom + 8))
                context.stroke(playhead, with: .color(Theme.accent.opacity(0.9)), lineWidth: 1.6)
            }
        }
    }

    private enum ScoreClef {
        case treble, bass, percussion
    }

    private func drawClef(in context: inout GraphicsContext, x: CGFloat, y: CGFloat,
                          clef: ScoreClef, color: Color) {
        let symbol = switch clef {
        case .treble: "𝄞"
        case .bass: "𝄢"
        case .percussion: "𝄥"
        }
        context.draw(
            Text(symbol)
                .font(.system(size: 54, weight: .regular, design: .serif))
                .foregroundColor(color),
            at: CGPoint(x: x, y: y + 1)
        )
    }

    private func drawKeySignature(in context: inout GraphicsContext, x: CGFloat, staffBottom: CGFloat,
                                  bassClef: Bool = false, color: Color) {
        let fifths = arrangement.instrument == .drums ? 0 : arrangement.keySignatureFifths
        guard fifths != 0 else { return }
        let sharpOrder = [3, 0, 4, 1, 5, 2, 6]
        let flatOrder = [6, 2, 5, 1, 4, 0, 3]
        let sharpSteps = [8, 5, 9, 6, 3, 7, 4]
        let flatSteps = [4, 7, 3, 6, 2, 5, 1]
        let count = abs(fifths)
        for index in 0..<count {
            let letter = fifths > 0 ? sharpOrder[index] : flatOrder[index]
            let step = arrangement.instrument == .bass || bassClef
                ? bassKeyStep(letter: letter, fifths: fifths)
                : (fifths > 0 ? sharpSteps[index] : flatSteps[index])
            let symbol = fifths > 0 ? "♯" : "♭"
            context.draw(
                Text(symbol)
                    .font(.system(size: 16, weight: .regular, design: .serif))
                    .foregroundColor(color),
                at: CGPoint(x: x + CGFloat(index) * 8, y: staffBottom - CGFloat(step) * lineSpacing / 2)
            )
        }
    }

    private func bassKeyStep(letter: Int, fifths: Int) -> Int {
        let sharpSteps = [6, 3, 7, 4, 1, 5, 2]
        let flatSteps = [2, 5, 1, 4, 0, 3, -1]
        let order = fifths > 0 ? [3, 0, 4, 1, 5, 2, 6] : [6, 2, 5, 1, 4, 0, 3]
        let steps = fifths > 0 ? sharpSteps : flatSteps
        return steps[order.firstIndex(of: letter) ?? 0]
    }

    private func drawTimeSignature(in context: inout GraphicsContext, x: CGFloat, staffTop: CGFloat, color: Color) {
        let top = CGPoint(x: x, y: staffTop + 16)
        let bottom = CGPoint(x: x, y: staffTop + 43)
        for (value, point) in [(arrangement.timeNumerator, top), (arrangement.timeDenominator, bottom)] {
            context.draw(
                Text("\(value)")
                    .font(.system(size: 20, weight: .bold, design: .serif).monospacedDigit())
                    .foregroundColor(color),
                at: point
            )
        }
    }

    private func drawGrandTimeSignature(in context: inout GraphicsContext, x: CGFloat,
                                        top: CGFloat, bottom: CGFloat, color: Color) {
        let center = (top + bottom) / 2
        for (value, y) in [(arrangement.timeNumerator, center - 11), (arrangement.timeDenominator, center + 11)] {
            context.draw(
                Text("\(value)")
                    .font(.system(size: 20, weight: .bold, design: .serif).monospacedDigit())
                    .foregroundColor(color),
                at: CGPoint(x: x, y: y)
            )
        }
    }

    private func drawGrandStaffBrace(in context: inout GraphicsContext, x: CGFloat,
                                     top: CGFloat, bottom: CGFloat, color: Color) {
        let center = (top + bottom) / 2
        var brace = Path()
        brace.move(to: CGPoint(x: x + 8, y: top))
        brace.addCurve(to: CGPoint(x: x + 4, y: center - 7),
                       control1: CGPoint(x: x - 2, y: top + 10),
                       control2: CGPoint(x: x - 2, y: center - 18))
        brace.addCurve(to: CGPoint(x: x + 4, y: center + 7),
                       control1: CGPoint(x: x + 11, y: center - 3),
                       control2: CGPoint(x: x + 11, y: center + 3))
        brace.addCurve(to: CGPoint(x: x + 8, y: bottom),
                       control1: CGPoint(x: x - 2, y: center + 18),
                       control2: CGPoint(x: x - 2, y: bottom - 10))
        context.stroke(brace, with: .color(color), lineWidth: 1.6)
    }

    private func drawNote(_ event: ScoreEvent, atX x: CGFloat, staffBottom: CGFloat,
                          bassClef: Bool = false,
                          accidentals: inout [String: Int], in context: inout GraphicsContext, color: Color) {
        guard let midi = event.midiPitch else { return }
        let step: Int
        var accidental: String?
        if arrangement.instrument == .drums {
            step = midi == 36 ? 0 : (midi == 42 ? 8 : 4)
        } else {
            let writtenMIDI = SheetMusicComposer.writtenMIDI(midi, for: arrangement.instrument)
            let spelling = SheetMusicComposer.spell(writtenMIDI, keyFifths: arrangement.keySignatureFifths)
            let usesBassClef = arrangement.instrument == .bass || bassClef
            let baseline = usesBassClef ? (2 * 7 + 4) : (4 * 7 + 2) // G2 / E4 bottom lines.
            step = spelling.octave * 7 + spelling.staffLetterIndex - baseline
            let keyAlter = SheetMusicComposer.keyAlteration(for: spelling.staffLetterIndex, fifths: arrangement.keySignatureFifths)
            let stateKey = "\(spelling.step)\(spelling.octave)"
            let priorAlter = accidentals[stateKey] ?? keyAlter
            if spelling.alter != priorAlter {
                accidental = spelling.alter == 0 ? "♮" : spelling.accidentalSymbol
            }
            accidentals[stateKey] = spelling.alter
        }

        let y = staffBottom - CGFloat(step) * lineSpacing / 2
        if step <= -2 {
            for ledger in stride(from: -2, through: step, by: -2) {
                drawLedger(x: x, y: staffBottom - CGFloat(ledger) * lineSpacing / 2, in: &context, color: color)
            }
        } else if step >= 10 {
            for ledger in stride(from: 10, through: step, by: 2) {
                drawLedger(x: x, y: staffBottom - CGFloat(ledger) * lineSpacing / 2, in: &context, color: color)
            }
        }

        if let accidental {
            context.draw(
                Text(accidental)
                    .font(.system(size: 15, weight: .regular, design: .serif))
                    .foregroundColor(color),
                at: CGPoint(x: x - 10, y: y)
            )
        }

        let rhythm = SheetMusicComposer.rhythm(for: event.durationBeats)
        let hollow = rhythm.type == "half" || rhythm.type == "whole" || rhythm.type == "breve"
        let head = CGRect(x: x - 4.7, y: y - 3.3, width: 9.4, height: 6.6)
        if arrangement.instrument == .drums && midi == 42 {
            var cross = Path()
            cross.move(to: CGPoint(x: x - 4, y: y - 4))
            cross.addLine(to: CGPoint(x: x + 4, y: y + 4))
            cross.move(to: CGPoint(x: x - 4, y: y + 4))
            cross.addLine(to: CGPoint(x: x + 4, y: y - 4))
            context.stroke(cross, with: .color(color), lineWidth: 1.6)
        } else if hollow {
            context.stroke(Path(ellipseIn: head), with: .color(color), lineWidth: 1.5)
        } else {
            context.fill(Path(ellipseIn: head), with: .color(color))
        }

        if rhythm.type != "whole" && rhythm.type != "breve" {
            let stemUp = step < 4
            let stemX = stemUp ? x + 4.3 : x - 4.3
            let stemEnd = y + (stemUp ? -28 : 28)
            var stem = Path()
            stem.move(to: CGPoint(x: stemX, y: y))
            stem.addLine(to: CGPoint(x: stemX, y: stemEnd))
            context.stroke(stem, with: .color(color), lineWidth: 1.2)
            let flagCount = rhythm.type == "32nd" ? 3 : (rhythm.type == "16th" ? 2 : (rhythm.type == "eighth" ? 1 : 0))
            if flagCount > 0 {
                for flag in 0..<flagCount {
                    let offset = CGFloat(flag) * 6
                    var path = Path()
                    if stemUp {
                        path.move(to: CGPoint(x: stemX, y: stemEnd + offset))
                        path.addCurve(to: CGPoint(x: stemX + 8, y: stemEnd + 10 + offset),
                                      control1: CGPoint(x: stemX + 11, y: stemEnd + 2 + offset),
                                      control2: CGPoint(x: stemX + 11, y: stemEnd + 7 + offset))
                        path.addLine(to: CGPoint(x: stemX + 3, y: stemEnd + 7 + offset))
                        path.addCurve(to: CGPoint(x: stemX, y: stemEnd + offset),
                                      control1: CGPoint(x: stemX + 7, y: stemEnd + 3 + offset),
                                      control2: CGPoint(x: stemX + 4, y: stemEnd + 1 + offset))
                    } else {
                        path.move(to: CGPoint(x: stemX, y: stemEnd - offset))
                        path.addCurve(to: CGPoint(x: stemX - 8, y: stemEnd - 10 - offset),
                                      control1: CGPoint(x: stemX - 11, y: stemEnd - 2 - offset),
                                      control2: CGPoint(x: stemX - 11, y: stemEnd - 7 - offset))
                        path.addLine(to: CGPoint(x: stemX - 3, y: stemEnd - 7 - offset))
                        path.addCurve(to: CGPoint(x: stemX, y: stemEnd - offset),
                                      control1: CGPoint(x: stemX - 7, y: stemEnd - 3 - offset),
                                      control2: CGPoint(x: stemX - 4, y: stemEnd - 1 - offset))
                    }
                    path.closeSubpath()
                    context.fill(path, with: .color(color))
                }
            }
        }

        if rhythm.dots > 0 {
            for dot in 0..<rhythm.dots {
                let dotPath = Path(ellipseIn: CGRect(x: x + 6 + CGFloat(dot) * 4, y: y - 1.2, width: 2.4, height: 2.4))
                context.fill(dotPath, with: .color(color))
            }
        }

        if event.tieToNext {
            var tie = Path()
            tie.move(to: CGPoint(x: x + 5, y: y + 5))
            tie.addQuadCurve(to: CGPoint(x: x + 17, y: y + 5), control: CGPoint(x: x + 11, y: y + 12))
            context.stroke(tie, with: .color(color.opacity(0.75)), lineWidth: 1)
        }
        if event.tieFromPrevious {
            var tie = Path()
            tie.move(to: CGPoint(x: x - 17, y: y + 5))
            tie.addQuadCurve(to: CGPoint(x: x - 5, y: y + 5), control: CGPoint(x: x - 11, y: y + 12))
            context.stroke(tie, with: .color(color.opacity(0.75)), lineWidth: 1)
        }
    }

    private func drawRest(_ event: ScoreEvent, at point: CGPoint, in context: inout GraphicsContext, color: Color) {
        let rhythm = SheetMusicComposer.rhythm(for: event.durationBeats)
        let glyph: String
        switch rhythm.type {
        case "whole": glyph = "𝄻"
        case "half": glyph = "𝄼"
        case "eighth": glyph = "𝄾"
        case "16th": glyph = "𝄿"
        case "32nd": glyph = "𝅀"
        default: glyph = "𝄽"
        }
        context.draw(
            Text(glyph)
                .font(.system(size: 23, weight: .regular, design: .serif))
                .foregroundColor(color.opacity(0.8)),
            at: point
        )
        if rhythm.dots > 0 {
            let dot = Path(ellipseIn: CGRect(x: point.x + 10, y: point.y - 2, width: 2.5, height: 2.5))
            context.fill(dot, with: .color(color))
        }
    }

    private func drawLedger(x: CGFloat, y: CGFloat, in context: inout GraphicsContext, color: Color) {
        var path = Path()
        path.move(to: CGPoint(x: x - 8, y: y))
        path.addLine(to: CGPoint(x: x + 8, y: y))
        context.stroke(path, with: .color(color.opacity(0.8)), lineWidth: 0.8)
    }
}
