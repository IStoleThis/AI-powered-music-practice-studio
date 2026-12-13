import AVFoundation
import Foundation
import SwiftUI


/// A saved YouTube reference. It stores a link and public metadata only; it is not an audio file.
struct YouTubeSongLink: Identifiable, Codable, Equatable {
    let id: UUID
    var videoID: String
    var title: String
    var channelName: String
    var videoURL: String
    var thumbnailURL: String?
    var savedAt: Date

    init(id: UUID = UUID(), videoID: String, title: String, channelName: String,
         videoURL: String, thumbnailURL: String? = nil, savedAt: Date = .now) {
        self.id = id
        self.videoID = videoID
        self.title = title
        self.channelName = channelName
        self.videoURL = videoURL
        self.thumbnailURL = thumbnailURL
        self.savedAt = savedAt
    }
}

@MainActor
final class AudioLibrary: ObservableObject {
    @Published private(set) var songs: [SongProject] = []
    @Published private(set) var youtubeSongs: [YouTubeSongLink] = []
    @Published private(set) var currentSong: SongProject?
    @Published private(set) var isPlaying = false
    @Published private(set) var isStemMixPlaying = false
    @Published private(set) var availableStems: [InstrumentStem] = []
    @Published private(set) var mutedStems: Set<InstrumentStem> = []
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var currentTime: TimeInterval = 0
    @Published var playbackRate: Float = 1.0 {
        didSet { player?.rate = playbackRate }
    }

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private let stemEngine = StemPlaybackEngine()

    private var songsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Songs", isDirectory: true)
    }

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        try? FileManager.default.createDirectory(at: songsDirectory, withIntermediateDirectories: true)
        loadLibrary()
        loadYouTubeLibrary()
    }

    /// Copies the picker URL into app-owned storage before the picker permission expires.
    /// The copy is validated as playable audio before a project is added to the library.
    func importAudio(from sourceURL: URL) throws {
        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer { if hasAccess { sourceURL.stopAccessingSecurityScopedResource() } }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            throw ImportError.notAFile
        }

        let destination = uniqueDestination(for: sourceURL.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: sourceURL, to: destination)
            let validationPlayer = try AVAudioPlayer(contentsOf: destination)
            guard validationPlayer.duration.isFinite, validationPlayer.duration > 0 else {
                throw ImportError.invalidAudio
            }
            let project = SongProject(
                title: sourceURL.deletingPathExtension().lastPathComponent,
                fileName: destination.lastPathComponent
            )
            songs.insert(project, at: 0)
            saveLibrary()
            try load(project)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            songs.removeAll { $0.fileName == destination.lastPathComponent }
            saveLibrary()
            throw error
        }
    }


    /// Saves a YouTube video reference for discovery. Audio must be imported separately
    /// from a file the user is authorized to use.
    func addYouTubeSong(_ link: YouTubeSongLink) {
        youtubeSongs.removeAll { $0.videoID == link.videoID }
        youtubeSongs.insert(link, at: 0)
        saveYouTubeLibrary()
    }

    func removeYouTubeSong(_ link: YouTubeSongLink) {
        youtubeSongs.removeAll { $0.id == link.id }
        saveYouTubeLibrary()
    }

    private var youtubeLibraryURL: URL {
        songsDirectory.appendingPathComponent("youtube-library.json")
    }

    private func loadYouTubeLibrary() {
        guard let data = try? Data(contentsOf: youtubeLibraryURL),
              let decoded = try? JSONDecoder().decode([YouTubeSongLink].self, from: data) else { return }
        youtubeSongs = decoded
    }

    private func saveYouTubeLibrary() {
        guard let data = try? JSONEncoder().encode(youtubeSongs) else { return }
        try? data.write(to: youtubeLibraryURL, options: .atomic)
    }

    private enum ImportError: LocalizedError {
        case notAFile
        case invalidAudio

        var errorDescription: String? {
            switch self {
            case .notAFile: return "The selected item isn't a regular audio file. Choose an MP3, WAV, M4A, or another supported audio file."
            case .invalidAudio: return "The selected file doesn't contain playable audio, or it is still downloading. Download it in Files and try again."
            }
        }
    }

    /// Runs on-device HTDemucs and attaches only the stems returned by the model.
    func separateCurrentSong(using service: DemucsSeparationService) async throws {
        guard var project = currentSong else {
            throw NSError(domain: "MusicPractice", code: 2, userInfo: [NSLocalizedDescriptionKey: "Choose a song before separating it."])
        }
        let sourceURL = songsDirectory.appendingPathComponent(project.fileName)
        let generated = try await service.separate(
            audioURL: sourceURL,
            projectID: project.id,
            outputDirectory: songsDirectory
        )
        for asset in generated {
            if let previous = project.stems.first(where: { $0.instrument == asset.instrument }) {
                try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(previous.fileName))
                project.stems.removeAll { $0.instrument == asset.instrument }
            }
            project.stems.append(asset)
        }
        update(project)
        try loadStemFiles(for: project)
    }

    /// Imports a user-supplied stem and copies it into the app's private song folder.
    func importStem(from sourceURL: URL, instrument: InstrumentStem) throws {
        guard var project = currentSong else {
            throw NSError(domain: "MusicPractice", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose a song before adding a stem."])
        }
        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer { if hasAccess { sourceURL.stopAccessingSecurityScopedResource() } }

        let destination = uniqueDestination(for: "\(project.id.uuidString)-\(instrument.rawValue)-\(sourceURL.lastPathComponent)")
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        do {
            _ = try AVAudioFile(forReading: destination)
            if let previous = project.stems.first(where: { $0.instrument == instrument }) {
                try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(previous.fileName))
                project.stems.removeAll { $0.instrument == instrument }
            }
            project.stems.append(StemAsset(instrument: instrument, fileName: destination.lastPathComponent))
            update(project)
            try loadStemFiles(for: project)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    func load(_ song: SongProject) throws {
        let refreshed = songs.first(where: { $0.id == song.id }) ?? song
        let url = songsDirectory.appendingPathComponent(refreshed.fileName)
        let newPlayer = try AVAudioPlayer(contentsOf: url)
        guard newPlayer.duration.isFinite, newPlayer.duration > 0 else {
            throw ImportError.invalidAudio
        }
        newPlayer.enableRate = true
        guard newPlayer.prepareToPlay() else {
            throw ImportError.invalidAudio
        }

        stop()
        player = newPlayer
        currentSong = refreshed
        duration = newPlayer.duration
        currentTime = 0
        do {
            try loadStemFiles(for: refreshed)
        } catch {
            // A damaged optional stem must not prevent the original song from playing.
            availableStems = []
            mutedStems = []
        }
    }

    func playPause() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            progressTimer?.invalidate()
        } else {
            if isStemMixPlaying {
                stemEngine.pause()
                currentTime = stemEngine.currentTime
                isStemMixPlaying = false
            }
            player.currentTime = min(currentTime, player.duration)
            player.rate = playbackRate
            guard player.play() else { return }
            isPlaying = true
            startProgressTimer()
        }
    }

    func toggleStemMixPlayback() {
        guard !availableStems.isEmpty else { return }
        if isStemMixPlaying {
            stemEngine.pause()
            isStemMixPlaying = false
            currentTime = stemEngine.currentTime
            progressTimer?.invalidate()
        } else {
            if player?.isPlaying == true {
                currentTime = player?.currentTime ?? currentTime
                player?.pause()
                isPlaying = false
            }
            stemEngine.seek(to: currentTime)
            stemEngine.play()
            isStemMixPlaying = stemEngine.isPlaying
            if isStemMixPlaying { startProgressTimer() }
        }
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
        stemEngine.stop()
        isPlaying = false
        isStemMixPlaying = false
        currentTime = 0
        progressTimer?.invalidate()
    }

    func seek(to time: TimeInterval) {
        let activeDuration = isStemMixPlaying ? stemEngine.duration : (player?.duration ?? duration)
        let bounded = min(max(0, time), activeDuration)
        if isStemMixPlaying {
            stemEngine.seek(to: bounded)
        } else if let player {
            player.currentTime = bounded
        }
        currentTime = bounded
    }

    func setStemVolume(_ volume: Float, for instrument: InstrumentStem) {
        stemEngine.setVolume(volume, for: instrument)
    }

    func stemVolume(for instrument: InstrumentStem) -> Float {
        stemEngine.volume(for: instrument)
    }

    func setStemMuted(_ muted: Bool, for instrument: InstrumentStem) {
        stemEngine.setMuted(muted, for: instrument)
        if muted { mutedStems.insert(instrument) } else { mutedStems.remove(instrument) }
    }

    func isStemMuted(_ instrument: InstrumentStem) -> Bool {
        mutedStems.contains(instrument)
    }

    private func loadStemFiles(for project: SongProject) throws {
        let urls = project.stems.reduce(into: [InstrumentStem: URL]()) { result, stem in
            let url = songsDirectory.appendingPathComponent(stem.fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                result[stem.instrument] = url
            }
        }
        try stemEngine.load(stems: urls)
        availableStems = stemEngine.availableStems
        mutedStems = []
        for stem in availableStems { stemEngine.setVolume(1, for: stem) }
        if !availableStems.isEmpty { duration = max(duration, stemEngine.duration) }
    }

    private func update(_ project: SongProject) {
        if let index = songs.firstIndex(where: { $0.id == project.id }) {
            songs[index] = project
        }
        if currentSong?.id == project.id { currentSong = project }
        saveLibrary()
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isStemMixPlaying {
                    self.currentTime = self.stemEngine.currentTime
                    if self.currentTime >= self.stemEngine.duration {
                        self.stemEngine.stop()
                        self.isStemMixPlaying = false
                        self.progressTimer?.invalidate()
                    }
                } else if let player = self.player {
                    self.currentTime = player.currentTime
                    if !player.isPlaying {
                        self.isPlaying = false
                        self.progressTimer?.invalidate()
                    }
                }
            }
        }
    }

    private func uniqueDestination(for fileName: String) -> URL {
        let source = URL(fileURLWithPath: fileName)
        let base = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension
        var candidate = songsDirectory.appendingPathComponent(fileName)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let suffix = ext.isEmpty ? "" : ".\(ext)"
            candidate = songsDirectory.appendingPathComponent("\(base) \(index)\(suffix)")
            index += 1
        }
        return candidate
    }

    private var libraryURL: URL {
        songsDirectory.appendingPathComponent("library.json")
    }

    private func loadLibrary() {
        guard let data = try? Data(contentsOf: libraryURL),
              let decoded = try? JSONDecoder().decode([SongProject].self, from: data) else { return }
        songs = decoded.filter {
            FileManager.default.fileExists(atPath: songsDirectory.appendingPathComponent($0.fileName).path)
        }
    }

    private func saveLibrary() {
        guard let data = try? JSONEncoder().encode(songs) else { return }
        try? data.write(to: libraryURL, options: .atomic)
    }
}
