import SwiftUI

// MARK: - Stars

struct StarsView: View {
    let count: Int
    var size: CGFloat = 14
    var spacing: CGFloat = 2

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: index < count ? "star.fill" : "star")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(index < count ? Theme.accentGold : Theme.tertiaryText)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) of 3 stars")
    }
}

// MARK: - Diagrams

/// What a lesson's left hand does: a chord box for each chord, or the notes on a short neck.
struct LessonDiagrams: View {
    let piece: TabPiece

    var body: some View {
        let chords = piece.chordNames
        if !chords.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(chords, id: \.self) { name in
                        ChordDiagram(name: name, notes: ChordShapes.shape(named: name) ?? [])
                    }
                }
                .padding(.horizontal, 2)
            }
        } else {
            NeckDiagram(notes: piece.positions)
                .frame(height: 156)
        }
    }
}

/// A chord box: strings top to bottom from the nut, dots numbered with the finger to use.
struct ChordDiagram: View {
    let name: String
    let notes: [FrettedNote]

    var body: some View {
        VStack(spacing: 6) {
            Text(name)
                .font(.rounded(.headline, weight: .heavy))
            Canvas { context, size in
                let left: CGFloat = 12, right: CGFloat = 12, top: CGFloat = 18, bottom: CGFloat = 6
                let spacing = (size.width - left - right) / 5
                let rows = 5
                let fretHeight = (size.height - top - bottom) / CGFloat(rows)
                func x(_ string: Int) -> CGFloat { left + CGFloat(6 - string) * spacing }
                for index in 0...rows {
                    let y = top + CGFloat(index) * fretHeight
                    var line = Path()
                    line.move(to: CGPoint(x: left, y: y))
                    line.addLine(to: CGPoint(x: size.width - right, y: y))
                    context.stroke(line, with: .color(index == 0 ? .white : .white.opacity(0.35)), lineWidth: index == 0 ? 3 : 1)
                }
                for string in 1...6 {
                    var line = Path()
                    line.move(to: CGPoint(x: x(string), y: top))
                    line.addLine(to: CGPoint(x: x(string), y: size.height - bottom))
                    context.stroke(line, with: .color(.white.opacity(0.7)), lineWidth: string >= 4 ? 1.6 : 1)
                    let played = notes.first { $0.string == string }
                    let marker = CGPoint(x: x(string), y: 7)
                    if let played, played.fret == 0 {
                        context.stroke(Path(ellipseIn: CGRect(x: marker.x - 4, y: marker.y - 4, width: 8, height: 8)),
                                       with: .color(.white), lineWidth: 1.4)
                    } else if played == nil {
                        context.draw(Text("×").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.tertiaryText), at: marker)
                    }
                }
                for note in notes where note.fret > 0 {
                    let center = CGPoint(x: x(note.string), y: top + (CGFloat(min(note.fret, rows)) - 0.5) * fretHeight)
                    let radius: CGFloat = 8.5
                    context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                                 with: .color(Theme.accent))
                    if let finger = note.finger {
                        context.draw(Text("\(finger)").font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundColor(.white),
                                     at: center)
                    }
                }
            }
            .frame(width: 96, height: 112)
        }
        .padding(10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) chord: " + notes.sorted { $0.string > $1.string }.map { note in
            note.fret == 0 ? "string \(note.string) open" : "string \(note.string) fret \(note.fret), finger \(note.finger ?? 1)"
        }.joined(separator: "; "))
    }
}

/// The notes a lesson uses on a short neck: high E on top, as in tab, numbered with the finger.
struct NeckDiagram: View {
    let notes: [FrettedNote]

    private var lastFret: Int { max(4, (notes.map(\.fret).max() ?? 0) + 1) }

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
            let frets = lastFret
            let fretWidth = width / CGFloat(frets)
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
                    for fret in 0...frets {
                        let x = left + CGFloat(fret) * fretWidth
                        var line = Path()
                        line.move(to: CGPoint(x: x, y: top))
                        line.addLine(to: CGPoint(x: x, y: top + height))
                        context.stroke(line, with: .color(fret == 0 ? .white.opacity(0.9) : .white.opacity(0.3)), lineWidth: fret == 0 ? 3 : 1)
                    }
                    for marker in [3, 5, 7, 9, 12] where marker <= frets {
                        let x = left + (CGFloat(marker) - 0.5) * fretWidth
                        context.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: top + height / 2 - 2.5, width: 5, height: 5)),
                                     with: .color(.white.opacity(0.3)))
                    }
                }
                ForEach(Array(spots.enumerated()), id: \.offset) { item in
                    let note = item.element
                    let x = note.fret == 0 ? left - 9 : left + (CGFloat(note.fret) - 0.5) * fretWidth
                    let y = top + height * CGFloat(note.string - 1) / 5
                    Group {
                        if note.fret == 0 {
                            Circle().strokeBorder(Theme.accent, lineWidth: 2).frame(width: 14, height: 14)
                        } else {
                            Circle()
                                .fill(Theme.accentGradient)
                                .frame(width: 22, height: 22)
                                .overlay {
                                    Text(note.finger.map(String.init) ?? "")
                                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                                        .foregroundStyle(.white)
                                }
                        }
                    }
                    .position(x: x, y: y)
                }
                ForEach(1...frets, id: \.self) { fret in
                    Text("\(fret)")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.tertiaryText)
                        .position(x: left + (CGFloat(fret) - 0.5) * fretWidth, y: 6)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Notes: " + spots.map { note in
            note.fret == 0 ? "string \(note.string) open" : "string \(note.string) fret \(note.fret), finger \(note.finger ?? 1)"
        }.joined(separator: "; "))
    }
}

/// The first bars of a piece as plain text tab.
struct TabPreview: View {
    let piece: TabPiece
    var bars = 2

    private var lines: [String] {
        let limit = Double(bars * piece.beatsPerBar)
        var rows = Array(repeating: "", count: 6)
        var lastBar = 0
        for event in piece.events where event.beat < limit - 0.001 {
            let bar = Int(event.beat / Double(piece.beatsPerBar))
            if bar != lastBar {
                for index in rows.indices { rows[index] += "|" }
                lastBar = bar
            }
            let width = max(2, event.notes.map { String($0.fret).count }.max() ?? 1) + 1
            for string in 1...6 {
                let text = event.notes.first { $0.string == string }.map { String($0.fret) } ?? ""
                rows[string - 1] += "-" + text + String(repeating: "-", count: max(0, width - 1 - text.count))
            }
        }
        let names = ["e", "B", "G", "D", "A", "E"]
        return rows.indices.map { names[$0] + "|" + rows[$0] + "-|" }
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

/// The lesson's steps and tip, above the score while practising.
struct LessonGuideCard: View {
    let lesson: Lesson
    @Binding var isExpanded: Bool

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

            if isExpanded {
                LessonSteps(lesson: lesson)
                if let piece = try? lesson.piece() {
                    LessonDiagrams(piece: piece)
                }
            }
        }
        .card()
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

// MARK: - Finishing

/// Asked after playing a lesson through: did it go well? Then shows what it earned and what's
/// next.
struct LessonCompletionSheet: View {
    /// "Lesson", "Challenge" or "Riff".
    var noun = "Lesson"
    let speed: Double
    /// Records the play and returns what it earned.
    let record: (Double) -> LessonReward
    /// The label for going on (the next lesson, another riff...), worked out once the play is
    /// recorded, since that can open the next lesson. Nil when there's nothing next.
    let nextTitle: () -> String?
    let onNext: () -> Void
    /// Back to the lesson, playing it over and over without asking again.
    let onKeepPracticing: () -> Void
    let onClose: () -> Void

    @State private var reward: LessonReward?
    @State private var next: String?

    private var starsAtThisSpeed: Int { LearningProgress.stars(forSpeed: speed) }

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
            if DemoContent.flag("screenshotLessonDone"), reward == nil { finish(at: speed) }
        }
    }

    private func finish(at speed: Double) {
        let earned = record(speed)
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
                StarsView(count: starsAtThisSpeed, size: 22, spacing: 4)
                Text(speed >= 0.999 ? "At full speed: three stars."
                     : "At \(PlaybackSpeedButton.label(Float(speed))) speed: \(starsAtThisSpeed == 1 ? "one star" : "two stars"). Full speed earns three.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            Button {
                Haptics.success()
                finish(at: speed)
            } label: {
                Label("Yes, I played it", systemImage: "checkmark")
            }
            .buttonStyle(GradientButtonStyle())
            keepPracticing(GlassButtonStyle())
        }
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
            StarsView(count: reward.stars, size: 34, spacing: 8)
            Text(headline(reward))
                .font(.rounded(.title2, weight: .heavy))
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                if reward.points > 0 { pill("+\(reward.points) points", systemImage: "bolt.fill", tint: Theme.accentGold) }
                if let streak = reward.streak, streak > 0 {
                    pill(streak == 1 ? "1 day streak" : "\(streak)-day streak", systemImage: "flame.fill", tint: Theme.accent)
                }
            }
            if reward.stars < 3 {
                Text("Play it at full speed for three stars.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            if reward.leveledUp, let unit = Curriculum.units.first(where: { $0.level == reward.levelAfter }) {
                VStack(spacing: 4) {
                    Eyebrow(text: "Level \(unit.level) unlocked", color: Theme.accentGold)
                    Text(unit.title).font(.rounded(.headline, weight: .bold))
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

    private func headline(_ reward: LessonReward) -> String {
        if reward.leveledUp { return "Level up!" }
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
