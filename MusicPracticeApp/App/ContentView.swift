import SwiftUI
import UniformTypeIdentifiers

/// What the shared Files picker is importing.
private enum ImportRequest: Equatable {
    case song
    case stem(InstrumentStem)
}

/// The objects that live as long as the app. `ContentView` keeps them here without observing them:
/// each screen observes what it shows, so a playing song or a model reporting its progress doesn't
/// rebuild all the tabs.
@MainActor
private final class AppServices: ObservableObject {
    let library = AudioLibrary()
    let separator = DemucsSeparationService()
    let sixStemSeparator = HTDemucsSixStemService()
    let transcriber = GuitarTranscriber()
    let guitarSplitter = GuitarPartSplitService()
    let learning = LearningStore()
}

struct ContentView: View {
    @StateObject private var services = AppServices()
    @State private var selectedTab = ContentView.startingTab()
    @AppStorage("appearanceTheme") private var appearanceTheme = AppearanceTheme.original.rawValue
    @State private var showingImporter = false
    /// What the open Files picker is importing. Kept apart from `showingImporter` and never
    /// cleared on dismissal: SwiftUI sets `isPresented` back to false *before* it calls
    /// `onCompletion`, so anything reset on dismissal is already gone when the file arrives.
    @State private var pendingImport: ImportRequest = .song
    @State private var showingSettings = false
    @State private var showingDiscover = false
    @State private var errorMessage: String?

    private var library: AudioLibrary { services.library }

    var body: some View {
        // The tabs are rebuilt when the theme changes; the sheets live outside them so a theme
        // change doesn't close Settings.
        ZStack {
            TabView(selection: $selectedTab) {
                LearnView(library: library, store: services.learning)
                    .tabItem { Label("Learn", systemImage: "graduationcap.fill") }
                    .tag(DemoContent.Tab.learn.rawValue)

                LibraryView(
                    library: library,
                    onImport: { requestImport(.song) },
                    onDiscover: { showingDiscover = true },
                    onSettings: { showingSettings = true },
                    onOpen: open,
                    onContinue: { selectedTab = DemoContent.Tab.practice.rawValue }
                )
                .tabItem { Label("Library", systemImage: "music.note.list") }
                .tag(DemoContent.Tab.library.rawValue)

                PracticeView(
                    library: library,
                    separator: services.separator,
                    sixStemSeparator: services.sixStemSeparator,
                    transcriber: services.transcriber,
                    guitarSplitter: services.guitarSplitter,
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

                MetronomeView()
                    .tabItem { Label("Metronome", systemImage: "metronome.fill") }
                    .tag(DemoContent.Tab.metronome.rawValue)
            }
            .tint(Theme.accent)
            .id(appearanceTheme)
        }
        .background(ScreenAwakeKeeper(services: services))
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showingDiscover) {
            SpotifyView(library: library)
                .tint(Theme.accent)
        }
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { DemoContent.turnSidewaysIfRequested() }
            if DemoContent.flag("screenshotSettings") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showingSettings = true }
            }
            if DemoContent.flag("screenshotDiscover") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showingDiscover = true }
            }
        }
        .onChange(of: selectedTab) { tab in
            if !DemoContent.isActive { UserDefaults.standard.set(tab, forKey: "lastTab") }
        }
    }

    /// The tab the user had open last time; new users start with the course.
    private static func startingTab() -> Int {
        if DemoContent.isActive { return DemoContent.initialTab.rawValue }
        if let saved = UserDefaults.standard.object(forKey: "lastTab") as? Int, DemoContent.Tab(rawValue: saved) != nil {
            return saved
        }
        return DemoContent.Tab.learn.rawValue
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

/// Keeps the screen on while a song plays or a model is working, and always when the user turned on
/// "Keep screen awake". Invisible; it watches the services so that `ContentView` doesn't have to.
private struct ScreenAwakeKeeper: View {
    @ObservedObject private var library: AudioLibrary
    @ObservedObject private var separator: DemucsSeparationService
    @ObservedObject private var sixStemSeparator: HTDemucsSixStemService
    @ObservedObject private var transcriber: GuitarTranscriber
    @ObservedObject private var guitarSplitter: GuitarPartSplitService
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false

    init(services: AppServices) {
        library = services.library
        separator = services.separator
        sixStemSeparator = services.sixStemSeparator
        transcriber = services.transcriber
        guitarSplitter = services.guitarSplitter
    }

    private var reasons: [Bool] {
        [keepScreenAwake, library.isAnythingPlaying, separator.isBusy, sixStemSeparator.isBusy,
         transcriber.isBusy, guitarSplitter.isBusy]
    }

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onAppear { apply(reasons) }
            // Every change, not just the first or last reason: the models let the screen sleep when
            // they finish, whatever else is going on.
            .onChange(of: reasons) { apply($0) }
    }

    private func apply(_ reasons: [Bool]) {
        UIApplication.shared.isIdleTimerDisabled = reasons.contains(true)
    }
}

/// App-wide preferences, opened from the gear on the Library screen.
private struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false
    @AppStorage("appearanceTheme") private var appearanceTheme = AppearanceTheme.original.rawValue

    private var version: String? {
        let info = Bundle.main.infoDictionary
        guard let short = info?["CFBundleShortVersionString"] as? String, !short.isEmpty,
              !short.contains("$") else { return nil }
        return short
    }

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
                } header: {
                    Text("Appearance")
                }

                Section {
                    Toggle(isOn: $keepScreenAwake) {
                        Label("Keep screen awake", systemImage: "sun.max")
                    }
                } header: {
                    Text("Practice")
                } footer: {
                    Text("The screen always stays on while a song plays. Turn this on to keep it on while you read the tab with the song paused, too.")
                }

                Section {
                    LabeledContent("Version", value: version ?? "Development build")
                } header: {
                    Text("About")
                } footer: {
                    Text("Songs are split and transcribed privately on this iPhone. Notes found with Spotify's Basic Pitch, beats with Beat This! (JKU Linz) and chords with ChordMini; scores drawn with alphaTab and the Bravura font.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
    }
}
