import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var library = AudioLibrary()
    @StateObject private var separator = DemucsSeparationService()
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
        }
        .tint(Color(red: 1.0, green: 0.48, blue: 0.18))
        .background(Color(red: 0.035, green: 0.045, blue: 0.065))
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
                    VStack(spacing: 16) {
                        ZStack {
                            Circle().fill(.orange.opacity(0.14)).frame(width: 104, height: 104)
                            Image(systemName: "waveform").font(.system(size: 42, weight: .medium)).foregroundStyle(.orange)
                        }
                        Text("Your next practice session starts here")
                            .font(.title3.bold()).multilineTextAlignment(.center)
                        Text("Import a song you own to separate instruments, slow it down, and learn it one part at a time.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button { showingImporter = true } label: {
                            Label("Import a song", systemImage: "plus")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
                        }
                        .buttonStyle(.borderedProminent).tint(.orange)
                        .padding(.top, 4)
                    }
                    .padding(28).frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Color(red: 0.035, green: 0.045, blue: 0.065))
            .navigationTitle("Your Library")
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
                VStack(spacing: 16) {
                    VStack(spacing: 10) {
                        HStack {
                            Text("NOW PRACTICING").font(.caption.weight(.bold)).tracking(1.6).foregroundStyle(.orange)
                            Spacer()
                            Image(systemName: "waveform.path").foregroundStyle(.orange.opacity(0.8))
                        }
                        Text(library.currentSong?.title ?? "Choose your next song")
                            .font(.system(size: 27, weight: .bold, design: .rounded)).multilineTextAlignment(.leading)
                            .lineLimit(2).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
                        Text(library.currentSong == nil ? "Your practice space, ready when you are." : "Take it slow. Break it down. Make it yours.")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.65)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(20)
                    .background(LinearGradient(colors: [Color(red: 0.25, green: 0.13, blue: 0.10), Color(red: 0.10, green: 0.10, blue: 0.14)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 24))
                    .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.08), lineWidth: 1))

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
                    .padding().background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 20))

                    stemMixerCard
                    metronomeCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(Color(red: 0.035, green: 0.045, blue: 0.065))
            .scrollIndicators(.hidden)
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
            .disabled(library.currentSong == nil || separator.isBusy)

            if separator.isBusy {
                ProgressView(value: separator.progress)
                Text(separator.status).font(.caption).foregroundStyle(.secondary)
            } else if separator.progress >= 1 {
                Text(separator.status).font(.caption).foregroundStyle(.secondary)
            }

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
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.07), lineWidth: 1))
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
        .padding(18).background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 20)).overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.07), lineWidth: 1))
    }

    private func timeString(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let seconds = max(0, Int(time))
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }
}
