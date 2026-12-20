import AVFoundation
import SwiftUI
import UIKit

/// Full-screen score for the current song's guitar part. The score follows the song as it
/// plays (the notes being played light up), a tap on a note jumps there, and the reader can
/// switch between notation, tab or both.
struct SheetMusicView: View {
    @ObservedObject var library: AudioLibrary
    /// Plays or pauses with the source chosen on the Practice screen.
    let onTogglePlayback: () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("sheetMusicLayout") private var layout: ScoreLayout = .both
    @AppStorage("sheetMusicZoom") private var zoom = 1.0
    @State private var document: ScoreDocument?
    @State private var isRendered = false
    @State private var renderError: String?
    @State private var showScore = true
    @State private var showFretboard = true
    @State private var showLesson = true

    private let zoomSteps = [0.8, 0.9, 1.0, 1.15, 1.3, 1.5]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if showScore { scorePanel }
                    if showFretboard { LiveGuitarFretboardCard(library: library, document: document).id(document?.json ?? "no-score") }
                    if showLesson {
                        MeasurePracticeView(library: library)
                            .frame(minHeight: 360)
                    }
                    instrumentMixCard
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            transport
        }
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .task(id: library.guitarTranscription) { rebuild() }
        .onChange(of: library.currentSong?.id) { _ in dismiss() }
        .onChange(of: library.isAnythingPlaying) { playing in
            UIApplication.shared.isIdleTimerDisabled = playing
        }
        .onChange(of: showLesson) { enabled in
            if enabled { muteNonGuitarStemsForLesson() }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onAppear {
            if showLesson { muteNonGuitarStemsForLesson() }
            if DemoContent.flag("screenshotSheetPlay") {
                library.seek(to: 3)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { onTogglePlayback() }
            }
        }
    }

    @ViewBuilder
    private var scorePanel: some View {
        VStack(spacing: 8) {
            HStack {
                Label("Sheet music", systemImage: "music.note").font(.subheadline.weight(.bold))
                Spacer()
                Picker("Show", selection: $layout) {
                    ForEach(ScoreLayout.allCases) { option in Text(option.title).tag(option) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
            }
            ZStack {
                if let document {
                    ScoreWebView(
                        document: document,
                        layout: layout,
                        zoom: zoom,
                        playback: ScorePlayback(time: library.currentTime, isPlaying: library.isAnythingPlaying,
                                                rate: library.playbackRate),
                        onSeek: { library.seek(to: $0) },
                        onRendered: {
                            withAnimation(.easeOut(duration: 0.2)) { isRendered = true }
                            if DemoContent.isActive {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { DemoContent.markReady() }
                            }
                        },
                        onError: { renderError = $0 }
                    )
                    .opacity(isRendered ? 1 : 0)
                }
                if let renderError {
                    messageView(renderError, systemImage: "exclamationmark.triangle")
                } else if library.guitarTranscription == nil {
                    messageView("Detect the guitar's notes on the Practice screen first.", systemImage: "music.note")
                } else if !isRendered {
                    ProgressView("Writing out the score…").tint(Theme.accent).foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: 390)
        }
        .card()
    }

    /// Lesson mode focuses the mix on guitar while keeping the user's manual
    /// instrument controls available for bringing other tracks back in.
    private func muteNonGuitarStemsForLesson() {
        for stem in library.availableStems where stem != .guitar {
            library.setStemMuted(true, for: stem)
        }
    }

    private var instrumentMixCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Instrument tracks", systemImage: "slider.horizontal.3", tint: Theme.accent) {
                Text("LIVE MIX").font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.secondaryText)
            }
            if library.availableStems.isEmpty {
                Text("Separate or import instrument tracks to control them here.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(library.availableStems) { stem in
                        Toggle(isOn: Binding(
                            get: { !library.isStemMuted(stem) },
                            set: { library.setStemMuted(!$0, for: stem) }
                        )) {
                            Label(stem.title, systemImage: stem == .guitar ? "guitars" : "waveform")
                                .font(.caption.weight(.semibold)).lineLimit(1)
                        }
                        .tint(stem.color)
                        .padding(9)
                        .background(stem.color.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            Text("Mute or unmute separated audio tracks here without leaving the sheet music.")
                .font(.caption2).foregroundStyle(Theme.tertiaryText)
        }
        .card()
    }

    // MARK: - Score

    private func rebuild() {
        guard let transcription = library.guitarTranscription, let song = library.currentSong else {
            document = nil
            return
        }
        // Rebuilt whenever a score setting changes; this takes a few milliseconds.
        document = ScoreBuilder.build(transcription, title: song.title, songDuration: library.duration)
    }

    private func messageView(_ text: String, systemImage: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(32)
    }

    // MARK: - Top bar

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                CircleIconButton(systemImage: "xmark", size: 36, accessibilityLabel: "Close sheet music") { dismiss() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(library.currentSong?.title ?? "Guitar practice")
                        .font(.rounded(.headline, weight: .bold)).lineLimit(1)
                    if let summary {
                        Text(summary).font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                settingsMenu
            }
            HStack(spacing: 7) {
                panelToggle("Score", icon: "music.note", isOn: $showScore)
                panelToggle("Fretboard", icon: "guitars", isOn: $showFretboard)
                panelToggle("Lesson", icon: "graduationcap", isOn: $showLesson)
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
    }

    private func panelToggle(_ title: String, icon: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: icon).font(.caption.weight(.semibold)).lineLimit(1)
        }
        .toggleStyle(.button).tint(Theme.accent).controlSize(.small)
    }

    private var summary: String? {
        guard let transcription = library.guitarTranscription else { return nil }
        let settings = transcription.settings
        return "\(transcription.key.name) · \(Int(transcription.tempoBPM.rounded())) BPM · \(settings.beatsPerBar)/4"
    }

    // MARK: - Settings

    private var settings: ScoreSettings {
        library.guitarTranscription?.settings ?? ScoreSettings()
    }

    private func change(_ edit: (inout ScoreSettings) -> Void) {
        var updated = settings
        edit(&updated)
        Haptics.selection()
        library.updateScoreSettings(updated)
    }

    private var settingsMenu: some View {
        Menu {
            if let transcription = library.guitarTranscription {
                Section("Time signature") {
                    Picker("Time signature", selection: Binding(get: { settings.beatsPerBar },
                                                                set: { value in change { $0.beatsPerBar = value } })) {
                        ForEach([2, 3, 4], id: \.self) { beats in
                            Text("\(beats)/4").tag(beats)
                        }
                    }
                }
                Section("Bar lines") {
                    Button {
                        change { $0.barOffset -= 1 }
                    } label: {
                        Label("Move one beat earlier", systemImage: "arrow.left")
                    }
                    Button {
                        change { $0.barOffset += 1 }
                    } label: {
                        Label("Move one beat later", systemImage: "arrow.right")
                    }
                    if settings.barOffset != transcription.detectedBarOffset {
                        Button {
                            change { $0.barOffset = transcription.detectedBarOffset }
                        } label: {
                            Label("Back to detected", systemImage: "arrow.uturn.backward")
                        }
                    }
                }
                Section("Tempo") {
                    Picker("Tempo", selection: Binding(get: { settings.tempoMultiplier },
                                                       set: { value in change { $0.tempoMultiplier = value } })) {
                        let detected = BeatGrid.tempoBPM(of: transcription.beats)
                        Text("As detected (\(Int(detected.rounded())) BPM)").tag(1.0)
                        Text("Half time (\(Int((detected / 2).rounded())) BPM)").tag(0.5)
                        Text("Double time (\(Int((detected * 2).rounded())) BPM)").tag(2.0)
                    }
                }
                Section("Key") {
                    Menu {
                        Picker("Key", selection: Binding(get: { settings.keyOverride },
                                                         set: { value in change { $0.keyOverride = value } })) {
                            Text("Detected: \(transcription.detectedKey.name)").tag(MusicalKey?.none)
                            ForEach(MusicalKey.all, id: \.self) { key in
                                Text(key.name).tag(MusicalKey?.some(key))
                            }
                        }
                    } label: {
                        Label("Key: \(transcription.key.name)", systemImage: "music.quarternote.3")
                    }
                }
            }
            Section("Size") {
                Button {
                    zoom = zoomSteps.last(where: { $0 < zoom - 0.001 }) ?? zoom
                } label: {
                    Label("Smaller", systemImage: "textformat.size.smaller")
                }
                .disabled(zoom <= zoomSteps.first! + 0.001)
                Button {
                    zoom = zoomSteps.first(where: { $0 > zoom + 0.001 }) ?? zoom
                } label: {
                    Label("Larger", systemImage: "textformat.size.larger")
                }
                .disabled(zoom >= zoomSteps.last! - 0.001)
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(0.09), in: Circle())
        }
        .accessibilityLabel("Score settings")
    }

// MARK: - Live guitar guidance

/// Follows the detected guitar notes against the same playback clock as the song.
private struct LiveGuitarFretboardCard: View {
    @ObservedObject var library: AudioLibrary
    let document: ScoreDocument?

    fileprivate struct Position: Identifiable {
        let midi: Int
        let string: Int
        let fret: Int
        var id: String { "\(midi)-\(string)-\(fret)" }
    }

    private struct ScoreNote {
        let midi: Int
        let string: Int
        let fret: Int
        let start: Double
        var end: Double
    }

    private static let stringNames = ["Low E", "A", "D", "G", "B", "High E"]
    @State private var scoreNotes: [ScoreNote] = []
    private static let noteNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    /// Use the exact string/fret assignment and written timing from the score document.
    /// Tied notes are extended across beats and bar lines without creating a new attack.
    private func rebuildScoreNotes() {
        guard let document else { scoreNotes = []; return }
        var events: [ScoreNote] = []
        for bar in document.bars {
            let beats = bar.beats.sorted { $0.time < $1.time }
            for (index, beat) in beats.enumerated() where !beat.rest {
                let beatEnd = index + 1 < beats.count ? beats[index + 1].time : bar.end
                guard beatEnd > beat.time else { continue }
                for note in beat.notes {
                    if note.tied,
                       let previous = events.indices.last(where: {
                           events[$0].midi == note.midi &&
                           events[$0].string == note.string &&
                           events[$0].fret == note.fret &&
                           events[$0].end >= beat.time - 0.08
                       }) {
                        events[previous].end = max(events[previous].end, beatEnd)
                    } else {
                        events.append(ScoreNote(midi: note.midi, string: note.string, fret: note.fret,
                                                start: beat.time, end: beatEnd))
                    }
                }
            }
        }
        scoreNotes = events.sorted { $0.start < $1.start }
    }

    private var currentNotes: [ScoreNote] {
        scoreNotes.filter { $0.start <= library.currentTime && $0.end > library.currentTime }
    }

    private var nextNote: ScoreNote? {
        scoreNotes.filter { $0.start > library.currentTime }.min { $0.start < $1.start }
    }

    /// Keep the fretboard useful after the final written event as well. Re-running
    /// detection can finish while playback is already beyond the last detected note;
    /// in that case show the last score position instead of an empty fretboard.
    private var shownNotes: [ScoreNote] {
        if !currentNotes.isEmpty { return currentNotes }
        if let nextNote { return [nextNote] }
        return scoreNotes.last.map { [$0] } ?? []
    }

    private var positions: [Position] {
        shownNotes.map { Position(midi: $0.midi, string: $0.string - 1, fret: $0.fret) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Live fretboard", systemImage: "guitars", tint: InstrumentStem.guitar.color) {
                Text(currentNotes.isEmpty ? "UP NEXT" : "LIVE")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(currentNotes.isEmpty ? Theme.secondaryText : InstrumentStem.guitar.color)
            }

            if document == nil {
                Label("Generate the guitar sheet music to see its exact finger positions here.", systemImage: "music.note")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else if positions.isEmpty {
                Label("No more written guitar notes at this point in the song.", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(currentNotes.isEmpty ? "Get ready" : "Play these notes")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    if currentNotes.isEmpty, let nextNote {
                        Text(String(format: "in %.1fs", max(0, nextNote.start - library.currentTime)))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.secondaryText)
                    } else {
                        Text("\(currentNotes.count) active")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }

                LiveFretboardNeck(positions: positions, isUpcoming: currentNotes.isEmpty)
                    .frame(height: 174)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(positions.enumerated()), id: \.offset) { item in
                        let position = item.element
                        HStack(spacing: 7) {
                            Text(Self.noteName(position.midi))
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 30, alignment: .leading)
                            Text("\(Self.stringNames[position.string]) string · \(position.fret == 0 ? "open" : "fret \(position.fret)")")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(Self.fingerHint(position.fret))
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }

            Text("String and fret positions come directly from the generated sheet music.")
                .font(.caption2)
                .foregroundStyle(Theme.tertiaryText)
        }
        .card()
        .onAppear { rebuildScoreNotes() }
        .onChange(of: document) { _ in rebuildScoreNotes() }
    }

    private static func noteName(_ midi: Int) -> String {
        "\(noteNames[((midi % 12) + 12) % 12])\(midi / 12 - 1)"
    }

    private static func fingerHint(_ fret: Int) -> String {
        switch fret {
        case 0: return "Open string"
        case 1: return "Index finger"
        case 2: return "Middle finger"
        case 3: return "Ring finger"
        case 4: return "Little finger"
        default: return "Shift hand position"
        }
    }
}

/// Compact six-string neck with the current or upcoming notes highlighted.
private struct LiveFretboardNeck: View {
    let positions: [LiveGuitarFretboardCard.Position]
    let isUpcoming: Bool

    private let left: CGFloat = 24
    private let right: CGFloat = 10
    private let top: CGFloat = 18
    private let bottom: CGFloat = 12
    /// A standard guitar neck has up to 24 frets. Always draw the full range so
    /// high-register notes remain visible instead of being placed off the right edge.
    private let fretCount = 24

    var body: some View {
        GeometryReader { geometry in
            let boardWidth = max(1, geometry.size.width - left - right)
            let boardHeight = max(1, geometry.size.height - top - bottom)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let board = CGRect(x: left, y: top, width: boardWidth, height: boardHeight)
                    context.fill(Path(roundedRect: board, cornerRadius: 8),
                                 with: .color(Color(red: 0.25, green: 0.15, blue: 0.10)))
                    for string in 0..<6 {
                        let y = top + boardHeight * CGFloat(string) / 5
                        var path = Path()
                        path.move(to: CGPoint(x: left, y: y))
                        path.addLine(to: CGPoint(x: left + boardWidth, y: y))
                        context.stroke(path, with: .color(string < 3 ? Color(red: 0.88, green: 0.72, blue: 0.50) : Color(white: 0.82)),
                                       lineWidth: string < 3 ? 2.2 : 1.4)
                    }
                    for fret in 0...fretCount {
                        let x = left + boardWidth * CGFloat(fret) / CGFloat(fretCount)
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: top))
                        path.addLine(to: CGPoint(x: x, y: top + boardHeight))
                        context.stroke(path, with: .color(fret == 0 ? Color.white.opacity(0.9) : Color.white.opacity(0.30)),
                                       lineWidth: fret == 0 ? 3 : 0.8)
                    }
                    for fret in [3, 5, 7, 9, 12, 15, 17, 19, 21, 24] {
                        let x = left + boardWidth * (CGFloat(fret) - 0.5) / CGFloat(fretCount)
                        let y = top + boardHeight / 2
                        let radius: CGFloat = fret == 12 || fret == 24 ? 3.2 : 2.2
                        context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                                            width: radius * 2, height: radius * 2)),
                                     with: .color(Color.white.opacity(0.35)))
                    }
                }

                ForEach(positions) { position in
                    let fret = min(max(position.fret, 0), fretCount)
                    let x = left + boardWidth * (position.fret == 0 ? 0.012 : (CGFloat(fret) - 0.5) / CGFloat(fretCount))
                    let y = top + boardHeight * CGFloat(5 - position.string) / 5
                    Circle()
                        .fill(Theme.accentGradient)
                        .frame(width: 22, height: 22)
                        .overlay {
                            Text(Self.noteLetter(position.midi))
                                .font(.system(size: 8, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .shadow(color: Theme.accent.opacity(0.55), radius: 4)
                        .opacity(isUpcoming ? 0.72 : 1)
                        .position(x: x, y: y)
                }

                ForEach(0..<6, id: \.self) { index in
                    Text(["e", "B", "G", "D", "A", "E"][index])
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                        .position(x: 8, y: top + boardHeight * CGFloat(index) / 5)
                }
                ForEach([3, 5, 7, 9, 12, 15, 17, 19, 21, 24], id: \.self) { fret in
                    Text("\(fret)")
                        .font(.system(size: 8, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.tertiaryText)
                        .position(x: left + boardWidth * CGFloat(fret) / CGFloat(fretCount),
                                  y: 7)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Full 24-fret guitar neck with highlighted \(positions.count) \(isUpcoming ? "upcoming" : "current") note positions")
    }

    private static func noteLetter(_ midi: Int) -> String {
        ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"][((midi % 12) + 12) % 12]
    }
}
    // MARK: - Transport

    private var transport: some View {
        VStack(spacing: 10) {
            Slider(value: Binding(get: { library.currentTime },
                                  set: { library.seek(to: $0) }),
                   in: 0...max(library.duration, 1))
                .tint(Theme.accent)
                .accessibilityLabel("Song position")
            HStack(spacing: 14) {
                Text(TimeFormat.clock(library.currentTime))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 44, alignment: .leading)
                Spacer(minLength: 0)
                CircleIconButton(systemImage: "gobackward.5", size: 42, accessibilityLabel: "Back 5 seconds") {
                    library.seek(to: library.currentTime - 5)
                }
                Button {
                    Haptics.tap()
                    onTogglePlayback()
                } label: {
                    Image(systemName: library.isAnythingPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: library.isAnythingPlaying ? 0 : 2)
                        .frame(width: 60, height: 60)
                        .background(Theme.accentGradient, in: Circle())
                        .shadow(color: Theme.accent.opacity(0.45), radius: 12, y: 5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(library.isAnythingPlaying ? "Pause" : "Play")
                CircleIconButton(systemImage: "goforward.5", size: 42, accessibilityLabel: "Forward 5 seconds") {
                    library.seek(to: library.currentTime + 5)
                }
                Spacer(minLength: 0)
                speedMenu
                    .frame(width: 44, alignment: .trailing)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(Theme.backgroundBottom.opacity(0.85).ignoresSafeArea(edges: .bottom))
    }

    private var speedMenu: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { library.playbackRate }, set: { library.playbackRate = $0 })) {
                ForEach([Float(0.5), 0.6, 0.75, 0.9, 1.0], id: \.self) { rate in
                    Text(String(format: "%g×", rate)).tag(rate)
                }
            }
        } label: {
            Text(String(format: "%g×", library.playbackRate))
                .font(.rounded(.subheadline, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.accent)
        }
        .accessibilityLabel("Playback speed")
    }
}
