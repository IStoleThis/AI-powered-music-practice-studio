import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var library = AudioLibrary()
    @StateObject private var separator = DemucsSeparationService()
    @State private var showingImporter = false
    @State private var showingYouTubeSheet = false
    @State private var youtubeSearchText = ""
    @State private var youtubeURLText = ""
    @State private var youtubePreview: YouTubeSongLink?
    @State private var isLoadingYouTubePreview = false
    @Environment(\.openURL) private var openURL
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
        .sheet(isPresented: $showingYouTubeSheet) { youtubeImportSheet }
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
                if library.songs.isEmpty && library.youtubeSongs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 42))
                            .foregroundStyle(.secondary)
                        Text("Your music library is empty").font(.headline)
                        Text("Import an audio file or save a YouTube video to your library.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button { showingImporter = true } label: {
                            Label("Import audio file", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.borderedProminent)
                        Button { showingYouTubeSheet = true } label: {
                            Label("Add from YouTube", systemImage: "play.rectangle")
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else {
                    List {
                        if !library.songs.isEmpty {
                            Section("Practice projects") {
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
                        if !library.youtubeSongs.isEmpty {
                            Section("YouTube picks · links only") {
                                ForEach(library.youtubeSongs) { item in
                                    HStack(spacing: 10) {
                                        Image(systemName: "play.rectangle.fill")
                                            .font(.title2).foregroundStyle(.red)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.title).foregroundStyle(.primary).lineLimit(2)
                                            Text(item.channelName).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button {
                                            if let url = URL(string: item.videoURL) { openURL(url) }
                                        } label: {
                                            Image(systemName: "arrow.up.right.square")
                                        }
                                        .buttonStyle(.borderless)
                                        .accessibilityLabel("Open video in YouTube")
                                    }
                                    .swipeActions {
                                        Button(role: .destructive) { library.removeYouTubeSong(item) } label: {
                                            Label("Remove", systemImage: "trash")
                                        }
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
                    Menu {
                        Button { showingImporter = true } label: {
                            Label("Import audio file", systemImage: "doc.badge.plus")
                        }
                        Button { showingYouTubeSheet = true } label: {
                            Label("Add from YouTube", systemImage: "play.rectangle")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add song")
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


    private var youtubeImportSheet: some View {
        NavigationStack {
            Form {
                Section("Find a song") {
                    TextField("Song or artist", text: $youtubeSearchText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        var components = URLComponents(string: "https://www.youtube.com/results")
                        components?.queryItems = [URLQueryItem(name: "search_query", value: youtubeSearchText)]
                        if let url = components?.url { openURL(url) }
                    } label: {
                        Label("Search YouTube", systemImage: "magnifyingglass")
                    }
                    .disabled(youtubeSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Text("Search opens YouTube. Copy a video's share link and paste it below to save it here.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Save a video") {
                    TextField("Paste YouTube video link", text: $youtubeURLText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button {
                        Task { await previewYouTubeLink() }
                    } label: {
                        HStack {
                            if isLoadingYouTubePreview { ProgressView() }
                            Label("Preview video", systemImage: "link")
                        }
                    }
                    .disabled(isLoadingYouTubePreview || youtubeURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let preview = youtubePreview {
                    Section("Ready to save") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(preview.title).font(.headline)
                            Text(preview.channelName).font(.subheadline).foregroundStyle(.secondary)
                            Text("This saves a YouTube link, not the audio file.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button {
                            library.addYouTubeSong(preview)
                            showingYouTubeSheet = false
                            youtubeSearchText = ""
                            youtubeURLText = ""
                            youtubePreview = nil
                        } label: {
                            Label("Add to my library", systemImage: "plus.circle.fill")
                        }
                    }
                }
                Section {
                    Text("YouTube videos can be saved and opened from your library. To practice, import an audio file you own or are authorized to use. The app does not download or extract audio from YouTube.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Add from YouTube")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        showingYouTubeSheet = false
                        youtubePreview = nil
                    }
                }
            }
        }
    }

    private func previewYouTubeLink() async {
        let raw = youtubeURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let inputURL = URL(string: raw),
              let host = inputURL.host?.lowercased(),
              ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be", "www.youtu.be"].contains(host),
              let videoID = youtubeVideoID(from: inputURL) else {
            importError = "Enter a valid YouTube video link, such as https://youtu.be/VIDEO_ID."
            return
        }
        var requestComponents = URLComponents(string: "https://www.youtube.com/oembed")
        requestComponents?.queryItems = [
            URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(videoID)"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let requestURL = requestComponents?.url else { return }
        isLoadingYouTubePreview = true
        defer { isLoadingYouTubePreview = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: requestURL)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw NSError(domain: "YouTubeImport", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "YouTube couldn't provide details for that video. Check the link and try another public video."
                ])
            }
            let metadata = try JSONDecoder().decode(YouTubeOEmbedResponse.self, from: data)
            youtubePreview = YouTubeSongLink(
                videoID: videoID,
                title: metadata.title,
                channelName: metadata.author_name,
                videoURL: "https://www.youtube.com/watch?v=\(videoID)",
                thumbnailURL: metadata.thumbnail_url
            )
        } catch {
            importError = error.localizedDescription
        }
    }

    private func youtubeVideoID(from url: URL) -> String? {
        let host = url.host?.lowercased() ?? ""
        if host.contains("youtu.be") {
            let value = url.pathComponents.dropFirst().first
            return value?.isEmpty == false ? value : nil
        }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let value = components.queryItems?.first(where: { $0.name == "v" })?.value,
           !value.isEmpty {
            return value
        }
        let parts = url.pathComponents
        if let marker = parts.firstIndex(where: { ["shorts", "embed", "live"].contains($0) }),
           parts.indices.contains(marker + 1) {
            return parts[marker + 1]
        }
        return nil
    }

    private struct YouTubeOEmbedResponse: Decodable {
        let title: String
        let author_name: String
        let thumbnail_url: String?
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
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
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
