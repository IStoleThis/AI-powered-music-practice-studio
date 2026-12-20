import SwiftUI
import UniformTypeIdentifiers

/// What the shared Files picker is importing.
private enum ImportRequest: Equatable {
    case song
    case stem(InstrumentStem)
}

struct ContentView: View {
    @StateObject private var library = AudioLibrary()
    @StateObject private var separator = DemucsSeparationService()
    @StateObject private var sixStemSeparator = HTDemucsSixStemService()
    @StateObject private var transcriber = GuitarTranscriber()
    @State private var selectedTab = DemoContent.initialTab.rawValue
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false
    @AppStorage("appearanceTheme") private var appearanceTheme = AppearanceTheme.original.rawValue
    @State private var showingImporter = false
    /// What the open Files picker is importing. Kept apart from `showingImporter` and never
    /// cleared on dismissal: SwiftUI sets `isPresented` back to false *before* it calls
    /// `onCompletion`, so anything reset on dismissal is already gone when the file arrives.
    @State private var pendingImport: ImportRequest = .song
    @State private var errorMessage: String?

    var body: some View {
        TabView(selection: $selectedTab) {
            LibraryDiscoverView(
                library: library,
                onImport: { requestImport(.song) },
                onOpen: open,
                onContinue: { selectedTab = DemoContent.Tab.practice.rawValue }
            )
            .tabItem { Label("Library", systemImage: "music.note.list") }
            .tag(DemoContent.Tab.library.rawValue)

            PracticeView(
                library: library,
                separator: separator,
                sixStemSeparator: sixStemSeparator,
                transcriber: transcriber,
                selectedTab: $selectedTab,
                errorMessage: $errorMessage,
                onImport: { requestImport(.song) },
                onImportStem: { requestImport(.stem($0)) }
            )
            .tabItem { Label("Practice", systemImage: "play.circle.fill") }
            .tag(DemoContent.Tab.practice.rawValue)

            GuitarFretboardView()
                .tabItem { Label("Fretboard", image: "TabFretboard") }
                .tag(DemoContent.Tab.guitar.rawValue)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(DemoContent.Tab.settings.rawValue)
        }
        .tint(Theme.accent)
        .id(appearanceTheme)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = keepScreenAwake }
        .onChange(of: keepScreenAwake) { value in UIApplication.shared.isIdleTimerDisabled = value }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.audio, .mp3, .wav, .mpeg4Audio, .aiff],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result, for: pendingImport)
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            if DemoContent.isActive, !DemoContent.showsEmptyLibrary, let first = library.songs.first {
                try? library.load(first)
                library.seek(to: library.duration * 0.36)
            }
            if DemoContent.isActive, !DemoContent.marksReadyLater {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { DemoContent.markReady() }
            }
        }
    }

    private func open(_ song: SongProject) {
        do {
            try library.load(song)
            withAnimation { selectedTab = DemoContent.Tab.practice.rawValue }
        } catch {
            errorMessage = "Unable to open “\(song.title)”: \(error.localizedDescription)"
        }
    }

    private func requestImport(_ request: ImportRequest) {
        pendingImport = request
        showingImporter = true
    }

    private func handleImport(_ result: Result<[URL], Error>, for request: ImportRequest) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                switch request {
                case .song:
                    try library.importAudio(from: url)
                    Haptics.success()
                    selectedTab = DemoContent.Tab.practice.rawValue
                case .stem(let instrument):
                    try library.importStem(from: url, instrument: instrument)
                    Haptics.success()
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }
}


/// Combines the local song library and Spotify discovery into one destination.
private struct LibraryDiscoverView: View {
    @ObservedObject var library: AudioLibrary
    let onImport: () -> Void
    let onOpen: (SongProject) -> Void
    let onContinue: () -> Void
    @State private var section = "Library"

    var body: some View {
        VStack(spacing: 0) {
            Picker("Library section", selection: $section) {
                Text("Library").tag("Library")
                Text("Discover").tag("Discover")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            if section == "Library" {
                LibraryView(library: library, onImport: onImport, onOpen: onOpen, onContinue: onContinue)
            } else {
                SpotifyView(library: library)
            }
        }
        .background(AppBackground())
    }
}

/// App-wide preferences.
private struct SettingsView: View {
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false
    @AppStorage("appearanceTheme") private var appearanceTheme = AppearanceTheme.original.rawValue

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(selection: $appearanceTheme) {
                        ForEach(AppearanceTheme.allCases) { theme in
                            Text(theme.rawValue).tag(theme.rawValue)
                        }
                    } label: {
                        Label("Theme", systemImage: "paintpalette")
                    }

                    Text("Choose a color theme for the app. Your selection is saved automatically.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                } header: {
                    Text("Appearance")
                }

                Section {
                    Toggle(isOn: $keepScreenAwake) {
                        Label("Keep screen awake", systemImage: "sun.max")
                    }
                    Text("Prevents your iPhone from auto-locking while you practice.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                } header: {
                    Text("Practice")
                }

                Section {
                    LabeledContent("Audio processing", value: "On-device")
                    LabeledContent("Primary instrument", value: "Guitar")
                } header: {
                    Text("App preferences")
                } footer: {
                    Text("Music Practice Studio keeps practice processing on your device whenever supported.")
                }

                Section("About") {
                    LabeledContent("App", value: "Music Practice Studio")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Settings")
        }
    }
}
