import SwiftUI

/// Interactive guitar neck drawn like a chord chart: nut at the top, low E on the left.
/// Notes: tap a string at any fret to see the note, how to fret it, and hear it.
/// Chords: pick one from the library, or put one finger per string to build a shape, see its name, and
/// strum it.
struct GuitarFretboardView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case notes, chords
        var id: String { rawValue }
        var title: String { self == .notes ? "Notes" : "Chords" }
    }

    private struct Position: Equatable {
        let string: Int  // 0 = low E ... 5 = high e
        let fret: Int    // 0 = open
    }

    private static let openMIDI = [40, 45, 50, 55, 59, 64]   // E2 A2 D3 G3 B3 E4
    private static let stringNames = ["E", "A", "D", "G", "B", "e"]
    private static let fretCount = 12

    @State private var mode: Mode = DemoContent.flag("screenshotChord") ? .chords : .notes
    @State private var selection = Position(string: 1, fret: 3)   // C on the A string
    @State private var showAllNotes = DemoContent.flag("screenshotAllNotes")
    /// The chord shape: a fret for each string that is played (0 = open).
    @State private var chord: [Int: Int] = DemoContent.flag("screenshotChord") ? [1: 3, 2: 2, 3: 0, 4: 1, 5: 0] : [:]
    /// The sounding note on each string of the chord, to damp it when the finger is lifted.
    @State private var chordVoices: [Int: Int] = [:]
    @State private var showsLibrary = DemoContent.flag("screenshotChordLibrary")

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 10) {
                        Picker("Mode", selection: $mode) {
                            ForEach(Mode.allCases) { option in Text(option.title).tag(option) }
                        }
                        .pickerStyle(.segmented)
                        Toggle(isOn: $showAllNotes.animation(.easeOut(duration: 0.2))) {
                            Label("All notes", systemImage: showAllNotes ? "eye.fill" : "eye")
                                .font(.subheadline.weight(.semibold))
                        }
                        .toggleStyle(.button)
                        .tint(Theme.accent)
                        .fixedSize()
                        .accessibilityLabel("Show every note on the neck")
                    }
                    if mode == .notes {
                        noteCard
                    } else {
                        // The chord's name stays next to the neck, where a shape is built.
                        ChordLibraryCard(selected: knownChord, onSelect: show, onSeeAll: { showsLibrary = true })
                        chordCard
                    }
                    neck
                        .card(padding: 14)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 28)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(AppBackground())
            .navigationTitle("Fretboard")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { NotePlayer.shared.stopAll() }
            .onChange(of: mode) { _ in
                NotePlayer.shared.stopAll()
                chordVoices = [:]
            }
            .sheet(isPresented: $showsLibrary) {
                ChordLibrarySheet(selected: knownChord, onSelect: show)
            }
        }
    }

    // MARK: - Notes mode

    private var selectedMIDI: Int { Self.openMIDI[selection.string] + selection.fret }

    private var noteCard: some View {
        HStack(spacing: 16) {
            VStack(spacing: 0) {
                Text(Self.noteLetter(selectedMIDI))
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                Text("\(Self.octave(selectedMIDI))")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .frame(width: 78, height: 78)
            .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: Theme.accent.opacity(0.4), radius: 14, y: 6)

            VStack(alignment: .leading, spacing: 5) {
                Text(positionTitle)
                    .font(.rounded(.headline, weight: .bold))
                Text(instruction)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private var positionTitle: String {
        let name = selection.string == 5 ? "High E" : (selection.string == 0 ? "Low E" : Self.stringNames[selection.string])
        return selection.fret == 0
            ? "Open \(name) string"
            : "\(name) string · \(Self.ordinal(selection.fret)) fret"
    }

    private var instruction: String {
        switch selection.fret {
        case 0:
            return "Pluck the string without pressing any fret."
        case 1...4:
            let fingers = ["index", "middle", "ring", "little"]
            return "Press just behind fret \(selection.fret) with your \(fingers[selection.fret - 1]) finger, then pluck."
        default:
            return "Move your hand up so your index finger sits near fret \(selection.fret), then press just behind it."
        }
    }

    // MARK: - Chords mode

    private var chordMIDI: [Int] {
        chord.sorted { $0.key < $1.key }.map { Self.openMIDI[$0.key] + $0.value }
    }

    /// The shape on the neck, when it is one from the library.
    private var knownChord: GuitarChord? { ChordLibrary.chord(withFrets: chord) }
    private var chordName: String? { knownChord?.name ?? Self.chordName(chordMIDI) }

    /// The chord's notes, spelled the way the chord is: E♭ in Cm, D♯ in B.
    private func chordNotes(_ midis: [Int], in name: String?) -> [String] {
        name.map { GuitarChord.noteNames(midis, in: $0) } ?? midis.map(Self.noteLetter)
    }

    /// Puts a chord from the library on the neck and plays it.
    private func show(_ known: GuitarChord) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
            chord = Dictionary(uniqueKeysWithValues: known.frets.enumerated().compactMap { string, fret in fret.map { (string, $0) } })
        }
        strumChord()
    }

    private var chordCard: some View {
        let notes = chordMIDI
        let known = knownChord
        let name = chordName
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Group {
                    if let name {
                        Text(name)
                            .font(.system(size: 30, weight: .heavy, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.45)
                            .padding(.horizontal, 6)
                    } else {
                        Image(systemName: notes.isEmpty ? "hand.point.up.left.fill" : "music.note")
                            .font(.system(size: 28, weight: .bold))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 78, height: 78)
                .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: Theme.accent.opacity(0.4), radius: 14, y: 6)

                VStack(alignment: .leading, spacing: 5) {
                    Text(known?.fullName ?? name.map { "\($0) chord" } ?? (notes.isEmpty ? "Build a chord" : "Your chord"))
                        .font(.rounded(.headline, weight: .bold))
                    Text(notes.isEmpty
                         ? "Tap a fret on each string you want to play, or the row above the nut for an open string. Or pick one above."
                         : chordNotes(notes, in: name).joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            // The shape as a chord chart writes it: a fret per string, × where a string isn't played.
            HStack(spacing: 6) {
                ForEach(0..<6, id: \.self) { string in
                    VStack(spacing: 4) {
                        Text(chord[string].map { "\($0)" } ?? "×")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundStyle(chord[string] == nil ? Theme.tertiaryText : Color.white)
                        Text(Self.stringNames[string])
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(chord[string] == nil ? 0.04 : 0.10),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chordAccessibilityLabel)

            HStack(spacing: 12) {
                Button(action: clearChord) {
                    Label("Clear", systemImage: "xmark")
                }
                .buttonStyle(GlassButtonStyle(compact: true))
                .disabled(chord.isEmpty)
                Button(action: strumChord) {
                    Label("Strum", systemImage: "guitars.fill")
                }
                .buttonStyle(GradientButtonStyle(compact: true))
                .disabled(chord.isEmpty)
            }
        }
        .card()
    }

    private var chordAccessibilityLabel: String {
        let strings = ["low E", "A", "D", "G", "B", "high E"]
        let parts = (0..<6).map { string -> String in
            guard let fret = chord[string] else { return "\(strings[string]) not played" }
            return fret == 0 ? "\(strings[string]) open" : "\(strings[string]) fret \(fret)"
        }
        return "Chord shape: " + parts.joined(separator: ", ")
    }

    private func strumChord() {
        Haptics.tap()
        let notes = chord.sorted { $0.key < $1.key }.map { (midi: Self.openMIDI[$0.key] + $0.value, string: $0.key) }
        NotePlayer.shared.strum(notes)
        chordVoices = [:]
    }

    private func clearChord() {
        Haptics.selection()
        for id in chordVoices.values { NotePlayer.shared.release(id) }
        chordVoices = [:]
        withAnimation(.easeOut(duration: 0.15)) { chord = [:] }
    }

    // MARK: - Neck

    private func isHighlighted(_ position: Position) -> Bool {
        mode == .notes ? position == selection : chord[position.string] == position.fret
    }

    private var neck: some View {
        let chordName = mode == .chords ? chordName : nil
        return GeometryReader { geometry in
            let labelWidth: CGFloat = 26
            let width = geometry.size.width - labelWidth
            let stringSpacing = width / 6
            let openRow: CGFloat = 44
            let nut: CGFloat = 9
            let row = (geometry.size.height - openRow - nut) / CGFloat(Self.fretCount)

            ZStack(alignment: .topLeading) {
                // Fret numbers.
                ForEach(1...Self.fretCount, id: \.self) { fret in
                    Text("\(fret)")
                        .font(.system(size: 11, weight: [3, 5, 7, 9, 12].contains(fret) ? .heavy : .medium,
                                      design: .rounded))
                        .foregroundStyle([3, 5, 7, 9, 12].contains(fret) ? Theme.secondaryText : Theme.tertiaryText)
                        .frame(width: labelWidth, height: row)
                        .offset(y: openRow + nut + row * CGFloat(fret - 1))
                }

                Canvas { context, size in
                    drawNeck(in: &context, size: size, stringSpacing: stringSpacing,
                             openRow: openRow, nut: nut, row: row)
                }
                .frame(width: width)
                .offset(x: labelWidth)

                // Tap targets and note bubbles.
                ForEach(0..<6, id: \.self) { string in
                    ForEach(0...Self.fretCount, id: \.self) { fret in
                        let position = Position(string: string, fret: fret)
                        let highlighted = isHighlighted(position)
                        let muted = mode == .chords && fret == 0 && chord[string] == nil
                        let midi = Self.openMIDI[string] + fret
                        let center = CGPoint(
                            x: labelWidth + stringSpacing * (CGFloat(string) + 0.5),
                            y: fret == 0 ? openRow / 2 : openRow + nut + row * (CGFloat(fret) - 0.5)
                        )
                        ZStack {
                            if highlighted {
                                Circle()
                                    .fill(Theme.accentGradient)
                                    .frame(width: 32, height: 32)
                                    .shadow(color: Theme.accent.opacity(0.9), radius: 10)
                                Text(chordNotes([midi], in: chordName)[0])
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                            } else if showAllNotes {
                                Circle()
                                    .fill(Self.isNatural(midi) ? Color.white.opacity(0.88) : Color.white.opacity(0.35))
                                    .frame(width: 24, height: 24)
                                Text(Self.noteLetter(midi))
                                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Color(red: 0.16, green: 0.10, blue: 0.08))
                            } else if muted {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .heavy))
                                    .foregroundStyle(Theme.tertiaryText)
                            } else if fret == 0 {
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5)
                                    .frame(width: 20, height: 20)
                            }
                        }
                        .frame(width: stringSpacing, height: fret == 0 ? openRow : row)
                        .contentShape(Rectangle())
                        .onTapGesture { tap(position) }
                        .accessibilityElement()
                        .accessibilityLabel(fret == 0
                            ? "Open \(Self.stringNames[string]) string, \(Self.noteLetter(midi))"
                            : "\(Self.stringNames[string]) string, fret \(fret), \(Self.noteLetter(midi))")
                        .accessibilityAddTraits(highlighted ? [.isButton, .isSelected] : .isButton)
                        .position(center)
                    }
                }

                // String names under the neck.
                HStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { string in
                        Text(Self.stringNames[string])
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.tertiaryText)
                            .frame(width: stringSpacing)
                    }
                }
                .offset(x: labelWidth, y: geometry.size.height + 6)
            }
        }
        .frame(height: 620)
        .padding(.bottom, 20)
    }

    private func drawNeck(in context: inout GraphicsContext, size: CGSize, stringSpacing: CGFloat,
                          openRow: CGFloat, nut: CGFloat, row: CGFloat) {
        let woodTop = openRow
        let wood = CGRect(x: 2, y: woodTop, width: size.width - 4, height: size.height - woodTop)
        context.fill(
            Path(roundedRect: wood, cornerRadius: 10, style: .continuous),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.30, green: 0.18, blue: 0.11),
                                  Color(red: 0.20, green: 0.11, blue: 0.07),
                                  Color(red: 0.26, green: 0.15, blue: 0.09)]),
                startPoint: CGPoint(x: wood.minX, y: 0), endPoint: CGPoint(x: wood.maxX, y: 0))
        )

        // Nut.
        context.fill(Path(roundedRect: CGRect(x: 0, y: woodTop, width: size.width, height: nut), cornerRadius: 3),
                     with: .color(Color(red: 0.95, green: 0.91, blue: 0.82)))

        // Inlay dots.
        let inlay = Color(red: 0.93, green: 0.90, blue: 0.84).opacity(0.85)
        for fret in [3, 5, 7, 9, 12] {
            let y = woodTop + nut + row * (CGFloat(fret) - 0.5)
            let xs: [CGFloat] = fret == 12
                ? [stringSpacing * 1.5 + stringSpacing * 0.5, stringSpacing * 3.5 + stringSpacing * 0.5]
                : [size.width / 2]
            for x in xs {
                context.fill(Path(ellipseIn: CGRect(x: x - 6, y: y - 6, width: 12, height: 12)), with: .color(inlay))
            }
        }

        // Fret wires.
        for fret in 1...Self.fretCount {
            let y = woodTop + nut + row * CGFloat(fret)
            context.fill(Path(CGRect(x: 2, y: y - 1.5, width: size.width - 4, height: 3)),
                         with: .linearGradient(Gradient(colors: [Color(white: 0.55), Color(white: 0.92), Color(white: 0.55)]),
                                               startPoint: CGPoint(x: 0, y: y - 1.5), endPoint: CGPoint(x: 0, y: y + 1.5)))
        }

        // Strings: wound bronze for E A D, plain steel for G B e.
        for string in 0..<6 {
            let x = stringSpacing * (CGFloat(string) + 0.5)
            let thickness = 3.2 - CGFloat(string) * 0.38
            let color = string < 3 ? Color(red: 0.86, green: 0.70, blue: 0.48) : Color(white: 0.86)
            context.fill(Path(CGRect(x: x - thickness / 2, y: 0, width: thickness, height: size.height)),
                         with: .color(color))
        }
    }

    private func tap(_ position: Position) {
        Haptics.selection()
        let midi = Self.openMIDI[position.string] + position.fret
        switch mode {
        case .notes:
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selection = position }
            NotePlayer.shared.pluck(midi: midi, string: position.string, velocity: 0.8)
        case .chords:
            if chord[position.string] == position.fret {
                // Lifting the finger: the string stops ringing and leaves the chord.
                if let id = chordVoices.removeValue(forKey: position.string) { NotePlayer.shared.release(id) }
                withAnimation(.easeOut(duration: 0.15)) { chord[position.string] = nil }
            } else {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { chord[position.string] = position.fret }
                chordVoices[position.string] = NotePlayer.shared.pluck(midi: midi, string: position.string, velocity: 0.75)
            }
        }
    }

    // MARK: - Music helpers

    private static let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    private static func noteLetter(_ midi: Int) -> String { names[((midi % 12) + 12) % 12] }
    private static func octave(_ midi: Int) -> Int { midi / 12 - 1 }
    private static func isNatural(_ midi: Int) -> Bool { !noteLetter(midi).contains("♯") }

    private static func ordinal(_ number: Int) -> String {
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

    /// Names common chords (C, Am, G7, Dsus4, E5 ...) from their notes, preferring the lowest
    /// note as the root and writing other bass notes as a slash chord (C/E). Nil when unsure.
    static func chordName(_ midis: [Int]) -> String? {
        guard midis.count >= 2, let lowest = midis.min() else { return nil }
        let spelled = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
        let classes = Set(midis.map { (($0 % 12) + 12) % 12 })
        guard classes.count >= 2 else { return nil }
        let bass = ((lowest % 12) + 12) % 12
        let shapes: [(intervals: Set<Int>, suffix: String)] = [
            ([0, 4, 7], ""), ([0, 3, 7], "m"), ([0, 7], "5"),
            ([0, 4, 7, 10], "7"), ([0, 4, 10], "7"), ([0, 4, 7, 11], "maj7"),
            ([0, 3, 7, 10], "m7"), ([0, 3, 10], "m7"), ([0, 2, 7], "sus2"), ([0, 5, 7], "sus4"),
            ([0, 5, 7, 10], "7sus4"), ([0, 4, 7, 9], "6"), ([0, 3, 7, 9], "m6"), ([0, 2, 4, 7], "add9"),
            ([0, 3, 6], "dim"), ([0, 3, 6, 9], "dim7"), ([0, 3, 6, 10], "m7♭5"), ([0, 4, 8], "aug")
        ]
        let roots = [bass] + classes.subtracting([bass]).sorted()
        for root in roots {
            let intervals = Set(classes.map { ($0 - root + 12) % 12 })
            if let shape = shapes.first(where: { $0.intervals == intervals }) {
                let name = spelled[root] + shape.suffix
                return root == bass ? name : "\(name)/\(spelled[bass])"
            }
        }
        return nil
    }
}
