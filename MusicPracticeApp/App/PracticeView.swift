import SwiftUI

/// The song being practised: one player card, the guitar part, and the instrument tracks.
struct PracticeView: View {
    @ObservedObject var library: AudioLibrary
    @ObservedObject var separator: DemucsSeparationService
    @ObservedObject var sixStemSeparator: HTDemucsSixStemService
    @ObservedObject var transcriber: GuitarTranscriber
    @ObservedObject var guitarSplitter: GuitarPartSplitService
    @Binding var selectedTab: Int
    @Binding var errorMessage: String?
    let onImport: () -> Void
    let onImportStem: (InstrumentStem) -> Void

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var waveform: [Float] = []
    @State private var soloStem: InstrumentStem?
    @State private var showingSheetMusic = false
    /// What repeats on the sheet music screen; kept while this song is open.
    @State private var repeats = RepeatMode.off

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        if let song = library.currentSong {
                            playerCard(song)
                            SheetMusicCard(
                                library: library,
                                transcriber: transcriber,
                                sixStemSeparator: sixStemSeparator,
                                guitarSplitter: guitarSplitter,
                                isSplitting: separator.isBusy,
                                onOpen: { showingSheetMusic = true },
                                onError: { errorMessage = $0 }
                            )
                            .id("sheetmusic")
                            instrumentsCard.id("instruments")
                        } else {
                            noSongCard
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
                    if DemoContent.flag("screenshotFindGuitars") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { findGuitars(demo: true) }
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
            SheetMusicView(library: library, repeats: $repeats)
        }
        .task(id: library.currentSong?.id) { await refreshForCurrentSong() }
        .onChange(of: library.currentSong?.id) { _ in repeats = .off }
        .onChange(of: library.availableStems) { _ in soloStem = nil }
    }

    // MARK: - Player

    private var isPlaying: Bool { library.isAnythingPlaying }

    /// A phone on its side is wide but low: the controls move up beside the title.
    private var isCompact: Bool { verticalSizeClass == .compact }

    private func playerCard(_ song: SongProject) -> some View {
        VStack(spacing: isCompact ? 10 : 14) {
            HStack(spacing: 14) {
                HStack(spacing: 14) {
                    SongArtwork(title: song.title, size: isCompact ? 44 : 58)
                    VStack(alignment: .leading, spacing: isCompact ? 2 : 4) {
                        Text(song.title)
                            .font(.rounded(isCompact ? .headline : .title3, weight: .bold))
                            .lineLimit(isCompact ? 1 : 2)
                            .minimumScaleFactor(0.8)
                        Text(detailLine)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                if isCompact { controls }
            }

            SongPosition(clock: library.clock, duration: library.duration, samples: waveform,
                         height: isCompact ? 40 : 64) { fraction in
                library.seek(to: fraction * library.duration)
            }

            if !isCompact { controls.padding(.horizontal, 2) }
        }
        .card(padding: isCompact ? 12 : 18)
    }

    private var controls: some View {
        let playSize: CGFloat = isCompact ? 46 : 76
        return HStack(spacing: isCompact ? 10 : 0) {
            CircleIconButton(systemImage: "backward.end.fill", size: isCompact ? 36 : 44, accessibilityLabel: "Back to start") {
                library.seek(to: 0)
            }
            gap
            CircleIconButton(systemImage: "gobackward.5", size: isCompact ? 38 : 50, accessibilityLabel: "Back 5 seconds") {
                library.seek(to: library.currentTime - 5)
            }
            gap
            Button {
                Haptics.tap()
                library.togglePlayback()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: playSize * 0.39, weight: .bold))
                    .foregroundStyle(.white)
                    .offset(x: isPlaying ? 0 : 2)
                    .frame(width: playSize, height: playSize)
                    .background(Theme.accentGradient, in: Circle())
                    .shadow(color: Theme.accent.opacity(isCompact ? 0 : 0.5), radius: 18, y: 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            gap
            CircleIconButton(systemImage: "goforward.5", size: isCompact ? 38 : 50, accessibilityLabel: "Forward 5 seconds") {
                library.seek(to: library.currentTime + 5)
            }
            gap
            PlaybackSpeedButton(rate: $library.playbackRate, size: isCompact ? 36 : 44)
        }
        .fixedSize(horizontal: isCompact, vertical: false)
    }

    /// Between the controls: they spread over the width, except beside the title.
    @ViewBuilder private var gap: some View {
        if !isCompact { Spacer() }
    }

    /// "3:24 · Your mix": the length, and which version plays when the song has tracks.
    private var detailLine: String {
        var parts = [TimeFormat.clock(library.duration)]
        if !library.availableStems.isEmpty { parts.append(library.playbackSource.title) }
        return parts.joined(separator: " · ")
    }

    private func refreshForCurrentSong() async {
        waveform = []
        soloStem = nil
        guard let url = library.currentSongURL else { return }
        let samples = await WaveformAnalyzer.envelope(of: url)
        withAnimation(.easeOut(duration: 0.35)) { waveform = samples }
    }

    // MARK: - Instruments

    private var isSplitting: Bool { separator.isBusy || sixStemSeparator.isBusy }

    private var instrumentsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Instruments", systemImage: "slider.horizontal.3", tint: Theme.violet) {
                instrumentsMenu
            }

            separationStatus

            if library.availableStems.isEmpty {
                if !isSplitting { splitPrompt }
            } else {
                if !isSplitting && !guitarSplitter.isBusy {
                    if library.canLookForGuitarParts {
                        guitarPrompt("More than one guitar?", "Give each guitar its own track and tab.",
                                     button: "Find each", label: "Find each guitar")
                    } else if library.canSplitGuitarsCleaner {
                        guitarPrompt("Cleaner guitars", "The app got better at splitting them.",
                                     button: "Split again", label: "Split the guitars again")
                    }
                }
                Picker("Play", selection: Binding(get: { library.playbackSource },
                                                  set: { library.setPlaybackSource($0) })) {
                    ForEach(PlaybackSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.segmented)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                          spacing: 12) {
                    ForEach(library.mixerStems) { stem in
                        StemTile(
                            stem: stem,
                            title: library.title(for: stem),
                            volume: Binding(get: { Double(library.stemVolume(for: stem)) },
                                            set: { value in
                                                library.setStemVolume(Float(value), for: stem)
                                                useMix()
                                            }),
                            isMuted: library.isStemMuted(stem),
                            isSoloed: soloStem == stem,
                            onMute: { toggleMute(stem) },
                            onSolo: { toggleSolo(stem) }
                        )
                    }
                }
                .opacity(library.playbackSource == .original ? 0.7 : 1)

                if let hint = mixerHint {
                    Label(hint, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(Theme.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card()
    }

    private var mixerHint: String? {
        if library.playbackSource == .original { return "Playing the original song. Change any track to hear your mix." }
        if soloStem?.isGuitarPart == true {
            return "One guitar lifted out of several can sound a little hollow. Solo All guitars for the most natural sound."
        }
        return nil
    }

    /// Offered when the song has a guitar track that hasn't been searched for separate guitars, or
    /// guitars that were split before the app got better at it.
    private func guitarPrompt(_ title: String, _ text: String, button: String, label: String) -> some View {
        HStack(spacing: 12) {
            InstrumentIcon(stem: .guitar, size: 15)
                .frame(width: 34, height: 34)
                .background(InstrumentStem.guitar.color.opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.rounded(.subheadline, weight: .bold))
                Text(text)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(button) { findGuitars() }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Theme.accentGradient, in: Capsule())
                .buttonStyle(.plain)
                .accessibilityLabel(label)
        }
        .padding(12)
        .background(InstrumentStem.guitar.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(InstrumentStem.guitar.color.opacity(0.25), lineWidth: 1))
    }

    private var splitPrompt: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Split the song into vocals, drums, bass and everything else, then mute, solo or turn down each part. It runs privately on this iPhone.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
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
            .accessibilityHidden(true)
            Button(action: split) {
                Label("Split into instruments", systemImage: "wand.and.stars")
            }
            .buttonStyle(GradientButtonStyle())
        }
    }

    private var instrumentsMenu: some View {
        Menu {
            Button(action: split) {
                Label(library.availableStems.isEmpty ? "Split into instruments" : "Split again", systemImage: "wand.and.stars")
            }
            .disabled(isSplitting)
            Button(action: isolateGuitar) {
                Label("Isolate the guitar (beta)", systemImage: "guitars")
            }
            .disabled(isSplitting)
            if !library.guitarParts.isEmpty {
                Button { library.mergeGuitarParts() } label: {
                    Label("Put the guitars back together", systemImage: "arrow.triangle.merge")
                }
                .disabled(isSplitting || sixStemSeparator.isBusy || guitarSplitter.isBusy)
            } else if library.stemURL(for: .guitar) != nil {
                Button { findGuitars() } label: {
                    Label("Find each guitar", systemImage: "arrow.left.and.right")
                }
                .disabled(isSplitting || sixStemSeparator.isBusy || guitarSplitter.isBusy)
            }
            Menu {
                ForEach(InstrumentStem.importable) { stem in
                    Button(stem.title) { onImportStem(stem) }
                }
            } label: {
                Label("Add your own track", systemImage: "square.and.arrow.down")
            }
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.system(size: 24, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.accent)
        }
        .accessibilityLabel("Track options")
    }

    /// Progress of a running split. Guitar isolation started for the sheet music shows its
    /// progress on the sheet music card instead.
    @ViewBuilder private var separationStatus: some View {
        if let report = sixStemSeparator.interruptedRunReport {
            VStack(alignment: .leading, spacing: 8) {
                Label("The last guitar isolation didn't finish", systemImage: "exclamationmark.triangle.fill")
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

        if guitarSplitter.isBusy {
            ProgressRow(title: "Finding each guitar", value: guitarSplitter.progress, status: guitarSplitter.status) {
                Button("Stop", role: .destructive) { guitarSplitter.cancel() }
                    .font(.caption.weight(.bold))
            }
        } else if let summary = guitarSplitter.lastSummary {
            HStack(alignment: .top, spacing: 8) {
                Label(summary, systemImage: library.guitarParts.isEmpty ? "info.circle.fill" : "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(library.guitarParts.isEmpty ? Theme.secondaryText : Color.green)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button {
                    guitarSplitter.dismissSummary()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.tertiaryText)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }

        if separator.isBusy {
            ProgressRow(title: "Splitting into instruments", value: separator.progress, status: separator.status)
        } else if sixStemSeparator.isBusy && library.guitarTranscription != nil {
            ProgressRow(title: "Isolating the guitar", value: sixStemSeparator.progress, status: sixStemSeparator.status) {
                Button("Stop", role: .destructive) { sixStemSeparator.cancel() }
                    .font(.caption.weight(.bold))
            }
        } else if !separator.isBusy, separator.progress >= 1, !separator.status.isEmpty {
            Label(separator.status, systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.green)
        }
    }

    private func split() {
        Task {
            do { try await library.separateCurrentSong(using: separator) }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func isolateGuitar() {
        Task {
            do {
                try await library.separateCurrentSong(using: sixStemSeparator)
                // Songs often have more than one guitar: look for them right away (seconds).
                try await library.splitGuitarParts(using: guitarSplitter)
            }
            catch is CancellationError { /* Stopped by the user or by leaving the app. */ }
            catch { errorMessage = error.localizedDescription }
        }
    }

    /// Looks for separate guitars in the guitar track and gives each its own track.
    private func findGuitars(demo: Bool = false) {
        guard !guitarSplitter.isBusy else { return }
        Task {
            do {
                let result = try await library.splitGuitarParts(using: guitarSplitter)
                if result.foundSeveral {
                    soloStem = nil   // new tracks, all of them on
                    Haptics.success()
                    if library.playbackSource != .mix { library.setPlaybackSource(.mix) }
                }
            }
            catch is CancellationError { /* Stopped with the Stop button. */ }
            catch { errorMessage = error.localizedDescription }
            if demo {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { DemoContent.markReady() }
            }
        }
    }

    /// Changing a track means the user wants to hear the mix.
    private func useMix() {
        if library.playbackSource != .mix { library.setPlaybackSource(.mix) }
    }

    private func toggleMute(_ stem: InstrumentStem) {
        Haptics.selection()
        soloStem = nil
        library.setStemMuted(!library.isStemMuted(stem), for: stem)
        useMix()
    }

    private func toggleSolo(_ stem: InstrumentStem) {
        Haptics.selection()
        soloStem = soloStem == stem ? nil : stem
        library.soloStem(soloStem)
        useMix()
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
                Text("Choose one from your library or import a new song.")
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
}

// MARK: - Components

/// The waveform and the time played and left. A view of its own, so only this small part is
/// redrawn as the song moves on.
private struct SongPosition: View {
    @ObservedObject var clock: PlaybackClock
    let duration: TimeInterval
    let samples: [Float]
    var height: CGFloat = 64
    /// Called with the place tapped or dragged to, 0 at the start of the song and 1 at the end.
    let onSeek: (Double) -> Void

    private var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, clock.time / duration))
    }

    var body: some View {
        VStack(spacing: 8) {
            WaveformScrubber(samples: samples, progress: progress, onSeek: onSeek)
                .frame(height: height)
                .accessibilityElement()
                .accessibilityLabel("Song position")
                .accessibilityValue("\(TimeFormat.clock(clock.time)) of \(TimeFormat.clock(duration))")
            HStack {
                Text(TimeFormat.clock(clock.time))
                Spacer()
                Text("-" + TimeFormat.clock(max(0, duration - clock.time)))
            }
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// A progress bar with what is happening under it, and an optional button (such as Stop).
struct ProgressRow<Accessory: View>: View {
    let title: String
    let value: Double
    let status: String
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Int(min(max(value, 0), 1) * 100))%")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Theme.accent)
                accessory()
            }
            ProgressView(value: min(max(value, 0), 1))
                .tint(Theme.accent)
            if !status.isEmpty {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
            }
        }
    }
}

extension ProgressRow where Accessory == EmptyView {
    init(title: String, value: Double, status: String) {
        self.title = title
        self.value = value
        self.status = status
        self.accessory = { EmptyView() }
    }
}

/// One instrument in the mixer: level, mute and solo.
struct StemTile: View {
    let stem: InstrumentStem
    let title: String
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
                Text(title)
                    .font(.rounded(.subheadline, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }

            Slider(value: $volume, in: 0...1)
                .tint(stem.color)
                .disabled(isMuted)
                .accessibilityLabel("\(title) volume")

            HStack(spacing: 6) {
                toggle("M", active: isMuted, color: Color(red: 1.0, green: 0.35, blue: 0.35),
                       label: isMuted ? "Unmute \(title)" : "Mute \(title)", action: onMute)
                toggle("S", active: isSoloed, color: Color(red: 1.0, green: 0.80, blue: 0.25),
                       label: isSoloed ? "Stop soloing \(title)" : "Solo \(title)", action: onSolo)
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
                .frame(width: 32, height: 26)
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

    /// Shown until the real waveform is ready.
    private static let placeholder = [Float](repeating: 0.12, count: 80)

    var body: some View {
        GeometryReader { geometry in
            let shown = dragFraction ?? progress
            let bars = samples.isEmpty ? Self.placeholder : samples
            ZStack(alignment: .leading) {
                WaveformShape(samples: bars)
                    .fill(Color.white.opacity(0.16))
                // The played part: the same shape in colour, cut off at the playhead. Only the cut
                // moves, so the shape itself isn't drawn again.
                WaveformShape(samples: bars)
                    .fill(Theme.accentGradientHorizontal)
                    .frame(width: geometry.size.width)
                    .frame(width: max(0, geometry.size.width * shown), alignment: .leading)
                    .clipped()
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
