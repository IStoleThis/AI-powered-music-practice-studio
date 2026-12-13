import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var library = AudioLibrary()
    @StateObject private var separator = DemucsSeparationService()
    @StateObject private var sixStemSeparator = HTDemucsSixStemService()
    @State private var showingImporter = false
    @State private var showingStemImporter = false
    @State private var selectedStemInstrument: InstrumentStem = .guitar
    @State private var importError: String?
    @State private var bpm = 80
    @State private var metronomeRunning = false
    @State private var selectedTab = 0
    @State private var metronome = MetronomeEngine()

    var body: some View {
        TabView(selection: $selectedTab) {
            libraryScreen
                .tabItem { Label("Library", systemImage: "music.note.list") }
                .tag(0)
            practiceScreen
                .tabItem { Label("Practice", systemImage: "play.circle") }
                .tag(1)
            GuitarFretboardView()
                .tabItem { Label("Guitar", systemImage: "guitars") }
                .tag(2)
            SpotifyView()
                .tabItem { Label("Spotify", systemImage: "music.note") }
                .tag(3)
        }
        .tint(.orange)
        .onChange(of: bpm) { newValue in metronome.bpm = newValue }
        .onDisappear { metronome.stop() }
        .alert("Import failed", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "The selected audio file could not be imported.")
        }
    }

    private var libraryScreen: some View {
        NavigationStack {
            Group {
                if library.songs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 42))
                            .foregroundStyle(.secondary)
                        Text("Your music library is empty").font(.headline)
                        Text("Import an audio file to start a practice project.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else {
                    List {
                        ForEach(library.songs) { song in
                            Button {
                                do {
                                    try library.load(song)
                                    selectedTab = 1
                                } catch {
                                    importError = "Unable to open song: " + error.localizedDescription
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "waveform").font(.title2).foregroundStyle(.orange)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(song.title).foregroundStyle(.primary)
                                        Text("\(song.stems.count) imported stems · \(song.importedAt, style: .date)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("My Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingImporter = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Import audio")
                }
            }
            .fileImporter(isPresented: $showingImporter,
                          allowedContentTypes: [.audio, .mp3, .wav, .mpeg4Audio],
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    do {
                        try library.importAudio(from: url)
                        selectedTab = 1
                    } catch { importError = error.localizedDescription }
                case .failure(let error): importError = error.localizedDescription
                }
            }
        }
    }

    private var practiceScreen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 6) {
                        Image(systemName: "waveform").font(.system(size: 34)).foregroundStyle(.orange)
                        Text(library.currentSong?.title ?? "Choose a song")
                            .font(.title3.bold()).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                        Text("Guitar practice studio").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 8)

                    VStack(spacing: 8) {
                        Slider(value: Binding(get: { library.currentTime }, set: { library.seek(to: $0) }),
                               in: 0...max(library.duration, 1))
                        HStack {
                            Text(timeString(library.currentTime))
                            Spacer()
                            Text(timeString(library.duration))
                        }
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }

                    HStack(spacing: 28) {
                        Button { library.stop() } label: { Image(systemName: "stop.fill").font(.title2) }
                        Button { library.playPause() } label: {
                            Image(systemName: library.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 54))
                        }
                        .disabled(library.currentSong == nil)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Original playback speed").font(.headline)
                            Spacer()
                            Text("\(library.playbackRate, specifier: "%.2f")×")
                                .monospacedDigit().foregroundStyle(.orange)
                        }
                        Slider(value: Binding(get: { Double(library.playbackRate) },
                                              set: { library.playbackRate = Float($0) }),
                               in: 0.5...1.5, step: 0.05)
                    }
                    .padding().background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

                    stemMixerCard
                    metronomeCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Practice")
            .navigationBarTitleDisplayMode(.inline)
            .fileImporter(isPresented: $showingStemImporter,
                          allowedContentTypes: [.audio, .wav, .mp3, .mpeg4Audio],
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    do { try library.importStem(from: url, instrument: selectedStemInstrument) }
                    catch { importError = error.localizedDescription }
                case .failure(let error): importError = error.localizedDescription
                }
            }
        }
    }

    private var stemMixerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Instrument stems", systemImage: "slider.horizontal.3").font(.headline)
                Spacer()
                Button { showingStemImporter = true } label: {
                    Label("Add stem", systemImage: "plus").font(.subheadline)
                }
                .disabled(library.currentSong == nil)
            }
            Picker("Instrument", selection: $selectedStemInstrument) {
                ForEach(InstrumentStem.allCases) { stem in
                    Text(stem.title).tag(stem)
                }
            }
            .pickerStyle(.menu)

            Button {
                Task {
                    do { try await library.separateCurrentSong(using: separator) }
                    catch { importError = error.localizedDescription }
                }
            } label: {
                Label(separator.isBusy ? separator.status : "Separate song on this iPhone",
                      systemImage: separator.isBusy ? "waveform" : "sparkles")
            }
            .buttonStyle(.borderedProminent)
            // Both separators need a lot of memory; never run them at the same time.
            .disabled(library.currentSong == nil || separator.isBusy || sixStemSeparator.isBusy)

            if separator.isBusy {
                ProgressView(value: separator.progress)
                Text(separator.status).font(.caption).foregroundStyle(.secondary)
            } else if separator.progress >= 1 {
                Text(separator.status).font(.caption).foregroundStyle(.secondary)
            }

            sixStemSection

            if library.availableStems.isEmpty {
                Text("No stems yet. Run on-device separation or import individual audio tracks. The standard model produces vocals, drums, bass, and other instruments; it does not claim a separate guitar track.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                ForEach(library.availableStems) { stem in
                    VStack(spacing: 8) {
                        HStack {
                            Text(stem.title).font(.subheadline.weight(.semibold))
                            Spacer()
                            Button {
                                library.setStemMuted(!library.isStemMuted(stem), for: stem)
                            } label: {
                                Image(systemName: library.isStemMuted(stem) ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            }
                            .accessibilityLabel(library.isStemMuted(stem) ? "Unmute \(stem.title)" : "Mute \(stem.title)")
                        }
                        Slider(value: Binding(get: { Double(library.stemVolume(for: stem)) },
                                              set: { library.setStemVolume(Float($0), for: stem) }),
                               in: 0...1)
                        .disabled(library.isStemMuted(stem))
                    }
                }
                HStack {
                    Button {
                        library.toggleStemMixPlayback()
                    } label: {
                        Label(library.isStemMixPlaying ? "Pause stems" : "Play stem mix",
                              systemImage: library.isStemMixPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(library.availableStems.isEmpty)
                    Text("\(library.availableStems.count) track(s) loaded")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private var sixStemSection: some View {
        if let report = sixStemSeparator.interruptedRunReport {
            VStack(alignment: .leading, spacing: 6) {
                Label("The last guitar extraction didn't finish", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Text(report).font(.caption).foregroundStyle(.secondary)
                HStack {
                    ShareLink(item: HTDemucsSixStemService.runLogURL) {
                        Label("Share run log", systemImage: "square.and.arrow.up")
                    }
                    Spacer()
                    Button("Dismiss") { sixStemSeparator.dismissInterruptedRunReport() }
                }
                .font(.caption)
            }
            .padding(10)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }

        Button {
            Task {
                do { try await library.separateCurrentSong(using: sixStemSeparator) }
                catch is CancellationError { /* The user pressed Stop or left the app. */ }
                catch { importError = error.localizedDescription }
            }
        } label: {
            Label(sixStemSeparator.isBusy ? sixStemSeparator.status : "Experiment: isolate guitar (6-stem AI)",
                  systemImage: "guitars.fill")
        }
        .buttonStyle(.bordered)
        .disabled(library.currentSong == nil || sixStemSeparator.isBusy || separator.isBusy)

        if sixStemSeparator.isBusy {
            ProgressView(value: sixStemSeparator.progress)
            HStack(alignment: .firstTextBaseline) {
                Text(sixStemSeparator.status).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Stop", role: .destructive) { sixStemSeparator.cancel() }
                    .font(.caption.weight(.semibold))
            }
            Text("Keep Music Practice open until it finishes. The screen stays on while it works.")
                .font(.caption2).foregroundStyle(.secondary)
        } else if sixStemSeparator.progress >= 1 || sixStemSeparator.status.hasPrefix("Six-stem run") {
            Text(sixStemSeparator.status).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var metronomeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Metronome", systemImage: "metronome.fill").font(.headline)
                Spacer()
                Button(metronomeRunning ? "Stop" : "Start") {
                    if metronomeRunning { metronome.stop() }
                    else { metronome.bpm = bpm; metronome.start() }
                    metronomeRunning.toggle()
                }
                .buttonStyle(.borderedProminent)
            }
            HStack {
                Button { bpm = max(30, bpm - 1) } label: { Image(systemName: "minus.circle") }
                Spacer()
                Text("\(bpm) BPM").font(.title2.bold().monospacedDigit())
                Spacer()
                Button { bpm = min(240, bpm + 1) } label: { Image(systemName: "plus.circle") }
            }
            Slider(value: Binding(get: { Double(bpm) }, set: { bpm = Int($0) }), in: 30...240, step: 1)
        }
        .padding().background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    private func timeString(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let seconds = max(0, Int(time))
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }
}
