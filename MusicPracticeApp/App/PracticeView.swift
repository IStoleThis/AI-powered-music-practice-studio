import SwiftUI

/// What the main play button plays.
enum PlaybackSource: String, CaseIterable, Identifiable {
    case fullSong, stems
    var id: String { rawValue }
    var title: String { self == .fullSong ? "Full song" : "Instrument mix" }
}

struct PracticeView: View {
    @ObservedObject var library: AudioLibrary
    @ObservedObject var separator: DemucsSeparationService
    @ObservedObject var sixStemSeparator: HTDemucsSixStemService
    @ObservedObject var transcriber: GuitarTranscriber
    @Binding var selectedTab: Int
    @Binding var errorMessage: String?
    let onImport: () -> Void
    let onImportStem: (InstrumentStem) -> Void

    @State private var source: PlaybackSource = .fullSong
    @State private var waveform: [Float] = []
    @State private var soloStem: InstrumentStem?
    @State private var showingSheetMusic = false

    @State private var metronome = MetronomeEngine()
    @State private var bpm = 80
    @State private var metronomeRunning = false
    @State private var beat = -1
    @State private var tapTimes: [Date] = []

    private let speedPresets: [Float] = [0.5, 0.75, 1.0, 1.25]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        if let song = library.currentSong {
                            header(song)
                            playerCard
                            liveFretboardCard
                            speedCard
                            sheetMusicCard(proxy).id("sheetmusic")
                            instrumentsCard.id("mixer")
                            separationCard.id("separation")
                            metronomeCard.id("metronome")
                        } else {
                            noSongCard
                            metronomeCard.id("metronome")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                }
                .background(AppBackground())
                .onAppear {
                    if let target = DemoContent.scrollTarget {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                    }
                    if DemoContent.flag("screenshotSheet") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            if library.guitarTranscription != nil { showingSheetMusic = true }
                        }
                    }
                }
            }
            .navigationTitle("Practice")
            .navigationBarTitleDisplayMode(.inline)
        }
        .fullScreenCover(isPresented: $showingSheetMusic) {
            SheetMusicView(library: library, onTogglePlayback: togglePlayback)
        }
        .task(id: library.currentSong?.id) { await refreshForCurrentSong() }
        .onChange(of: library.availableStems) { stems in
            soloStem = nil
            if stems.isEmpty { source = .fullSong }
            else if !library.isAnythingPlaying { source = .stems }
        }
        .onChange(of: source) { newSource in switchSource(to: newSource) }
        .onChange(of: bpm) { newValue in metronome.bpm = newValue }
        .onAppear {
            metronome.bpm = bpm
            metronome.onBeat = { beat = (beat + 1) % 4 }
        }
    }

    // MARK: - Header

    private func header(_ song: SongProject) -> some View {
        HStack(spacing: 16) {
            SongArtwork(title: song.title, size: 78)
            VStack(alignment: .leading, spacing: 5) {
                Eyebrow(text: library.isAnythingPlaying ? "Now playing" : "Now practicing")
                Text(song.title)
                    .font(.rounded(.title2, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                    Text(TimeFormat.clock(library.duration))
                    if !library.availableStems.isEmpty {
                        Text("·")
                        Text("\(library.availableStems.count) tracks")
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    // MARK: - Player

    private var isPlaying: Bool { library.isAnythingPlaying }

    private var progress: Double {
        guard library.duration > 0 else { return 0 }
        return min(1, max(0, library.currentTime / library.duration))
    }

    private var playerCard: some View {
        VStack(spacing: 16) {
            if !library.availableStems.isEmpty {
                Picker("Play", selection: $source) {
                    ForEach(PlaybackSource.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }

            WaveformScrubber(samples: waveform, progress: progress) { fraction in
                library.seek(to: fraction * library.duration)
            }
            .frame(height: 70)
            .accessibilityElement()
            .accessibilityLabel("Song position")
            .accessibilityValue("\(TimeFormat.clock(library.currentTime)) of \(TimeFormat.clock(library.duration))")

            HStack {
                Text(TimeFormat.clock(library.currentTime))
                Spacer()
                Text("-" + TimeFormat.clock(max(0, library.duration - library.currentTime)))
            }
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(Theme.secondaryText)
            .padding(.top, -6)

            HStack(spacing: 0) {
                CircleIconButton(systemImage: "backward.end.fill", size: 40, accessibilityLabel: "Back to start") {
                    library.seek(to: 0)
                }
                Spacer()
                CircleIconButton(systemImage: "gobackward.5", size: 50, accessibilityLabel: "Back 5 seconds") {
                    library.seek(to: library.currentTime - 5)
                }
                Spacer()
                Button(action: togglePlayback) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: isPlaying ? 0 : 2)
                        .frame(width: 78, height: 78)
                        .background(Theme.accentGradient, in: Circle())
                        .shadow(color: Theme.accent.opacity(0.5), radius: 18, y: 8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
                Spacer()
                CircleIconButton(systemImage: "goforward.5", size: 50, accessibilityLabel: "Forward 5 seconds") {
                    library.seek(to: library.currentTime + 5)
                }
                Spacer()
                CircleIconButton(systemImage: "stop.fill", size: 40, accessibilityLabel: "Stop") {
                    library.stop()
                }
            }
            .padding(.horizontal, 2)
        }
        .card(padding: 18)
    }

    private func togglePlayback() {
        Haptics.tap()
        if source == .stems && !library.availableStems.isEmpty {
            library.toggleStemMixPlayback()
        } else {
            library.playPause()
        }
    }

    /// Hands playback over between the full song and the stem mix at the same position.
    private func switchSource(to newSource: PlaybackSource) {
        guard isPlaying else { return }
        if newSource == .stems, library.isPlaying, !library.availableStems.isEmpty {
            library.toggleStemMixPlayback()
        } else if newSource == .fullSong, library.isStemMixPlaying {
            library.playPause()
        }
    }

    private func refreshForCurrentSong() async {
        waveform = []
        soloStem = nil
        source = library.availableStems.isEmpty ? .fullSong : .stems
        guard let url = library.currentSongURL else { return }
        let samples = await WaveformAnalyzer.envelope(of: url)
        withAnimation(.easeOut(duration: 0.35)) { waveform = samples }
    }

    // MARK: - Sheet music

    private func sheetMusicCard(_ proxy: ScrollViewProxy) -> some View {
        SheetMusicCard(
            library: library,
            transcriber: transcriber,
            isSeparating: separator.isBusy || sixStemSeparator.isBusy,
            onOpen: { showingSheetMusic = true },
            onShowSeparation: {
                withAnimation { proxy.scrollTo("separation", anchor: .top) }
            },
            onError: { errorMessage = $0 }
        )
    }

    // MARK: - Speed

    private var speedCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Speed", systemImage: "speedometer") {
                Text(String(format: "%.2f×", library.playbackRate))
                    .font(.rounded(.headline, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
            }
            HStack(spacing: 8) {
                ForEach(speedPresets, id: \.self) { value in
                    Chip(title: speedLabel(value), isSelected: abs(library.playbackRate - value) < 0.001) {
                        library.playbackRate = value
                    }
                }
            }
            Slider(value: Binding(get: { Double(library.playbackRate) },
                                  set: { library.playbackRate = Float(($0 * 20).rounded() / 20) }),
                   in: 0.5...1.5)
                .tint(Theme.accent)
                .accessibilityLabel("Playback speed")
            Label("Pitch stays the same at every speed.", systemImage: "tuningfork")
                .font(.caption)
                .foregroundStyle(Theme.tertiaryText)
        }
        .card()
    }

    private func speedLabel(_ value: Float) -> String {
        String(format: "%g×", value)
    }

    // MARK: - Instruments

    private var instrumentsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Instruments", systemImage: "slider.horizontal.3", tint: Theme.violet) {
                Menu {
                    Section("Add your own track") {
                        ForEach(InstrumentStem.allCases) { stem in
                            Button(stem.title) { onImportStem(stem) }
                        }
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Theme.accent)
                }
                .accessibilityLabel("Add a track file")
            }

            if library.availableStems.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.tertiaryText)
                    Text("No instrument tracks yet. Split the song with AI below, or add your own track files with +.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                          spacing: 12) {
                    ForEach(library.availableStems) { stem in
                        StemTile(
                            stem: stem,
                            volume: Binding(get: { Double(library.stemVolume(for: stem)) },
                                            set: { library.setStemVolume(Float($0), for: stem) }),
                            isMuted: library.isStemMuted(stem),
                            isSoloed: soloStem == stem,
                            onMute: { toggleMute(stem) },
                            onSolo: { toggleSolo(stem) }
                        )
                    }
                }
                if source == .fullSong {
                    Label("Switch to Instrument mix above to hear these levels.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
        }
        .card()
    }

    private func toggleMute(_ stem: InstrumentStem) {
        Haptics.selection()
        soloStem = nil
        library.setStemMuted(!library.isStemMuted(stem), for: stem)
    }

    private func toggleSolo(_ stem: InstrumentStem) {
        Haptics.selection()
        if soloStem == stem {
            soloStem = nil
            for other in library.availableStems { library.setStemMuted(false, for: other) }
        } else {
            soloStem = stem
            for other in library.availableStems { library.setStemMuted(other != stem, for: other) }
        }
    }

    // MARK: - AI separation

    private var separationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Split with AI")
                        .font(.rounded(.headline, weight: .bold))
                    Text("Runs privately on this iPhone")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }

            HStack(spacing: 8) {
                ForEach([InstrumentStem.vocals, .drums, .bass, .other]) { stem in
                    VStack(spacing: 6) {
                        InstrumentIcon(stem: stem, size: 15)
                            .frame(height: 18)
                        Text(stem.title)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(stem.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            Button {
                Task {
                    do { try await library.separateCurrentSong(using: separator) }
                    catch { errorMessage = error.localizedDescription }
                }
            } label: {
                Label(separator.isBusy ? "Separating…" : (library.availableStems.isEmpty ? "Split into 4 tracks" : "Split again"),
                      systemImage: separator.isBusy ? "hourglass" : "sparkles")
            }
            .buttonStyle(GradientButtonStyle())
            .disabled(separator.isBusy || sixStemSeparator.isBusy)

            if separator.isBusy {
                progressRow(value: separator.progress, status: separator.status)
            } else if separator.progress >= 1 {
                Label(separator.status, systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            sixStemSection
        }
        .card()
    }

    @ViewBuilder private var sixStemSection: some View {
        if let report = sixStemSeparator.interruptedRunReport {
            VStack(alignment: .leading, spacing: 8) {
                Label("The last guitar extraction didn't finish", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text(report)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    ShareLink(item: HTDemucsSixStemService.runLogURL) {
                        Label("Share run log", systemImage: "square.and.arrow.up")
                    }
                    Spacer()
                    Button("Dismiss") { sixStemSeparator.dismissInterruptedRunReport() }
                }
                .font(.caption.weight(.semibold))
            }
            .padding(12)
            .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }

        HStack(alignment: .top, spacing: 12) {
            InstrumentIcon(stem: .guitar, size: 17)
                .frame(width: 36, height: 36)
                .background(InstrumentStem.guitar.color.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Isolate guitar")
                        .font(.rounded(.subheadline, weight: .bold))
                    Badge(text: "Beta", color: InstrumentStem.guitar.color)
                }
                Text("A larger six-instrument model that pulls out a dedicated guitar track. Takes a few minutes.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        Button {
            Task {
                do { try await library.separateCurrentSong(using: sixStemSeparator) }
                catch is CancellationError { /* Stopped by the user or by leaving the app. */ }
                catch { errorMessage = error.localizedDescription }
            }
        } label: {
            Label {
                Text(sixStemSeparator.isBusy ? "Isolating guitar…" : "Isolate guitar track")
            } icon: {
                if sixStemSeparator.isBusy {
                    Image(systemName: "hourglass")
                } else {
                    PickShape().frame(width: 14, height: 16)
                }
            }
        }
        .buttonStyle(GlassButtonStyle())
        .disabled(sixStemSeparator.isBusy || separator.isBusy)

        if sixStemSeparator.isBusy {
            progressRow(value: sixStemSeparator.progress, status: sixStemSeparator.status) {
                Button("Stop", role: .destructive) { sixStemSeparator.cancel() }
                    .font(.caption.weight(.bold))
            }
            Label("Keep Music Practice open — the screen stays on until it finishes.", systemImage: "iphone")
                .font(.caption2)
                .foregroundStyle(Theme.tertiaryText)
        } else if sixStemSeparator.progress >= 1 || sixStemSeparator.status.hasPrefix("Six-stem run") {
            Text(sixStemSeparator.status)
                .font(.caption.weight(.semibold))
                .foregroundStyle(sixStemSeparator.progress >= 1 ? Color.green : Theme.secondaryText)
        }
    }

    private func progressRow(value: Double, status: String) -> some View {
        progressRow(value: value, status: status) { EmptyView() }
    }

    private func progressRow<Accessory: View>(value: Double, status: String,
                                              @ViewBuilder accessory: () -> Accessory) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: min(max(value, 0), 1))
                .tint(Theme.accent)
            HStack(alignment: .firstTextBaseline) {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
                Spacer()
                Text("\(Int(min(max(value, 0), 1) * 100))%")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Theme.accent)
                accessory()
            }
        }
    }

    // MARK: - Metronome

    private var metronomeCard: some View {
        VStack(spacing: 16) {
            CardHeader(title: "Metronome", systemImage: "metronome.fill", tint: Color(red: 0.30, green: 0.80, blue: 1.0)) {
                Text(tempoName(bpm))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }

            HStack {
                CircleIconButton(systemImage: "minus", size: 48, accessibilityLabel: "Slower") {
                    bpm = max(30, bpm - 1)
                }
                Spacer()
                VStack(spacing: 0) {
                    Text("\(bpm)")
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.2), value: bpm)
                    Text("BPM")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(2)
                        .foregroundStyle(Theme.tertiaryText)
                }
                Spacer()
                CircleIconButton(systemImage: "plus", size: 48, accessibilityLabel: "Faster") {
                    bpm = min(240, bpm + 1)
                }
            }

            HStack(spacing: 14) {
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(metronomeRunning && beat == index
                              ? AnyShapeStyle(Theme.accentGradient)
                              : AnyShapeStyle(Color.white.opacity(0.12)))
                        .frame(width: index == 0 ? 16 : 12, height: index == 0 ? 16 : 12)
                        .scaleEffect(metronomeRunning && beat == index ? 1.25 : 1)
                        .animation(.easeOut(duration: 0.12), value: beat)
                }
            }
            .frame(height: 20)
            .accessibilityHidden(true)

            Slider(value: Binding(get: { Double(bpm) }, set: { bpm = Int($0) }), in: 30...240, step: 1)
                .tint(Theme.accent)
                .accessibilityLabel("Tempo")

            HStack(spacing: 12) {
                Button(action: tapTempo) {
                    Label("Tap tempo", systemImage: "hand.tap.fill")
                }
                .buttonStyle(GlassButtonStyle(compact: true))

                Button(action: toggleMetronome) {
                    Label(metronomeRunning ? "Stop" : "Start",
                          systemImage: metronomeRunning ? "stop.fill" : "play.fill")
                }
                .buttonStyle(GradientButtonStyle(compact: true))
            }
        }
        .card()
    }

    private func toggleMetronome() {
        Haptics.tap()
        if metronomeRunning {
            metronome.stop()
            beat = -1
        } else {
            metronome.bpm = bpm
            beat = -1
            metronome.start()
        }
        metronomeRunning = metronome.isRunning
    }

    private func tapTempo() {
        Haptics.tap()
        let now = Date()
        tapTimes = Array((tapTimes + [now]).filter { now.timeIntervalSince($0) < 3 }.suffix(6))
        guard tapTimes.count >= 2 else { return }
        let intervals = zip(tapTimes.dropFirst(), tapTimes).map { $0.timeIntervalSince($1) }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        guard average > 0 else { return }
        bpm = min(240, max(30, Int((60 / average).rounded())))
    }

    private func tempoName(_ bpm: Int) -> String {
        switch bpm {
        case ..<60: return "Largo · very slow"
        case ..<76: return "Adagio · slow"
        case ..<108: return "Andante · walking"
        case ..<120: return "Moderato · medium"
        case ..<156: return "Allegro · fast"
        case ..<200: return "Presto · very fast"
        default: return "Prestissimo"
        }
    }

    // MARK: - No song

    private var noSongCard: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Theme.accentGradient)
                    .frame(width: 110, height: 110)
                    .blur(radius: 40)
                    .opacity(0.5)
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(Theme.accentGradient)
            }
            .padding(.top, 10)
            VStack(spacing: 8) {
                Text("Pick a song to practice")
                    .font(.rounded(.title2, weight: .bold))
                Text("Choose one from your library or import a new song. You can still use the metronome below.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                Button {
                    selectedTab = DemoContent.Tab.library.rawValue
                } label: {
                    Label("Library", systemImage: "music.note.list")
                }
                .buttonStyle(GlassButtonStyle())
                Button(action: onImport) {
                    Label("Import", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(GradientButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .card(padding: 22)
    }

    // MARK: - Live fretboard

    private var liveFretboardCard: some View {
        LiveGuitarFretboardCard(library: library)
    }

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

// MARK: - Components

/// One instrument in the mixer: level, mute and solo.
struct StemTile: View {
    let stem: InstrumentStem
    @Binding var volume: Double
    let isMuted: Bool
    let isSoloed: Bool
    let onMute: () -> Void
    let onSolo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                InstrumentIcon(stem: stem, size: 15)
                    .frame(width: 32, height: 32)
                    .background(stem.color.opacity(0.18), in: Circle())
                Text(stem.title)
                    .font(.rounded(.subheadline, weight: .bold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            Slider(value: $volume, in: 0...1)
                .tint(stem.color)
                .disabled(isMuted)
                .accessibilityLabel("\(stem.title) volume")

            HStack(spacing: 6) {
                toggle("M", active: isMuted, color: Color(red: 1.0, green: 0.35, blue: 0.35),
                       label: isMuted ? "Unmute \(stem.title)" : "Mute \(stem.title)", action: onMute)
                toggle("S", active: isSoloed, color: Color(red: 1.0, green: 0.80, blue: 0.25),
                       label: isSoloed ? "Stop soloing \(stem.title)" : "Solo \(stem.title)", action: onSolo)
                Spacer(minLength: 0)
                Text(isMuted ? "Muted" : "\(Int((volume * 100).rounded()))%")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(stem.color.opacity(isMuted ? 0.04 : 0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(stem.color.opacity(isSoloed ? 0.9 : 0.22), lineWidth: isSoloed ? 1.5 : 1)
        )
        .opacity(isMuted ? 0.6 : 1)
        .animation(.easeOut(duration: 0.15), value: isMuted)
    }

    private func toggle(_ letter: String, active: Bool, color: Color, label: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(letter)
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(active ? Color.black : Theme.secondaryText)
                .frame(width: 28, height: 24)
                .background(active ? AnyShapeStyle(color) : AnyShapeStyle(Color.white.opacity(0.08)),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Real waveform of the song; drag or tap anywhere to seek.
struct WaveformScrubber: View {
    let samples: [Float]
    let progress: Double
    let onSeek: (Double) -> Void

    @State private var dragFraction: Double?

    var body: some View {
        GeometryReader { geometry in
            let shown = dragFraction ?? progress
            let bars = samples.isEmpty ? Array(repeating: Float(0.12), count: 80) : samples
            ZStack(alignment: .leading) {
                WaveformShape(samples: bars)
                    .fill(Color.white.opacity(0.16))
                WaveformShape(samples: bars)
                    .fill(Theme.accentGradientHorizontal)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: geometry.size.width * shown)
                    }
                Capsule()
                    .fill(Color.white)
                    .frame(width: 3, height: geometry.size.height)
                    .shadow(color: Theme.accent.opacity(0.8), radius: 6)
                    .offset(x: max(0, min(geometry.size.width - 3, geometry.size.width * shown - 1.5)))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragFraction = min(max(0, value.location.x / geometry.size.width), 1)
                    }
                    .onEnded { value in
                        let fraction = min(max(0, value.location.x / geometry.size.width), 1)
                        dragFraction = nil
                        onSeek(fraction)
                    }
            )
        }
    }
}

struct WaveformShape: Shape {
    let samples: [Float]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !samples.isEmpty else { return path }
        let count = CGFloat(samples.count)
        let spacing: CGFloat = 2
        let barWidth = max(1.5, (rect.width - spacing * (count - 1)) / count)
        for (index, sample) in samples.enumerated() {
            let height = max(4, CGFloat(sample) * rect.height)
            let x = CGFloat(index) * (barWidth + spacing)
            let bar = CGRect(x: x, y: rect.midY - height / 2, width: barWidth, height: height)
            path.addRoundedRect(in: bar, cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2))
        }
        return path
    }
}
