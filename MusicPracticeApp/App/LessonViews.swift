import SwiftUI

// MARK: - Stars

struct StarsView: View {
    let count: Int
    /// Adds the crown for playing it faster than written, or from memory.
    var crown = false
    var size: CGFloat = 14
    var spacing: CGFloat = 2

    var body: some View {
        HStack(spacing: spacing) {
            if crown {
                Image(systemName: "crown.fill")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(Theme.accentGradient)
                    .padding(.trailing, spacing)
            }
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: index < count ? "star.fill" : "star")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(index < count ? Theme.accentGold : Theme.tertiaryText)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) of 3 stars" + (crown ? " and a crown" : ""))
    }
}

// MARK: - Diagrams

/// What a lesson's left hand does: a chord box for each chord, or the notes on a short neck.
struct LessonDiagrams: View {
    let piece: TabPiece

    var body: some View {
        let chords = piece.chordNames.compactMap(ChordLibrary.chord(named:))
        let spots = Set(piece.positions.map { $0.string * 100 + $0.fret }).count
        if !chords.isEmpty {
            ChordRow(chords: chords)
        } else if spots <= 32 {
            // Pieces that use the whole neck would only show a wall of dots.
            NeckDiagram(notes: piece.positions)
                .frame(height: 156)
        }
    }
}

/// Chord boxes side by side.
struct ChordRow: View {
    let chords: [GuitarChord]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(chords) { ChordDiagram(chord: $0) }
            }
            .padding(.horizontal, 2)
        }
    }
}

/// A chord box: the neck upright with the low E on the left, dots numbered with the finger to use, and
/// a bar where one finger holds several strings.
struct ChordDiagram: View {
    let chord: GuitarChord
    var isSelected = false
    /// As wide as its column in a grid.
    var fillsWidth = false

    private static let rows = 4

    var body: some View {
        VStack(spacing: 6) {
            Text(chord.name)
                .font(.rounded(.headline, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Canvas { context, size in draw(in: &context, size: size) }
                .frame(width: 92, height: 98)
        }
        .frame(maxWidth: fillsWidth ? .infinity : nil)
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .background(isSelected ? Theme.accent.opacity(0.22) : Color.white.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(isSelected ? Theme.accent : .clear, lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(chord.fullName): " + chord.notes.map { note in
            note.fret == 0 ? "string \(note.string) open" : "string \(note.string) fret \(note.fret), finger \(note.finger ?? 1)"
        }.joined(separator: "; "))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let isUpTheNeck = chord.firstFret > 1
        let left: CGFloat = isUpTheNeck ? 20 : 11, right: CGFloat = isUpTheNeck ? 9 : 11
        let top: CGFloat = 17, bottom: CGFloat = 4
        let spacing = (size.width - left - right) / 5
        let fretHeight = (size.height - top - bottom) / CGFloat(Self.rows)
        func x(_ string: Int) -> CGFloat { left + CGFloat(6 - string) * spacing }
        func y(_ fret: Int) -> CGFloat { top + (CGFloat(fret - chord.firstFret) + 0.5) * fretHeight }

        for index in 0...Self.rows {
            let height = top + CGFloat(index) * fretHeight
            var line = Path()
            line.move(to: CGPoint(x: left, y: height))
            line.addLine(to: CGPoint(x: size.width - right, y: height))
            let isNut = index == 0 && !isUpTheNeck
            context.stroke(line, with: .color(isNut ? .white : .white.opacity(0.35)), lineWidth: isNut ? 3 : 1)
        }
        if isUpTheNeck {
            context.draw(Text("\(chord.firstFret)").font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.secondaryText), at: CGPoint(x: 6, y: y(chord.firstFret)))
        }
        for string in 1...6 {
            var line = Path()
            line.move(to: CGPoint(x: x(string), y: top))
            line.addLine(to: CGPoint(x: x(string), y: size.height - bottom))
            context.stroke(line, with: .color(.white.opacity(0.7)), lineWidth: string >= 4 ? 1.6 : 1)
            let marker = CGPoint(x: x(string), y: 7)
            switch chord.frets[6 - string] {
            case nil:
                context.draw(Text("×").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.tertiaryText), at: marker)
            case 0?:
                context.stroke(Path(ellipseIn: CGRect(x: marker.x - 4, y: marker.y - 4, width: 8, height: 8)),
                               with: .color(.white), lineWidth: 1.4)
            default:
                break
            }
        }

        let radius: CGFloat = 7   // neighbors on the same fret just touch
        func number(_ finger: Int?, at center: CGPoint) {
            guard let finger else { return }
            context.draw(Text("\(finger)").font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundColor(.white), at: center)
        }
        let barre = chord.barre
        if let barre {
            let start = CGPoint(x: x(barre.from), y: y(barre.fret))
            let bar = CGRect(x: start.x - radius, y: start.y - radius, width: x(barre.to) - start.x + 2 * radius, height: 2 * radius)
            context.fill(Path(roundedRect: bar, cornerRadius: radius), with: .color(Theme.accent))
        }
        for note in chord.notes where note.fret > 0 {
            let center = CGPoint(x: x(note.string), y: y(note.fret))
            let isInBarre = barre.map { $0.fret == note.fret && (min($0.from, $0.to)...max($0.from, $0.to)).contains(note.string) } ?? false
            if !isInBarre {
                context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                             with: .color(Theme.accent))
            }
            if !isInBarre || note.string == barre?.from { number(note.finger, at: center) }
        }
    }
}

/// The notes a lesson uses on a short neck: high E on top, as in tab, numbered with the finger. Shows
/// the part of the neck where they are.
struct NeckDiagram: View {
    let notes: [FrettedNote]

    private var frets: ClosedRange<Int> { NeckWindow.frets(around: notes.map(\.fret)) }

    /// One dot for each place on the neck, numbered with the first finger the music uses there.
    private var spots: [FrettedNote] {
        var seen = Set<Int>()
        return notes.filter { seen.insert($0.string * 100 + $0.fret).inserted }
    }

    var body: some View {
        GeometryReader { geometry in
            let left: CGFloat = 22, right: CGFloat = 8, top: CGFloat = 22, bottom: CGFloat = 10
            let width = max(1, geometry.size.width - left - right)
            let height = max(1, geometry.size.height - top - bottom)
            let frets = self.frets
            let fretWidth = width / CGFloat(frets.count)
            let dot = min(22, fretWidth * 0.92)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    context.fill(Path(roundedRect: CGRect(x: left, y: top, width: width, height: height), cornerRadius: 6),
                                 with: .color(Color(red: 0.25, green: 0.15, blue: 0.10)))
                    for row in 0..<6 {
                        let y = top + height * CGFloat(row) / 5
                        var line = Path()
                        line.move(to: CGPoint(x: left, y: y))
                        line.addLine(to: CGPoint(x: left + width, y: y))
                        context.stroke(line, with: .color(row < 3 ? Color(white: 0.82) : Color(red: 0.88, green: 0.72, blue: 0.50)),
                                       lineWidth: row < 3 ? 1.2 : 2)
                    }
                    for wire in 0...frets.count {
                        let x = left + CGFloat(wire) * fretWidth
                        let isNut = wire == 0 && frets.lowerBound == 1
                        var line = Path()
                        line.move(to: CGPoint(x: x, y: top))
                        line.addLine(to: CGPoint(x: x, y: top + height))
                        context.stroke(line, with: .color(isNut ? .white.opacity(0.9) : .white.opacity(0.3)), lineWidth: isNut ? 3 : 1)
                    }
                    for marker in NeckWindow.markers where frets.contains(marker) {
                        let x = left + (CGFloat(marker - frets.lowerBound) + 0.5) * fretWidth
                        context.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: top + height / 2 - 2.5, width: 5, height: 5)),
                                     with: .color(.white.opacity(0.3)))
                    }
                }
                ForEach(Array(spots.enumerated()), id: \.offset) { item in
                    let note = item.element
                    let x = note.fret == 0 ? left - 9 : left + (CGFloat(note.fret - frets.lowerBound) + 0.5) * fretWidth
                    let y = top + height * CGFloat(note.string - 1) / 5
                    let isTap = note.techniques.contains(.tap)
                    Group {
                        if note.fret == 0 {
                            Circle().strokeBorder(Theme.accent, lineWidth: 2).frame(width: 14, height: 14)
                        } else {
                            Circle()
                                .fill(isTap ? AnyShapeStyle(Theme.violet) : AnyShapeStyle(Theme.accentGradient))
                                .frame(width: dot, height: dot)
                                .overlay {
                                    Text(note.finger.map(String.init) ?? (isTap ? "T" : ""))
                                        .font(.system(size: dot * 0.5, weight: .heavy, design: .rounded))
                                        .foregroundStyle(.white)
                                }
                        }
                    }
                    .position(x: x, y: y)
                }
                ForEach(Array(frets), id: \.self) { fret in
                    Text("\(fret)")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.tertiaryText)
                        .position(x: left + (CGFloat(fret - frets.lowerBound) + 0.5) * fretWidth, y: 6)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Notes: " + spots.map { note in
            if note.fret == 0 { return "string \(note.string) open" }
            let how = note.techniques.contains(.tap) ? "tapped" : note.techniques.contains(.harmonic) ? "harmonic" : "finger \(note.finger ?? 1)"
            return "string \(note.string) fret \(note.fret), \(how)"
        }.joined(separator: "; "))
    }
}

/// Which frets to draw for some notes: from the nut for music near it or with open strings, otherwise
/// only the stretch of neck that is used.
enum NeckWindow {
    static let markers = [3, 5, 7, 9, 12, 15, 17, 19, 21, 24]

    static func frets(around used: [Int], atLeast count: Int = 5) -> ClosedRange<Int> {
        let pressed = used.filter { $0 > 0 }
        guard let lowest = pressed.min(), let highest = pressed.max() else { return 1...count }
        if used.contains(0) || lowest < 5 { return 1...max(count, highest + 1) }
        let first = lowest - 1
        return first...max(first + count - 1, highest + 1)
    }
}

/// The first bars of a piece as plain text tab.
struct TabPreview: View {
    let piece: TabPiece
    var bars = 2

    private var lines: [String] {
        var rows = Array(repeating: "", count: 6)
        var lastFret: [Int: Int] = [:]
        var currentBar = 0
        for event in piece.events where event.bar < bars {
            if event.bar != currentBar {
                for index in rows.indices { rows[index] += "|" }
                currentBar = event.bar
            }
            var texts: [Int: String] = [:]
            for note in event.notes {
                texts[note.string] = Self.text(for: note, after: lastFret[note.string])
                lastFret[note.string] = note.fret
            }
            let width = max(1, texts.values.map(\.count).max() ?? 1) + 1
            for string in 1...6 {
                let text = texts[string] ?? ""
                rows[string - 1] += "-" + text + String(repeating: "-", count: max(0, width - 1 - text.count))
            }
        }
        let names = piece.tuning.midi.reversed().map(Tuning.noteName)
        return rows.indices.map { index in
            (index == 0 ? names[0].lowercased() : names[index]) + "|" + rows[index] + "-|"
        }
    }

    /// A note the way text tabs write it: `h7` hammer-on, `p5` pull-off, `/9` slide, `t12` tap, `7b` bend.
    private static func text(for note: FrettedNote, after previous: Int?) -> String {
        let techniques = note.techniques
        if techniques.contains(.dead) { return "x" }
        if techniques.contains(.harmonic) { return "<\(note.fret)>" }
        var text = "\(note.fret)"
        let isHigher = note.fret > (previous ?? 0)
        if techniques.contains(.tap) { text = "t" + text }
        if techniques.contains(.legato) { text = (isHigher ? "h" : "p") + text }
        if techniques.contains(.hammer) { text = "h" + text }
        if techniques.contains(.slide) { text = (isHigher ? "/" : "\\") + text }
        if !techniques.isDisjoint(with: [.bend, .halfBend, .bendRelease]) { text += "b" }
        if techniques.contains(.vibrato) { text += "~" }
        return text
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(lines.enumerated()), id: \.offset) { item in
                    Text(item.element)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize()
                }
            }
            .padding(10)
        }
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityLabel("Tab preview")
    }
}

// MARK: - Guide

/// "How to play it", above the score while practising. Closed until it is needed.
struct GuideCard<Content: View>: View {
    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                CardHeader(title: "How to play it", systemImage: "book.fill", tint: Theme.accentGold) {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.secondaryText)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Hides the steps" : "Shows the steps")

            if isExpanded { content }
        }
        .card()
    }
}

/// The lesson's steps and tip, the signs in its tab and what the hand does.
struct LessonGuideCard: View {
    let lesson: Lesson
    @Binding var isExpanded: Bool

    var body: some View {
        GuideCard(isExpanded: $isExpanded) {
            LessonSteps(lesson: lesson)
            if let piece = try? lesson.piece() {
                TechniqueLegend(techniques: piece.techniques)
                LessonDiagrams(piece: piece)
            }
        }
    }
}

/// Numbered steps, the tip and the credit.
struct LessonSteps: View {
    let lesson: Lesson

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(lesson.steps.enumerated()), id: \.offset) { item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(item.offset + 1)")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Theme.accent.opacity(0.8), in: Circle())
                    Text(item.element)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let tip = lesson.tip {
                Label {
                    Text(tip).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lightbulb.fill").foregroundStyle(Theme.accentGold)
                }
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.accentGold.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if let credit = lesson.credit {
                Text("Music: \(credit) (public domain)")
                    .font(.caption)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
    }
}

/// What the signs in the tab mean, for the techniques a lesson uses.
struct TechniqueLegend: View {
    let techniques: [Technique]
    @State private var isExpanded = false

    var body: some View {
        if !techniques.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "character.book.closed.fill")
                            .foregroundStyle(Theme.violet)
                        Text("Signs in the tab")
                            .font(.rounded(.subheadline, weight: .bold))
                        Text(techniques.prefix(4).map(\.symbol).joined(separator: "  "))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.tertiaryText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.secondaryText)
                            .rotationEffect(.degrees(isExpanded ? 0 : -90))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Signs in the tab")
                .accessibilityHint(isExpanded ? "Hides them" : "Explains them")

                if isExpanded {
                    ForEach(techniques, id: \.self) { technique in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(technique.symbol)
                                .font(.system(size: 12, weight: .bold, design: .serif).italic())
                                .foregroundStyle(technique == .accent ? Theme.accentGold : .white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(width: 46)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(technique.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(technique.instruction)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// Helps to retune the guitar: every string with the note it should have. Tapping one plays it.
struct TuningCard: View {
    let tuning: Tuning
    /// How the guitar is most likely tuned now.
    let from: Tuning
    /// Closes the card once the guitar is in tune, where there is something behind it.
    var onDone: (() -> Void)?

    /// The strings that change, thickest first, and by how many half steps.
    private var changes: [(string: Int, halfSteps: Int)] {
        (1...6).reversed().compactMap { string in
            let halfSteps = tuning.open(string) - from.open(string)
            return halfSteps == 0 ? nil : (string, halfSteps)
        }
    }

    /// "String 6 up from E to F, string 4 down from D to C".
    private var summary: String {
        let parts = changes.map { change in
            "string \(change.string) \(change.halfSteps > 0 ? "up" : "down") from \(Tuning.noteName(from.open(change.string))) to \(Tuning.noteName(tuning.open(change.string)))"
        }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: tuning == .standard ? "Tune back to standard" : "Tune to \(tuning.name) first",
                       systemImage: "tuningfork", tint: Theme.accentGold) {
                if let onDone {
                    Button("I'm in tune", action: onDone)
                        .font(.rounded(.subheadline, weight: .bold))
                        .tint(Theme.accentGold)
                }
            }
            Text(summary + ". Tap a string to hear its note.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach((1...6).reversed(), id: \.self) { string in stringButton(string) }
            }
        }
        .card(tint: Theme.accentGold)
    }

    private func stringButton(_ string: Int) -> some View {
        let halfSteps = tuning.open(string) - from.open(string)
        return Button {
            Haptics.tap()
            NotePlayer.shared.pluck(midi: tuning.open(string), string: 6 - string, velocity: 0.85)
        } label: {
            VStack(spacing: 3) {
                Text("\(string)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.tertiaryText)
                Text(Tuning.noteName(tuning.open(string)))
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(halfSteps == 0 ? Color.white : Theme.accentGold)
                Label("\(abs(halfSteps))", systemImage: halfSteps > 0 ? "arrow.up" : "arrow.down")
                    .font(.caption2.weight(.heavy))
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(Theme.accentGold)
                    .opacity(halfSteps == 0 ? 0 : 1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(halfSteps == 0 ? Color.white.opacity(0.06) : Theme.accentGold.opacity(0.16),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("String \(string): \(Tuning.noteName(tuning.open(string)))")
        .accessibilityValue(halfSteps == 0 ? "Unchanged" : "\(abs(halfSteps)) half steps \(halfSteps > 0 ? "up" : "down")")
        .accessibilityHint("Plays the note")
    }
}

extension Lesson {
    /// How to describe the time signature, when it's worth mentioning: "7/8 time", "Changing time".
    var timeLabel: String? {
        guard let meters = try? piece().meters else { return nil }
        if meters.count > 1 { return "Changing time" }
        return meters.first.flatMap { $0.name == "4/4" ? nil : "\($0.name) time" }
    }

    /// The tuning the guitar most likely has now, if it has to change for this lesson.
    @MainActor var retuning: Tuning? {
        let now = GuitarInHand.tuning ?? (tuning == .standard ? Curriculum.tuning(before: id) : .standard)
        return now == tuning ? nil : now
    }
}

/// The player's own guitar.
@MainActor enum GuitarInHand {
    /// What the player last tuned it to for a lesson or a song. Nil when the app can't know: until then a
    /// lesson goes by the one before it, and a song by standard tuning.
    static var tuning: Tuning?
}

// MARK: - Finishing

/// One run through a lesson, as the practice screen saw it.
struct LessonRun: Equatable {
    var speed: Double
    /// The notes were hidden the whole time.
    var fromMemory = false
}

/// Asked after playing a lesson through: did it go well? Then shows what it earned and what's
/// next.
struct LessonCompletionSheet: View {
    /// "Lesson", "Challenge", "Riff" or "Boss".
    var noun = "Lesson"
    let run: LessonRun
    /// Only course lessons have crowns.
    var hasCrown = false
    /// Stars it takes to finish the lesson.
    var starsToPass = 1
    /// Records the play and returns what it earned.
    let record: (LessonRun) -> LessonReward
    /// The label for going on (the next lesson, another riff...), worked out once the play is
    /// recorded, since that can open the next lesson. Nil when there's nothing next.
    let nextTitle: () -> String?
    let onNext: () -> Void
    /// Back to the lesson, playing it over and over without asking again.
    let onKeepPracticing: () -> Void
    let onClose: () -> Void

    @State private var reward: LessonReward?
    @State private var next: String?

    private var starsAtThisSpeed: Int { LearningProgress.stars(forSpeed: run.speed) }
    private var earnsCrown: Bool { hasCrown && LearningProgress.earnsCrown(speed: run.speed, fromMemory: run.fromMemory) }

    var body: some View {
        ScrollView {
            Group {
                if let reward {
                    result(reward)
                } else {
                    question
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .presentationDetents([.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            if DemoContent.flag("screenshotLessonDone"), reward == nil { finish() }
        }
    }

    private func finish() {
        let earned = record(run)
        next = nextTitle()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { reward = earned }
    }

    private var question: some View {
        VStack(spacing: 18) {
            Image(systemName: "guitars.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 72, height: 72)
                .background(Theme.accent.opacity(0.15), in: Circle())
            Text("Did you play it all the way through?")
                .font(.rounded(.title3, weight: .bold))
                .multilineTextAlignment(.center)
            VStack(spacing: 6) {
                StarsView(count: starsAtThisSpeed, crown: earnsCrown, size: 22, spacing: 4)
                Text(speedNote)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            Button {
                Haptics.success()
                finish()
            } label: {
                Label("Yes, I played it", systemImage: "checkmark")
            }
            .buttonStyle(GradientButtonStyle())
            keepPracticing(GlassButtonStyle())
        }
    }

    private var speedNote: String {
        let speed = PlaybackSpeedButton.label(Float(run.speed))
        if earnsCrown { return run.fromMemory ? "At full speed, from memory: three stars and the crown!" : "At \(speed): three stars and the crown!" }
        if starsAtThisSpeed == 3 { return "At full speed: three stars." }
        if starsAtThisSpeed < starsToPass { return "At \(speed) speed: one star. It takes 0.75× to beat the boss." }
        return "At \(speed) speed: \(starsAtThisSpeed == 1 ? "one star" : "two stars"). Full speed earns three."
    }

    private func keepPracticing<Style: ButtonStyle>(_ style: Style) -> some View {
        VStack(spacing: 8) {
            Button(action: onKeepPracticing) {
                Label("Keep practicing", systemImage: "repeat")
            }
            .buttonStyle(style)
            Text("Repeats the \(noun.lowercased()) without asking again. Tap Done at the top when you've got it.")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func result(_ reward: LessonReward) -> some View {
        VStack(spacing: 16) {
            StarsView(count: reward.stars, crown: reward.crown && hasCrown, size: 34, spacing: 8)
            Text(headline(reward))
                .font(.rounded(.title2, weight: .heavy))
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                if reward.points > 0 { pill("+\(reward.points) points", systemImage: "bolt.fill", tint: Theme.accentGold) }
                if let streak = reward.streak, streak > 0 {
                    pill(streak == 1 ? "1 day streak" : "\(streak)-day streak", systemImage: "flame.fill", tint: Theme.accent)
                }
            }
            if let hint = hint(after: reward) {
                Text(hint)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if reward.leveledUp, let unit = Curriculum.units.first(where: { $0.level == reward.levelAfter }) {
                VStack(spacing: 4) {
                    Eyebrow(text: reward.openedTier.map { "\($0.title) tier unlocked" } ?? "Level \(unit.level) unlocked", color: Theme.accentGold)
                    Text(reward.openedTier == nil ? unit.title : "Level \(unit.level): \(unit.title)")
                        .font(.rounded(.headline, weight: .bold))
                    Text(unit.summary)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(Theme.accentGold.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            if let next {
                Button(action: onNext) {
                    Label(next, systemImage: "arrow.right")
                }
                .buttonStyle(GradientButtonStyle())
            }
            keepPracticing(next == nil ? AnyButtonStyle(GradientButtonStyle()) : AnyButtonStyle(GlassButtonStyle()))
            Button("Back to lessons", action: onClose)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .padding(.top, 2)
        }
    }

    /// What to try next with this lesson.
    private func hint(after reward: LessonReward) -> String? {
        if !reward.isPassed { return "Bosses fall at 0.75× or faster. Slow it down, polish the joins, and come back." }
        if reward.stars < 3 { return "Play it at full speed for three stars." }
        guard hasCrown, !reward.crown else { return nil }
        return "Want the crown? Play it at 1.1×, or at full speed from memory."
    }

    private func headline(_ reward: LessonReward) -> String {
        if !reward.isPassed { return "So close!" }
        if reward.openedTier == .god { return "You're a master. Now for the gods." }
        if noun == "Boss" && reward.previousBest < reward.starsToPass { return "Boss beaten!" }
        if reward.leveledUp { return "Level up!" }
        if reward.isNewCrown && hasCrown { return "Crowned!" }
        if reward.stars == 3 { return reward.isNewBest || reward.previousBest == 0 ? "Perfect!" : "Still perfect!" }
        if reward.isNewBest { return reward.previousBest == 0 ? "\(noun) complete!" : "New best!" }
        return "Nice playing!"
    }

    private func pill(_ text: String, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

/// Lets one button pick between two styles.
struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView

    init<S: ButtonStyle>(_ style: S) {
        make = { AnyView(style.makeBody(configuration: $0)) }
    }

    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
