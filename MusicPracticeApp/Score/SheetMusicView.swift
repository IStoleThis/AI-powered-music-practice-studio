import SwiftUI
import UIKit

/// What plays for the guitar part while practising with the sheet music.
enum GuitarSound: String, CaseIterable, Identifiable {
    /// The guitar from the recording.
    case original
    /// The notes in the tab, played with the app's guitar sound.
    case tab
    /// No guitar, so the player can play the part themselves.
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "Original"
        case .tab: return "From tab"
        case .off: return "Off"
        }
    }

    var explanation: String {
        switch self {
        case .original: return "The guitar from the recording."
        case .tab: return "The app plays the notes in the tab, so you hear exactly what's written."
        case .off: return "No guitar: play the part yourself along with the band."
        }
    }
}

/// Full-screen practice workspace for the current song's guitar part: the score (lighting up as
/// the song plays, tap a note to jump there), where to put your fingers, what you hear, and a
/// transport that moves bar by bar and can loop a bar.
struct SheetMusicView: View {
    @ObservedObject var library: AudioLibrary
    /// Set when practising a lesson from the Learn tab: adds the lesson's guide, keeps the click
    /// on, and offers to finish the lesson.
    var lesson: LessonSession? = nil
    /// Called with the playback speed when a lesson has been played to the end, or the player
    /// taps Done.
    var onLessonFinished: ((Double) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @AppStorage("sheetMusicLayout") private var layout: ScoreLayout = .both
    @AppStorage("sheetMusicZoom") private var zoom = 1.0
    @AppStorage("practiceGuitarSound") private var guitarSound: GuitarSound = .tab
    @StateObject private var guitarPart = GuitarPartPlayer()
    @State private var document: ScoreDocument?
    /// Changes whenever the score is rebuilt; cheaper to compare than the score itself.
    @State private var documentVersion = 0
    @State private var isRendered = false
    @State private var renderError: String?
    @State private var barIndex = 0
    /// The bar being looped, if any.
    @State private var loopBar: Int?
    /// The mix as it was before this screen opened, restored when it closes.
    @State private var savedMutes: Set<InstrumentStem>?
    @State private var savedSource: PlaybackSource?
    /// In a lesson: play along with the lesson's guitar, or just the click.
    @State private var lessonGuitarOn = true
    @State private var guideExpanded = true

    private let zoomSteps = [0.8, 0.9, 1.0, 1.15, 1.3, 1.5]
    private var bars: [ScoreDocument.Bar] { document?.bars ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let lesson {
                            LessonGuideCard(lesson: lesson.lesson, isExpanded: $guideExpanded)
                        }
                        scorePanel
                        VStack(spacing: 0) {
                            LiveGuitarFretboardCard(library: library, document: document, isLesson: lesson != nil)
                                .id(documentVersion)
                        }
                        .id("fretboard")
                        soundCard.id("sound")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
                .onAppear {
                    if DemoContent.flag("screenshotSound") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            proxy.scrollTo("sound", anchor: .bottom)
                        }
                    }
                }
                .onChange(of: isRendered) { rendered in
                    guard rendered, lesson != nil else { return }
                    if DemoContent.flag("screenshotLessonFingers") {
                        // Paused on a fretted note, scrolled to where the fingers go.
                        guideExpanded = false
                        if let note = library.guitarTranscription?.notes.first(where: { ($0.fret ?? 0) > 0 }) {
                            library.seek(to: note.start + 0.05)
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            proxy.scrollTo("fretboard", anchor: .bottom)
                        }
                    }
                    if DemoContent.flag("screenshotLessonDone") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onLessonFinished?(1) }
                    }
                }
            }
            transport
        }
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .task(id: library.guitarTranscription) { rebuild() }
        // A lesson's screen changes lessons itself; a song's closes when another song opens.
        .onChange(of: library.currentSong?.id) { _ in if lesson == nil { dismiss() } }
        .onChange(of: library.currentTime) { _ in tick() }
        .onChange(of: library.isAnythingPlaying) { playing in
            tick()
            // A lesson played to the end: ask how it went.
            if lesson != nil, !playing, library.duration > 0, library.currentTime >= library.duration - 0.25 {
                onLessonFinished?(Double(library.playbackRate))
            }
        }
        .onChange(of: guitarSound) { _ in
            applyGuitarSound()
            tick()
        }
        .onChange(of: lessonGuitarOn) { _ in applyGuitarSound() }
        .onAppear(perform: setUp)
        .onDisappear(perform: tearDown)
    }

    // MARK: - Score

    private var scorePanel: some View {
        VStack(spacing: 10) {
            Picker("Show", selection: $layout) {
                ForEach(ScoreLayout.allCases) { option in Text(option.title).tag(option) }
            }
            .pickerStyle(.segmented)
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
                    messageView("Find the guitar's notes on the Practice screen first.", systemImage: "music.note")
                } else if !isRendered {
                    ProgressView("Writing out the score…").tint(Theme.accent).foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: 410)
        }
        .card(padding: 12)
    }

    private func rebuild() {
        guard let transcription = library.guitarTranscription, let song = library.currentSong else {
            document = nil
            guitarPart.load(nil)
            documentVersion += 1
            return
        }
        // Rebuilt whenever a score setting changes; this takes a few milliseconds.
        let built = ScoreBuilder.build(transcription, title: song.title, songDuration: library.duration)
        document = built
        guitarPart.load(built)
        documentVersion += 1
        loopBar = nil
        updateBar(for: library.currentTime)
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

    // MARK: - What you hear

    /// Everything except the guitar being practised (other guitars included).
    private var bandStems: [InstrumentStem] {
        let guitar = library.tabStems
        return library.availableStems.filter { !guitar.contains($0) }
    }

    private var soundCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "What you hear", systemImage: "speaker.wave.2.fill", tint: InstrumentStem.guitar.color)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    InstrumentIcon(stem: library.tabPart, size: 13)
                        .frame(width: 26, height: 26)
                        .background(library.tabPart.color.opacity(0.16), in: Circle())
                    Text(library.guitarParts.isEmpty ? "Guitar" : library.tabTitle)
                        .font(.rounded(.subheadline, weight: .bold))
                }
                if lesson != nil {
                    Picker("Guitar", selection: $lessonGuitarOn) {
                        Text("Play along").tag(true)
                        Text("On your own").tag(false)
                    }
                    .pickerStyle(.segmented)
                    Text(lessonGuitarOn ? "Hear the part while you play it."
                                        : "Only the click plays: the part is all yours.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Picker("Guitar", selection: $guitarSound) {
                        ForEach(GuitarSound.allCases) { sound in
                            Text(sound.title).tag(sound)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(guitarSound.explanation)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !bandStems.isEmpty {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                VStack(alignment: .leading, spacing: 8) {
                    Text(lesson == nil ? "Band" : "Metronome")
                        .font(.rounded(.subheadline, weight: .bold))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                              spacing: 8) {
                        ForEach(bandStems) { stem in bandToggle(stem) }
                    }
                }
            }
        }
        .card()
    }

    private func bandToggle(_ stem: InstrumentStem) -> some View {
        let isOn = !library.isStemMuted(stem)
        return Button {
            Haptics.selection()
            library.setStemMuted(isOn, for: stem)
        } label: {
            HStack(spacing: 8) {
                InstrumentIcon(stem: stem, size: 13, color: isOn ? stem.color : Theme.tertiaryText)
                    .frame(width: 20)
                Text(library.title(for: stem))
                    .font(.rounded(.subheadline, weight: .semibold))
                    .foregroundStyle(isOn ? Color.white : Theme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isOn ? stem.color : Theme.tertiaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(stem.color.opacity(isOn ? 0.16 : 0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(stem.color.opacity(isOn ? 0.45 : 0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(library.title(for: stem))
        .accessibilityValue(isOn ? "On" : "Muted")
    }

    private func setUp() {
        if lesson != nil {
            // A lesson plays its own two tracks: the guitar (unless turned off) and the click.
            // Nothing to restore afterwards: the Learn tab puts the previous song back.
            library.setPlaybackSource(.mix)
            for stem in bandStems { library.setStemMuted(false, for: stem) }
            applyGuitarSound()
            return
        }
        guard savedMutes == nil else { return }
        savedMutes = library.mutedStems
        savedSource = library.playbackSource
        // The workspace works on the separated tracks, so the guitar can be swapped or muted.
        library.setPlaybackSource(.mix)
        // Lessons start focused on the guitar; the band (other guitars too) is one tap away.
        for stem in bandStems {
            library.setStemMuted(true, for: stem)
        }
        applyGuitarSound()
        if DemoContent.flag("screenshotSheetPlay") {
            library.seek(to: 3)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { library.play() }
        }
    }

    private func tearDown() {
        guitarPart.stop()
        if let savedMutes {
            for stem in library.availableStems {
                library.setStemMuted(savedMutes.contains(stem), for: stem)
            }
        }
        if let savedSource { library.setPlaybackSource(savedSource) }
    }

    /// What plays for the guitar. Lessons have their own guitar track, so it's on or off.
    private var effectiveSound: GuitarSound {
        lesson == nil ? guitarSound : (lessonGuitarOn ? .original : .off)
    }

    private func applyGuitarSound() {
        for stem in library.tabStems {
            library.setStemMuted(effectiveSound != .original, for: stem)
        }
    }

    // MARK: - Playback

    /// Runs on every playback tick: follows the bar, loops it when asked, and keeps the
    /// generated guitar part playing in time.
    private func tick() {
        let time = library.livePlaybackTime
        updateBar(for: time)
        var limit: Double?
        if let loop = loopBar, bars.indices.contains(loop) {
            let bar = bars[loop]
            if library.isAnythingPlaying, time >= bar.end - 0.03, time < bar.end + 0.5 {
                guitarPart.stop()
                library.seek(to: bar.start)
                return
            }
            if time < bar.start - 0.3 || time >= bar.end + 0.5 {
                loopBar = barIndex   // moved somewhere else: loop the bar there instead
            }
            if let current = loopBar, bars.indices.contains(current) { limit = bars[current].end }
        }
        let playsTab = effectiveSound == .tab && library.isAnythingPlaying
        guitarPart.update(time: time, rate: Double(library.playbackRate),
                          heardAt: playsTab ? library.hostTime(atSongTime: time) : nil,
                          limit: limit)
    }

    private func updateBar(for time: Double) {
        guard !bars.isEmpty else {
            if barIndex != 0 { barIndex = 0 }
            return
        }
        if bars.indices.contains(barIndex), time >= bars[barIndex].start, time < bars[barIndex].end { return }
        var low = 0, high = bars.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if bars[middle].start <= time { low = middle } else { high = middle - 1 }
        }
        if barIndex != low { barIndex = low }
    }

    private func goToBar(previous: Bool) {
        guard !bars.isEmpty else {
            library.seek(to: library.currentTime + (previous ? -5 : 5))
            return
        }
        let time = library.livePlaybackTime
        var target = min(barIndex, bars.count - 1)
        if previous {
            // Like a music player: back to the start of this bar, or to the bar before when
            // already at its start.
            if time - bars[target].start < 0.75 { target = max(0, target - 1) }
        } else {
            target = min(bars.count - 1, target + 1)
        }
        guitarPart.stop()
        barIndex = target
        if loopBar != nil { loopBar = target }
        library.seek(to: bars[target].start)
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            CircleIconButton(systemImage: "xmark", size: 36,
                             accessibilityLabel: lesson == nil ? "Close sheet music" : "Close lesson") { dismiss() }
            VStack(alignment: .leading, spacing: 2) {
                Text(lesson?.lesson.title ?? library.currentSong?.title ?? "Guitar practice")
                    .font(.rounded(.headline, weight: .bold))
                    .lineLimit(1)
                if let subtitle = lesson?.subtitle ?? summary {
                    Text(subtitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if lesson != nil {
                Button {
                    Haptics.tap()
                    library.pause()
                    onLessonFinished?(Double(library.playbackRate))
                } label: {
                    Text("Done")
                        .font(.rounded(.subheadline, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Theme.accentGradient, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Finish the lesson and collect your stars")
            }
            settingsMenu
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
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
            if lesson == nil, let transcription = library.guitarTranscription {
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

    // MARK: - Transport

    private var transport: some View {
        VStack(spacing: 8) {
            Slider(value: Binding(get: { library.currentTime },
                                  set: { library.seek(to: $0) }),
                   in: 0...max(library.duration, 1))
                .tint(Theme.accent)
                .accessibilityLabel("Song position")
            HStack {
                Text(TimeFormat.clock(library.currentTime))
                Spacer()
                if !bars.isEmpty {
                    Text(loopBar != nil ? "Looping bar \(barIndex + 1) of \(bars.count)" : "Bar \(barIndex + 1) of \(bars.count)")
                        .foregroundStyle(loopBar != nil ? Theme.accent : Theme.secondaryText)
                }
                Spacer()
                Text("-" + TimeFormat.clock(max(0, library.duration - library.currentTime)))
            }
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(Theme.secondaryText)

            HStack(spacing: 0) {
                loopButton
                Spacer()
                CircleIconButton(systemImage: "backward.end.fill", size: 46, accessibilityLabel: "Previous bar") {
                    goToBar(previous: true)
                }
                Spacer()
                Button {
                    Haptics.tap()
                    library.togglePlayback()
                } label: {
                    Image(systemName: library.isAnythingPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: library.isAnythingPlaying ? 0 : 2)
                        .frame(width: 62, height: 62)
                        .background(Theme.accentGradient, in: Circle())
                        .shadow(color: Theme.accent.opacity(0.45), radius: 12, y: 5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(library.isAnythingPlaying ? "Pause" : "Play")
                Spacer()
                CircleIconButton(systemImage: "forward.end.fill", size: 46, accessibilityLabel: "Next bar") {
                    goToBar(previous: false)
                }
                Spacer()
                PlaybackSpeedButton(rate: $library.playbackRate, size: 44)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(Theme.backgroundBottom.opacity(0.85).ignoresSafeArea(edges: .bottom))
    }

    private var loopButton: some View {
        let isOn = loopBar != nil
        return Button {
            Haptics.selection()
            loopBar = isOn ? nil : min(barIndex, max(bars.count - 1, 0))
        } label: {
            Image(systemName: "repeat")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(isOn ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.09)),
                            in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(bars.isEmpty)
        .opacity(bars.isEmpty ? 0.4 : 1)
        .accessibilityLabel("Loop this bar")
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

// MARK: - Live guitar guidance

/// Follows the written guitar notes against the song's playback clock and shows where to
/// put your fingers.
private struct LiveGuitarFretboardCard: View {
    @ObservedObject var library: AudioLibrary
    let document: ScoreDocument?
    /// Lessons show a short neck around the frets they use.
    var isLesson = false

    fileprivate struct Position: Identifiable {
        let midi: Int
        let string: Int
        let fret: Int
        /// The finger the music asks for (lessons), if any.
        let finger: Int?
        var id: String { "\(midi)-\(string)-\(fret)" }
    }

    private struct ScoreNote {
        let midi: Int
        let string: Int
        let fret: Int
        let finger: Int?
        let start: Double
        var end: Double
    }

    private static let stringNames = ["Low E", "A", "D", "G", "B", "High E"]
    private static let noteNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
    @State private var scoreNotes: [ScoreNote] = []

    /// Uses the exact string and fret from the score and its written timing. Tied notes carry
    /// on across beats and bar lines.
    private func rebuildScoreNotes() {
        guard let document else {
            scoreNotes = []
            return
        }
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
                                                finger: note.finger, start: beat.time, end: beatEnd))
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
        scoreNotes.first { $0.start > library.currentTime }
    }

    /// After the last written note, keep showing it rather than an empty neck.
    private var shownNotes: [ScoreNote] {
        let current = currentNotes
        if !current.isEmpty { return current }
        if let nextNote { return [nextNote] }
        return scoreNotes.last.map { [$0] } ?? []
    }

    var body: some View {
        let current = currentNotes
        let positions = shownNotes.map { Position(midi: $0.midi, string: $0.string - 1, fret: $0.fret, finger: $0.finger) }
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: current.isEmpty ? "Get ready" : "Play now", systemImage: "guitars",
                       tint: InstrumentStem.guitar.color) {
                if current.isEmpty, let nextNote {
                    Text(String(format: "in %.1fs", max(0, nextNote.start - library.currentTime)))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                }
            }

            if document == nil {
                Label("Find the guitar notes to see where to put your fingers.", systemImage: "music.note")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else if positions.isEmpty {
                Label("No written guitar notes at this point in the song.", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                LiveFretboardNeck(positions: positions, isUpcoming: current.isEmpty,
                                  fretCount: isLesson ? lessonFrets : 24)
                    .frame(height: isLesson ? 150 : 174)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(positions.enumerated()), id: \.offset) { item in
                        let position = item.element
                        HStack(spacing: 7) {
                            Text(Self.noteName(position.midi))
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 30, alignment: .leading)
                            Text("\(Self.stringNames[min(max(position.string, 0), 5)]) string · \(position.fret == 0 ? "open" : "fret \(position.fret)")")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(Self.fingerHint(position))
                                .font(position.finger == nil ? .caption2 : .caption2.weight(.bold))
                                .foregroundStyle(position.finger == nil ? Theme.secondaryText : Theme.accent)
                        }
                    }
                }
            }
        }
        .card()
        .onAppear { rebuildScoreNotes() }
    }

    private static func noteName(_ midi: Int) -> String {
        "\(noteNames[((midi % 12) + 12) % 12])\(midi / 12 - 1)"
    }

    /// Frets shown for a lesson: from the nut to just past its highest note.
    private var lessonFrets: Int {
        max(5, (scoreNotes.map(\.fret).max() ?? 0) + 2)
    }

    private static let fingerNames = ["Index finger", "Middle finger", "Ring finger", "Little finger"]

    private static func fingerHint(_ position: Position) -> String {
        if position.fret > 0, let finger = position.finger, (1...4).contains(finger) {
            return fingerNames[finger - 1]
        }
        switch position.fret {
        case 0: return "Open string"
        case 1: return "Index finger"
        case 2: return "Middle finger"
        case 3: return "Ring finger"
        case 4: return "Little finger"
        default: return "Shift your hand up"
        }
    }
}

/// Compact six-string neck with the current or upcoming notes highlighted.
private struct LiveFretboardNeck: View {
    let positions: [LiveGuitarFretboardCard.Position]
    let isUpcoming: Bool
    /// The full 24 frets for songs, so high notes stay on the neck; fewer for lessons.
    var fretCount = 24

    private let left: CGFloat = 24
    private let right: CGFloat = 10
    private let top: CGFloat = 18
    private let bottom: CGFloat = 12
    private var markers: [Int] { [3, 5, 7, 9, 12, 15, 17, 19, 21, 24].filter { $0 <= fretCount } }

    var body: some View {
        GeometryReader { geometry in
            let boardWidth = max(1, geometry.size.width - left - right)
            let boardHeight = max(1, geometry.size.height - top - bottom)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    let board = CGRect(x: left, y: top, width: boardWidth, height: boardHeight)
                    context.fill(Path(roundedRect: board, cornerRadius: 8),
                                 with: .color(Color(red: 0.25, green: 0.15, blue: 0.10)))
                    for string in 0..<6 {
                        let y = top + boardHeight * CGFloat(string) / 5
                        var path = Path()
                        path.move(to: CGPoint(x: left, y: y))
                        path.addLine(to: CGPoint(x: left + boardWidth, y: y))
                        context.stroke(path, with: .color(string < 3 ? Color(white: 0.82) : Color(red: 0.88, green: 0.72, blue: 0.50)),
                                       lineWidth: string < 3 ? 1.4 : 2.2)
                    }
                    for fret in 0...fretCount {
                        let x = left + boardWidth * CGFloat(fret) / CGFloat(fretCount)
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: top))
                        path.addLine(to: CGPoint(x: x, y: top + boardHeight))
                        context.stroke(path, with: .color(fret == 0 ? Color.white.opacity(0.9) : Color.white.opacity(0.30)),
                                       lineWidth: fret == 0 ? 3 : 0.8)
                    }
                    for fret in markers {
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
                    let finger = position.fret > 0 ? position.finger : nil
                    Circle()
                        .fill(Theme.accentGradient)
                        .frame(width: finger == nil ? 22 : 26, height: finger == nil ? 22 : 26)
                        .overlay {
                            Text(finger.map(String.init) ?? Self.noteLetter(position.midi))
                                .font(.system(size: finger == nil ? 8 : 13, weight: .heavy, design: .rounded))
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
                ForEach(markers, id: \.self) { fret in
                    Text("\(fret)")
                        .font(.system(size: 8, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.tertiaryText)
                        .position(x: left + boardWidth * (CGFloat(fret) - 0.5) / CGFloat(fretCount), y: 7)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Guitar neck with \(positions.count) \(isUpcoming ? "upcoming" : "current") note positions"
                            + (positions.contains { $0.finger != nil } ? ", numbered with the finger to use" : ""))
    }

    private static func noteLetter(_ midi: Int) -> String {
        ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"][((midi % 12) + 12) % 12]
    }
}
