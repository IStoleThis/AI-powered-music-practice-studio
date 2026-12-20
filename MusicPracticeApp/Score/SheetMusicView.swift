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
    @State private var selectedPanel = 0

    private let zoomSteps = [0.8, 0.9, 1.0, 1.15, 1.3, 1.5]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                if selectedPanel == 0 {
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
                            ProgressView("Writing out the score…")
                                .tint(Theme.accent)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 14) {
                            LiveGuitarFretboardCard(library: library)
                            ChordPracticeCard()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: 680)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            transport
        }
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .task(id: library.guitarTranscription) { rebuild() }
        .onChange(of: library.currentSong?.id) { _ in dismiss() }
        .onChange(of: library.isAnythingPlaying) { playing in
            // Reading along with both hands on the guitar: keep the screen on while music plays.
            UIApplication.shared.isIdleTimerDisabled = playing
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onAppear {
            if DemoContent.flag("screenshotSheetPlay") {
                library.seek(to: 3)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { onTogglePlayback() }
            }
        }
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
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                CircleIconButton(systemImage: "xmark", size: 36, accessibilityLabel: "Close sheet music") {
                    dismiss()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(library.currentSong?.title ?? "Sheet music")
                        .font(.rounded(.headline, weight: .bold))
                        .lineLimit(1)
                    if let summary {
                        Text(summary)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                settingsMenu
            }
            Picker("Practice view", selection: $selectedPanel) {
                Text("Sheet Music").tag(0)
                Text("Fretboard").tag(1)
            }
            .pickerStyle(.segmented)

            if selectedPanel == 0 {
                Picker("Show", selection: $layout) {
                    ForEach(ScoreLayout.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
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

    fileprivate struct Position: Identifiable {
        let midi: Int
        let string: Int
        let fret: Int
        var id: String { "\(midi)-\(string)-\(fret)" }
    }

    private static let openMIDI = [40, 45, 50, 55, 59, 64]
    private static let stringNames = ["Low E", "A", "D", "G", "B", "High E"]
    private static let noteNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    private var notes: [DetectedNote] { library.guitarTranscription?.notes ?? [] }
    private var currentNotes: [DetectedNote] {
        notes.filter { $0.start <= library.currentTime && $0.end > library.currentTime }
            .sorted { $0.amplitude > $1.amplitude }
    }
    private var nextNote: DetectedNote? {
        notes.filter { $0.start > library.currentTime }
            .min { $0.start < $1.start }
    }
    private var shownNotes: [DetectedNote] {
        let source = currentNotes.isEmpty ? Array(nextNote.map { [$0] } ?? []) : currentNotes
        var seen = Set<Int>()
        return source.filter { seen.insert($0.midi).inserted }.prefix(5).map { $0 }
    }
    private var positions: [Position] { shownNotes.compactMap(position(for:)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Live fretboard", systemImage: "guitars", tint: InstrumentStem.guitar.color) {
                Text(currentNotes.isEmpty ? "UP NEXT" : "LIVE")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(currentNotes.isEmpty ? Theme.secondaryText : InstrumentStem.guitar.color)
            }

            if library.guitarTranscription == nil {
                Label("Detect guitar notes to see finger positions follow the song.", systemImage: "waveform.and.magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else if positions.isEmpty {
                Label("No more detected guitar notes at this point in the song.", systemImage: "checkmark.circle")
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
                    ForEach(positions) { position in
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

            Text("Suggested positions from the detected notes · standard tuning")
                .font(.caption2)
                .foregroundStyle(Theme.tertiaryText)
        }
        .card()
    }

    private func position(for note: DetectedNote) -> Position? {
        let candidates = Self.openMIDI.enumerated().flatMap { string, open in
            (0...12).compactMap { fret -> Position? in
                open + fret == note.midi ? Position(midi: note.midi, string: string, fret: fret) : nil
            }
        }
        return candidates.min { lhs, rhs in
            Self.positionScore(lhs) < Self.positionScore(rhs)
        }
    }

    private static func positionScore(_ position: Position) -> Int {
        // Favor a comfortable low-to-mid neck position, but avoid defaulting to
        // an open string when a nearby fretted position is equally practical.
        position.fret == 0 ? 1 : abs(position.fret - 3)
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
    private let top: CGFloat = 12
    private let bottom: CGFloat = 12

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
                    for fret in 0...12 {
                        let x = left + boardWidth * CGFloat(fret) / 12
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: top))
                        path.addLine(to: CGPoint(x: x, y: top + boardHeight))
                        context.stroke(path, with: .color(fret == 0 ? Color.white.opacity(0.9) : Color.white.opacity(0.38)),
                                       lineWidth: fret == 0 ? 4 : 1.5)
                    }
                }

                ForEach(positions) { position in
                    let x = left + boardWidth * (position.fret == 0 ? -0.035 : (CGFloat(position.fret) - 0.5) / 12)
                    let y = top + boardHeight * CGFloat(5 - position.string) / 5
                    Circle()
                        .fill(Theme.accentGradient)
                        .frame(width: 25, height: 25)
                        .overlay {
                            Text(Self.noteLetter(position.midi))
                                .font(.system(size: 9, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .shadow(color: Theme.accent.opacity(0.55), radius: 5)
                        .opacity(isUpcoming ? 0.72 : 1)
                        .position(x: x, y: y)
                }

                ForEach(0..<6, id: \.self) { index in
                    Text(["e", "B", "G", "D", "A", "E"][index])
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                        .position(x: 8, y: top + boardHeight * CGFloat(index) / 5)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Guitar fretboard with highlighted \(positions.count) \(isUpcoming ? "upcoming" : "current") note positions")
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


/// Interactive chord tester available alongside the live transcription fretboard.
private struct ChordPracticeCard: View {
    @State private var sustainMode = true
    @State private var activeNotes: Set<Int> = []
    @StateObject private var tonePlayer = ChordTonePlayer()

    private let openMIDI = [40, 45, 50, 55, 59, 64]
    private let stringNames = ["E", "A", "D", "G", "B", "e"]
    private let noteNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Try a chord", systemImage: "guitars", tint: InstrumentStem.guitar.color) {
                Text(sustainMode ? "SUSTAIN" : "PLUCK")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(Theme.accent)
            }
            Toggle(isOn: Binding(
                get: { sustainMode },
                set: { enabled in
                    sustainMode = enabled
                    stopAll()
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sustain notes")
                        .font(.subheadline.weight(.semibold))
                    Text(sustainMode ? "Tap notes on and off to build a chord." : "Each tap plays a short plucked note.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .tint(Theme.accent)

            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 0) {
                        Text("String")
                            .frame(width: 38, alignment: .leading)
                        ForEach(0...12, id: \.self) { fret in
                            Text(fret == 0 ? "O" : "\(fret)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.tertiaryText)
                                .frame(width: 31)
                        }
                    }
                    ForEach(0..<6, id: \.self) { string in
                        HStack(spacing: 0) {
                            Text(stringNames[string])
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(Theme.secondaryText)
                                .frame(width: 38, alignment: .leading)
                            ForEach(0...12, id: \.self) { fret in
                                let midi = openMIDI[string] + fret
                                let key = string * 13 + fret
                                Button {
                                    tap(midi: midi, key: key)
                                } label: {
                                    Text(noteNames[midi % 12])
                                        .font(.system(size: 9, weight: .bold, design: .rounded))
                                        .foregroundStyle(activeNotes.contains(key) ? .white : Theme.secondaryText)
                                        .frame(width: 28, height: 30)
                                        .background(
                                            activeNotes.contains(key) ? Theme.accent : Color.white.opacity(0.07),
                                            in: RoundedRectangle(cornerRadius: 6)
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(stringNames[string]) string, fret \(fret), \(noteNames[midi % 12])")
                                .accessibilityAddTraits(.isButton)
                            }
                        }
                    }
                }
            }
            HStack {
                Text(sustainMode ? "Tap a highlighted note again to stop it." : "Tap any fret to hear it plucked.")
                    .font(.caption2)
                    .foregroundStyle(Theme.tertiaryText)
                Spacer()
                if !activeNotes.isEmpty {
                    Button("Stop all") { stopAll() }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .font(.subheadline)
        .tint(Theme.accent)
        .card()
        .onDisappear { stopAll() }
    }

    private func tap(midi: Int, key: Int) {
        Haptics.selection()
        if sustainMode {
            if activeNotes.contains(key) {
                activeNotes.remove(key)
                tonePlayer.stop(key: key)
            } else {
                activeNotes.insert(key)
                tonePlayer.start(midi: midi, key: key)
            }
        } else {
            tonePlayer.pluck(midi: midi)
        }
    }

    private func stopAll() {
        tonePlayer.stopAll()
        activeNotes.removeAll()
    }
}

/// Small polyphonic guitar-like tone generator for chord practice.
@MainActor
private final class ChordTonePlayer: ObservableObject {
    private let engine = AVAudioEngine()
    private var format: AVAudioFormat?
    private var sustainedPlayers: [Int: AVAudioPlayerNode] = [:]
    private var pluckPlayer: AVAudioPlayerNode?

    init() {
        let output = engine.mainMixerNode.outputFormat(forBus: 0)
        guard output.sampleRate > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: output.sampleRate, channels: 1) else { return }
        format = mono
    }

    func start(midi: Int, key: Int) {
        guard let format, let buffer = Self.sustainBuffer(midi: midi, format: format) else { return }
        do {
            if !engine.isRunning { try engine.start() }
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            sustainedPlayers[key] = player
            player.scheduleBuffer(buffer, at: nil, options: [.loops])
            player.play()
        } catch { }
    }

    func stop(key: Int) {
        guard let player = sustainedPlayers.removeValue(forKey: key) else { return }
        player.stop()
        engine.detach(player)
    }

    func stopAll() {
        for player in sustainedPlayers.values {
            player.stop()
            engine.detach(player)
        }
        sustainedPlayers.removeAll()
        pluckPlayer?.stop()
    }

    func pluck(midi: Int) {
        guard let format, let buffer = Self.pluckBuffer(midi: midi, format: format) else { return }
        do {
            if !engine.isRunning { try engine.start() }
            if pluckPlayer == nil {
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                pluckPlayer = player
            }
            pluckPlayer?.stop()
            pluckPlayer?.scheduleBuffer(buffer, at: nil)
            pluckPlayer?.play()
        } catch { }
    }

    private static func sustainBuffer(midi: Int, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let frequency = 440.0 * pow(2.0, Double(midi - 69) / 12.0)
        let sampleRate = format.sampleRate
        let frames = max(256, Int((sampleRate / frequency).rounded()) * 8)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        for frame in 0..<frames {
            let phase = 2 * Double.pi * frequency * Double(frame) / sampleRate
            samples[frame] = Float((sin(phase) + 0.22 * sin(phase * 2) + 0.08 * sin(phase * 3)) * 0.16)
        }
        return buffer
    }

    private static func pluckBuffer(midi: Int, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let frequency = 440.0 * pow(2.0, Double(midi - 69) / 12.0)
        let sampleRate = format.sampleRate
        let frames = Int(sampleRate * 1.5)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        for frame in 0..<frames {
            let time = Double(frame) / sampleRate
            let phase = 2 * Double.pi * frequency * time
            let envelope = exp(-time * 2.8)
            samples[frame] = Float((sin(phase) + 0.22 * sin(phase * 2) + 0.08 * sin(phase * 3)) * envelope * 0.28)
        }
        return buffer
    }
}
