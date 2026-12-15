import SwiftUI

/// The neck playing the current song's guitar part: every note and chord lights up where it
/// is fretted as it is heard, with the sound of the extracted guitar track. The back and
/// forward buttons step through the part one note or chord at a time.
struct LiveFretboardView: View {
    @ObservedObject var library: AudioLibrary
    @ObservedObject var transcriber: GuitarTranscriber
    let notePlayer: NotePlayer
    var isSeparating: Bool
    /// The Fretboard tab is the one on screen.
    var isVisible: Bool
    let onShowLibrary: () -> Void
    let onShowPractice: () -> Void
    let onError: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("fretboardGuitarOnly") private var prefersGuitarOnly = true
    @AppStorage("fretboardShowsNext") private var showsNext = true
    @State private var timeline: FretboardTimeline?
    /// A place on the neck that was just tapped.
    @State private var tapped: TappedPlace?

    private struct TappedPlace: Equatable {
        var string: Int
        var fret: Int
        var id = UUID()
    }

    var body: some View {
        Group {
            if library.guitarTranscription != nil, !transcriber.isBusy {
                if let timeline {
                    if timeline.steps.isEmpty { setup } else { player(timeline) }
                } else {
                    Color.clear
                }
            } else {
                setup
            }
        }
        .task(id: library.guitarTranscription) {
            // Takes a few hundredths of a second, also when a score setting changes the grid.
            timeline = library.guitarTranscription.map { FretboardTimeline($0) }
        }
        .onAppear {
            applySound()
            if DemoContent.flag("screenshotLivePlay") { playDemo() }
        }
        .onChange(of: isVisible) { _ in applySound() }
        .onChange(of: prefersGuitarOnly) { _ in applySound() }
        .onChange(of: library.availableStems) { _ in applySound() }
        .onChange(of: library.isAnythingPlaying) { playing in
            // Both hands are on the guitar: keep the screen on while music plays.
            KeepAwake.set(.fretboard, playing && isVisible)
        }
        .onDisappear {
            library.setGuitarOnly(false)
            KeepAwake.set(.fretboard, false)
        }
    }

    /// On this screen the guitar track plays alone unless the reader wants the whole song.
    /// Elsewhere the source chosen on the Practice screen applies again.
    private func applySound() {
        library.setGuitarOnly(isVisible && prefersGuitarOnly)
        KeepAwake.set(.fretboard, isVisible && library.isAnythingPlaying)
    }

    // MARK: - Player

    private func player(_ timeline: FretboardTimeline) -> some View {
        GeometryReader { geometry in
            if geometry.size.width > geometry.size.height {
                sideBySide(timeline)
            } else {
                column(timeline, available: geometry.size.height)
            }
        }
    }

    private func column(_ timeline: FretboardTimeline, available: CGFloat) -> some View {
        let height = min(max(available, 480), 860)
        return ScrollView {
            VStack(spacing: 12) {
                if library.isGuitarTranscriptionOutdated { outdatedNotes }
                nowCard(timeline)
                neck(timeline)
                    .card(padding: 12)
                transport(timeline)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 10)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .frame(height: height)
        }
        .scrollDisabled(height <= available)
    }

    /// With the phone held sideways, the whole neck and the controls only fit next to each other.
    private func sideBySide(_ timeline: FretboardTimeline) -> some View {
        HStack(spacing: 12) {
            neck(timeline)
                .card(padding: 12)
            VStack(spacing: 12) {
                nowCard(timeline)
                Spacer(minLength: 0)
                transport(timeline)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(maxWidth: 1000, maxHeight: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var outdatedNotes: some View {
        HStack(spacing: 10) {
            OutdatedNotesLabel()
            Spacer(minLength: 0)
            Button("Detect again") { library.detectGuitarNotes(using: transcriber, onError: onError) }
                .buttonStyle(GlassButtonStyle(compact: true))
                .fixedSize()
                .disabled(isSeparating || library.guitarStemURL == nil)
        }
    }

    // MARK: - What is being played

    private func nowCard(_ timeline: FretboardTimeline) -> some View {
        let time = library.currentTime
        let isPlaying = library.isAnythingPlaying
        let index = timeline.stepIndex(at: time)
        let step = index.map { timeline.steps[$0] }
        let chord = step == nil ? nil : timeline.chords.span(at: time)?.chord
        return HStack(spacing: 14) {
            Button {
                if let index { hear(index, in: timeline) }
            } label: {
                Group {
                    if let chord {
                        Text(chord.symbol(in: timeline.key))
                    } else if let step {
                        Text(names(of: step, in: timeline))
                    } else {
                        InstrumentIcon(stem: .guitar, size: 28, color: .white)
                    }
                }
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .frame(width: 60, height: 60)
                .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    if step != nil, !isPlaying {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(6)
                    }
                }
                .shadow(color: Theme.accent.opacity(0.35), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(step != nil && !isPlaying)
            .accessibilityLabel("Hear this again")

            VStack(alignment: .leading, spacing: 4) {
                Text(chord?.title(in: timeline.key) ?? (step == nil ? "Ready to play" : "Single notes"))
                    .font(.rounded(.headline, weight: .bold))
                Text(step.map(place) ?? introduction(to: timeline))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)

            Spacer(minLength: 0)

            if let next = timeline.chords.next(after: time) {
                VStack(spacing: 3) {
                    Text("NEXT")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(Theme.tertiaryText)
                    Text(next.chord.symbol(in: timeline.key))
                        .font(.rounded(.headline, weight: .bold))
                        .foregroundStyle(Theme.accentGold)
                }
                .lineLimit(1)
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Next chord \(next.chord.title(in: timeline.key))")
            }
        }
        .card(padding: 12)
    }

    private func names(of step: FretboardTimeline.Step, in timeline: FretboardTimeline) -> String {
        var names: [String] = []
        for note in step.notes {
            let name = timeline.key.noteName(note.midi)
            if !names.contains(name) { names.append(name) }
        }
        return names.prefix(3).joined(separator: " ")
    }

    private func introduction(to timeline: FretboardTimeline) -> String {
        guard library.isAnythingPlaying, let first = timeline.steps.first else {
            return "Press play and follow the lights."
        }
        return "The guitar comes in at \(TimeFormat.clock(first.start))."
    }

    private func place(of step: FretboardTimeline.Step) -> String {
        if step.notes.count == 1, let note = step.notes.first {
            return Fretboard.title(string: note.string, fret: note.fret)
        }
        return "Frets \(step.shape)"
    }

    // MARK: - Neck

    private func neck(_ timeline: FretboardTimeline) -> some View {
        let isPlaying = library.isAnythingPlaying
        return GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !(isPlaying && isVisible))) { _ in
                let time = library.playbackPosition
                let layout = NeckLayout(size: geometry.size, firstFret: CGFloat(timeline.firstFret(at: time)))
                let lights = NeckLights(timeline: timeline, time: time, isPlaying: isPlaying,
                                        showsNext: showsNext, reduceMotion: reduceMotion)
                ZStack {
                    FretboardNeck(firstFret: layout.firstFret)
                    // Larger than the neck, so that glows and rings on open strings aren't cut off.
                    Canvas { context, _ in
                        context.translateBy(x: NeckLights.margin, y: NeckLights.margin)
                        lights.draw(in: &context, layout: layout)
                    }
                    .padding(-NeckLights.margin)
                    if let tapped {
                        tapMark(tapped, in: timeline)
                            .position(layout.center(string: tapped.string, fret: tapped.fret))
                            .id(tapped.id)
                            .transition(.opacity)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { location in
                    if let place = layout.place(at: location) { tap(place.string, place.fret) }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Guitar neck")
        .accessibilityValue(timeline.stepIndex(at: library.currentTime).map { place(of: timeline.steps[$0]) } ?? "")
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func tapMark(_ place: TappedPlace, in timeline: FretboardTimeline) -> some View {
        Text(timeline.key.noteName(Fretboard.openMIDI[place.string] + place.fret))
            .font(.system(size: 12, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(red: 0.16, green: 0.10, blue: 0.08))
            .frame(width: 28, height: 28)
            .background(Color.white.opacity(0.92), in: Circle())
            .allowsHitTesting(false)
    }

    private func tap(_ string: Int, _ fret: Int) {
        Haptics.selection()
        notePlayer.play(frequency: Fretboard.frequency(Fretboard.openMIDI[string] + fret))
        let place = TappedPlace(string: string, fret: fret)
        tapped = place
        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard tapped == place else { return }
            withAnimation(.easeOut(duration: 0.4)) { tapped = nil }
        }
    }

    // MARK: - Transport

    private func transport(_ timeline: FretboardTimeline) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text(TimeFormat.clock(library.currentTime))
                    .frame(minWidth: 34, alignment: .leading)
                Slider(value: Binding(get: { library.currentTime }, set: { library.seek(to: $0) }),
                       in: 0...max(library.duration, 1))
                    .tint(Theme.accent)
                    .accessibilityLabel("Song position")
                Text("-" + TimeFormat.clock(max(0, library.duration - library.currentTime)))
                    .frame(minWidth: 34, alignment: .trailing)
            }
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(Theme.secondaryText)

            HStack(spacing: 0) {
                soundMenu
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 16) {
                    CircleIconButton(systemImage: "backward.frame.fill", size: 44,
                                     accessibilityLabel: "Previous note or chord") { step(-1, in: timeline) }
                    PlayPauseButton(isPlaying: library.isAnythingPlaying) {
                        notePlayer.stopClip()
                        library.togglePlayback()
                    }
                    CircleIconButton(systemImage: "forward.frame.fill", size: 44,
                                     accessibilityLabel: "Next note or chord") { step(1, in: timeline) }
                }
                SpeedMenu(rate: $library.playbackRate)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .card(padding: 12)
    }

    private var soundMenu: some View {
        SteadyMenu(value: [prefersGuitarOnly, library.isGuitarOnly, library.source == .stems, showsNext]) {
            Picker("Sound", selection: $prefersGuitarOnly) {
                Text("Guitar only").tag(true)
                Text(library.source.title).tag(false)
            }
            Section {
                Toggle("Show the next notes", isOn: $showsNext)
            }
        } label: {
            HStack(spacing: 6) {
                if library.isGuitarOnly {
                    InstrumentIcon(stem: .guitar, size: 13)
                } else {
                    Image(systemName: "music.note")
                }
                Text(soundTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .font(.rounded(.subheadline, weight: .bold))
            .foregroundStyle(library.isGuitarOnly ? InstrumentStem.guitar.color : Theme.secondaryText)
        }
        .accessibilityLabel("Sound: \(library.isGuitarOnly ? "guitar only" : library.source.title)")
    }

    private var soundTitle: String {
        if library.isGuitarOnly { return "Guitar" }
        return library.source == .stems ? "Mix" : "Song"
    }

    // MARK: - Stepping

    /// Moves to the next or previous note or chord. While paused, that one is also played.
    private func step(_ direction: Int, in timeline: FretboardTimeline) {
        let time = library.playbackPosition
        let current = timeline.stepIndex(at: time)
        var target = (current ?? -1) + direction
        // Going back from the middle of a note first returns to its start.
        if direction < 0, let current, time - timeline.steps[current].start > 0.3 { target = current }
        guard timeline.steps.indices.contains(target) else { return }
        library.seek(to: timeline.steps[target].start)
        if !library.isAnythingPlaying { hear(target, in: timeline) }
    }

    /// Plays one note or chord from the guitar track, up to where the next one starts.
    private func hear(_ index: Int, in timeline: FretboardTimeline) {
        guard !library.isAnythingPlaying, let track = library.guitarStemURL else { return }
        let step = timeline.steps[index]
        let next = index + 1 < timeline.steps.count ? timeline.steps[index + 1].start : .infinity
        let release = (step.notes.map(\.end).max() ?? step.start) + 0.15
        // The attack starts a touch before the detected time.
        notePlayer.play(track, from: step.start - 0.015,
                        to: max(step.start + 0.12, min(next - 0.015, release, step.start + 4)))
    }

    // MARK: - Getting a part to play

    private var setup: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    CardHeader(title: "Live fretboard", systemImage: "music.note", tint: InstrumentStem.guitar.color)
                    setupContent
                }
                .card()
                FretboardNeck()
                    .frame(height: 420)
                    .opacity(0.55)
                    .card(padding: 14)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 28)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var setupContent: some View {
        if transcriber.isBusy {
            TranscriptionProgress(transcriber: transcriber)
        } else if library.currentSong == nil {
            explanation("Open a song, and its guitar part lights up on the neck as it plays.")
            Button(action: onShowLibrary) {
                Label("Choose a song", systemImage: "music.note.list")
            }
            .buttonStyle(GradientButtonStyle())
        } else if library.guitarStemURL == nil {
            explanation("The lights follow the song's guitar track. Isolate the guitar on the Practice screen first.")
            Button(action: onShowPractice) {
                Label("Go to Practice", systemImage: "play.circle.fill")
            }
            .buttonStyle(GradientButtonStyle())
        } else {
            explanation(library.guitarTranscription == nil
                ? "Find the notes in the guitar track, and the neck plays along with the song: every note and chord lights up where you would fret it."
                : "No notes were found in this guitar track.")
            Button {
                library.detectGuitarNotes(using: transcriber, onError: onError)
            } label: {
                Label(library.guitarTranscription == nil ? "Detect guitar notes" : "Detect again",
                      systemImage: "waveform.and.magnifyingglass")
            }
            .buttonStyle(GradientButtonStyle())
            .disabled(isSeparating)
            if isSeparating {
                Text("Available when the split finishes.")
                    .font(.caption)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Screenshots: plays into the first chord of the sample riff.
    private func playDemo() {
        library.seek(to: 4)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            library.togglePlayback()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { DemoContent.markReady() }
        }
    }
}

/// The lights on the neck at one moment: the notes being played, and rings closing in on the
/// ones that come next.
private struct NeckLights {
    let timeline: FretboardTimeline
    let time: Double
    let isPlaying: Bool
    let showsNext: Bool
    let reduceMotion: Bool

    /// Room around the neck for glows.
    static let margin: CGFloat = 24
    /// How long before they are played the next notes appear, and how long a light takes to go out.
    private static let preview = 1.0
    private static let fade = 0.18

    func draw(in context: inout GraphicsContext, layout: NeckLayout) {
        // On small screens a little taller than the fret, so the names stay readable.
        let radius = min(16, max(11, min(layout.row, layout.stringSpacing) * 0.46))
        let index = timeline.stepIndex(at: time)
        if showsNext { drawNext(after: index, radius: radius, in: context, layout: layout) }

        let current = index.map { timeline.steps[$0].start } ?? 0
        for note in timeline.notes(at: time, fade: isPlaying ? Self.fade : 0) {
            // Bright when struck, dimmer while it rings on under newer notes, then out.
            var level = note.start >= current ? 1 : 0.5
            if time > note.end { level *= max(0, 1 - (time - note.end) / Self.fade) }
            draw(note, level: level, radius: radius, in: context, layout: layout)
        }
    }

    private func draw(_ note: FretboardTimeline.Note, level: Double, radius: CGFloat,
                      in context: GraphicsContext, layout: NeckLayout) {
        var context = context
        context.opacity = level
        guard layout.shows(fret: note.fret) else {
            drawOutOfView(note, in: context, layout: layout)
            return
        }
        let center = layout.center(string: note.string, fret: note.fret)
        // A flash and a small jump on every strike, so repeated notes can be told apart.
        let age = isPlaying ? max(0, time - note.start) : 1
        let strike = exp(-age / 0.09)
        let size = reduceMotion ? radius : radius * CGFloat(1 + 0.3 * strike)
        let glow = size * 2.3
        let glowOpacity = 0.45 + 0.45 * exp(-age / 0.25)
        context.fill(Path(ellipseIn: CGRect(x: center.x - glow, y: center.y - glow, width: glow * 2, height: glow * 2)),
                     with: .radialGradient(Gradient(colors: [Theme.accent.opacity(glowOpacity), .clear]),
                                           center: center, startRadius: size * 0.7, endRadius: glow))
        let circle = CGRect(x: center.x - size, y: center.y - size, width: size * 2, height: size * 2)
        context.fill(Path(ellipseIn: circle),
                     with: .linearGradient(Gradient(colors: [Theme.accentGold, Theme.accent, Theme.accentPink]),
                                           startPoint: circle.origin, endPoint: CGPoint(x: circle.maxX, y: circle.maxY)))
        context.fill(Path(ellipseIn: circle), with: .color(.white.opacity(0.55 * strike)))
        context.draw(label(timeline.key.noteName(note.midi), size: radius * 0.8).foregroundColor(.white), at: center)
    }

    /// Notes past the last fret in view (the neck only slides for whole passages).
    private func drawOutOfView(_ note: FretboardTimeline.Note, in context: GraphicsContext, layout: NeckLayout) {
        let isBelow = CGFloat(note.fret) > layout.firstFret
        let center = CGPoint(x: layout.x(ofString: note.string),
                             y: isBelow ? layout.boardHeight - 11 : layout.fretsTop + 11)
        context.fill(Path(roundedRect: CGRect(x: center.x - 17, y: center.y - 9, width: 34, height: 18), cornerRadius: 9),
                     with: .color(Theme.accent))
        context.draw(label("\(note.fret) \(isBelow ? "↓" : "↑")", size: 11).foregroundColor(.white), at: center)
    }

    private func drawNext(after index: Int?, radius: CGFloat, in context: GraphicsContext, layout: NeckLayout) {
        let next = (index ?? -1) + 1
        guard next < timeline.steps.count else { return }
        let step = timeline.steps[next]
        let wait = step.start - time
        guard !isPlaying || wait < Self.preview else { return }
        // Rings shrink to the size of the note as its moment comes.
        let closeness = isPlaying ? 1 - min(1, max(0, wait / Self.preview)) : 1
        let size = radius * CGFloat(isPlaying && !reduceMotion ? 1.12 + 0.7 * (1 - closeness) : 1.12)
        var context = context
        context.opacity = 0.2 + 0.7 * closeness
        for note in step.notes where layout.shows(fret: note.fret) {
            let center = layout.center(string: note.string, fret: note.fret)
            let ring = Path(ellipseIn: CGRect(x: center.x - size, y: center.y - size, width: size * 2, height: size * 2))
            // Dark inside, to keep the string from running through the name.
            context.fill(ring, with: .color(Theme.backgroundBottom))
            context.stroke(ring, with: .color(Theme.accentGold), lineWidth: 2)
            context.draw(label(timeline.key.noteName(note.midi), size: radius * 0.8).foregroundColor(Theme.accentGold),
                         at: center)
        }
    }

    private func label(_ text: String, size: CGFloat) -> Text {
        Text(text).font(.system(size: size, weight: .heavy, design: .rounded))
    }
}
