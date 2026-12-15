import AVFoundation
import Foundation
import SwiftUI

/// What the Practice screen plays.
enum PlaybackSource: String, CaseIterable, Identifiable {
    case fullSong, stems
    var id: String { rawValue }
    var title: String { self == .fullSong ? "Full song" : "Instrument mix" }
}

@MainActor
final class AudioLibrary: ObservableObject {
    @Published private(set) var songs: [SongProject] = []
    @Published private(set) var currentSong: SongProject?
    @Published private(set) var isPlaying = false
    @Published private(set) var isStemMixPlaying = false
    @Published private(set) var availableStems: [InstrumentStem] = []
    @Published private(set) var mutedStems: Set<InstrumentStem> = []
    @Published private(set) var stemVolumes: [InstrumentStem: Float] = [:]
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var currentTime: TimeInterval = 0
    /// The imported song or its separated tracks. Changing it while music plays carries on
    /// with the other one at the same position.
    @Published var source: PlaybackSource = .fullSong {
        didSet { if source != oldValue { handOver() } }
    }
    /// The live fretboard is playing the guitar track by itself, whatever `source` says.
    @Published private(set) var isGuitarOnly = false
    /// Notes, beat and key detected in the current song's guitar track, if any.
    @Published private(set) var guitarTranscription: GuitarTranscription?
    @Published var playbackRate: Float = 1.0 {
        didSet {
            player?.rate = playbackRate
            stemEngine.setRate(playbackRate)
        }
    }

    var isAnythingPlaying: Bool { isPlaying || isStemMixPlaying }

    /// Position in the song of the sound heard at this very moment, for views that follow the
    /// music note by note. `currentTime` is refreshed ten times a second, for labels and sliders.
    var playbackPosition: TimeInterval {
        if isStemMixPlaying { return stemEngine.position }
        if isPlaying, let player, player.isPlaying {
            return max(songStart, player.currentTime - outputLatency * Double(playbackRate))
        }
        return currentTime
    }

    /// File of the song currently loaded for practice.
    var currentSongURL: URL? {
        currentSong.map { songsDirectory.appendingPathComponent($0.fileName) }
    }

    private var player: AVAudioPlayer?
    /// Where the full song last started playing, and how long its sound takes to the listener.
    private var songStart: TimeInterval = 0
    private var outputLatency: TimeInterval = 0
    private var progressTimer: Timer?
    private let stemEngine = StemPlaybackEngine()

    var songsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Songs", isDirectory: true)
    }

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        try? FileManager.default.createDirectory(at: songsDirectory, withIntermediateDirectories: true)
        loadLibrary()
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
        let originalProject = project
        let sourceURL = songsDirectory.appendingPathComponent(project.fileName)
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw NSError(domain: "MusicPractice", code: 3, userInfo: [NSLocalizedDescriptionKey: "The original audio file is missing. Remove this project and import the song again."])
        }
        let generated = try await service.separate(
            audioURL: sourceURL,
            projectID: project.id,
            outputDirectory: songsDirectory
        )
        guard !generated.isEmpty else {
            throw NSError(domain: "MusicPractice", code: 4, userInfo: [NSLocalizedDescriptionKey: "The separation model did not return any audio tracks."])
        }
        let previousStems = project.stems
        for asset in generated {
            project.stems.removeAll { $0.instrument == asset.instrument }
            project.stems.append(asset)
        }

        // Load the newly written files before deleting replaced stems. This keeps
        // the previous working mix intact if a generated file cannot be opened.
        do {
            try loadStemFiles(for: project)
        } catch {
            try? loadStemFiles(for: originalProject)
            for asset in generated {
                try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(asset.fileName))
            }
            throw error
        }

        update(project)
        let replacedNames = Set(generated.map(\.instrument))
        for previous in previousStems where replacedNames.contains(previous.instrument) {
            try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(previous.fileName))
        }
    }

    /// Runs the isolated six-stem ONNX experiment and attaches only its dedicated guitar prediction.
    func separateCurrentSong(using service: HTDemucsSixStemService) async throws {
        guard var project = currentSong else {
            throw NSError(domain: "MusicPractice", code: 2, userInfo: [NSLocalizedDescriptionKey: "Choose a song before separating it."])
        }
        let originalProject = project
        let sourceURL = songsDirectory.appendingPathComponent(project.fileName)
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw NSError(domain: "MusicPractice", code: 3, userInfo: [NSLocalizedDescriptionKey: "The original audio file is missing. Remove this project and import the song again."])
        }
        let generated = try await service.separate(
            audioURL: sourceURL,
            projectID: project.id,
            outputDirectory: songsDirectory
        )
        guard generated.contains(where: { $0.instrument == .guitar }) else {
            throw NSError(domain: "MusicPractice", code: 4, userInfo: [NSLocalizedDescriptionKey: "The six-stem model did not return its dedicated guitar track."])
        }
        let previousGuitar = project.stems.filter { $0.instrument == .guitar }
        project.stems.removeAll { $0.instrument == .guitar }
        project.stems.append(contentsOf: generated)

        do {
            try loadStemFiles(for: project)
        } catch {
            try? loadStemFiles(for: originalProject)
            for asset in generated {
                try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(asset.fileName))
            }
            throw error
        }

        update(project)
        for previous in previousGuitar {
            try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(previous.fileName))
        }
    }

    /// Imports a user-supplied stem and copies it into the app's private song folder.
    func importStem(from sourceURL: URL, instrument: InstrumentStem) throws {
        guard var project = currentSong else {
            throw NSError(domain: "MusicPractice", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose a song before adding a stem."])
        }
        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer { if hasAccess { sourceURL.stopAccessingSecurityScopedResource() } }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            throw ImportError.notAFile
        }

        let originalProject = project
        let destination = uniqueDestination(for: "\(project.id.uuidString)-\(instrument.rawValue)-\(sourceURL.lastPathComponent)")
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        do {
            _ = try AVAudioFile(forReading: destination)
            let previousStems = project.stems.filter { $0.instrument == instrument }
            project.stems.removeAll { $0.instrument == instrument }
            project.stems.append(StemAsset(instrument: instrument, fileName: destination.lastPathComponent))
            try loadStemFiles(for: project)
            update(project)
            for previous in previousStems {
                try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(previous.fileName))
            }
        } catch {
            try? loadStemFiles(for: originalProject)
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
        guitarTranscription = readTranscription(for: refreshed.id)
        do {
            try loadStemFiles(for: refreshed)
        } catch {
            // A damaged optional stem must not leave a partially configured engine.
            clearStems()
        }
        source = availableStems.isEmpty ? .fullSong : .stems
    }

    /// Plays or pauses whatever is selected: the song, its instrument mix or just the guitar.
    func togglePlayback() {
        if playsStems { toggleStemMixPlayback() } else { playPause() }
    }

    func pause() {
        if isStemMixPlaying {
            toggleStemMixPlayback()
        } else if isPlaying {
            playPause()
        }
    }

    /// Plays the extracted guitar by itself. The chosen source and the mixer's levels and mutes
    /// stay as they are and apply again when this is turned off.
    func setGuitarOnly(_ on: Bool) {
        let on = on && availableStems.contains(.guitar)
        guard on != isGuitarOnly else { return }
        // Keep the other tracks silent on both sides of the change.
        if on { stemEngine.setSolo(.guitar) }
        isGuitarOnly = on
        handOver()
        if !on { stemEngine.setSolo(nil) }
    }

    private var playsStems: Bool {
        isGuitarOnly || (source == .stems && !availableStems.isEmpty)
    }

    /// Continues running playback with whatever should be playing now, at the same position.
    private func handOver() {
        if playsStems, isPlaying {
            toggleStemMixPlayback()
        } else if !playsStems, isStemMixPlaying {
            playPause()
        }
    }

    private func clearStems() {
        try? stemEngine.load(stems: [:])
        stemEngine.setSolo(nil)
        isGuitarOnly = false
        availableStems = []
        mutedStems = []
        stemVolumes = [:]
    }

    func playPause() {
        guard let player else { return }
        if player.isPlaying {
            currentTime = playbackPosition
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
            songStart = player.currentTime
            outputLatency = StemPlaybackEngine.outputLatency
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
                currentTime = playbackPosition
                player?.pause()
                isPlaying = false
            }
            // Playing again after the end starts over, as the full song does.
            if currentTime >= stemEngine.duration - 0.05 { currentTime = 0 }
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
            songStart = bounded
        }
        currentTime = bounded
    }

    func setStemVolume(_ volume: Float, for instrument: InstrumentStem) {
        stemEngine.setVolume(volume, for: instrument)
        stemVolumes[instrument] = stemEngine.volume(for: instrument)
    }

    func stemVolume(for instrument: InstrumentStem) -> Float {
        stemVolumes[instrument] ?? stemEngine.volume(for: instrument)
    }

    /// Removes a song, its separated tracks and its library entry from this device.
    func delete(_ song: SongProject) {
        if currentSong?.id == song.id {
            stop()
            player = nil
            currentSong = nil
            duration = 0
            clearStems()
            source = .fullSong
            guitarTranscription = nil
        }
        for name in [song.fileName] + song.stems.map(\.fileName) {
            try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(name))
        }
        try? FileManager.default.removeItem(at: transcriptionURL(for: song.id))
        songs.removeAll { $0.id == song.id }
        saveLibrary()
    }

    func setStemMuted(_ muted: Bool, for instrument: InstrumentStem) {
        stemEngine.setMuted(muted, for: instrument)
        if muted { mutedStems.insert(instrument) } else { mutedStems.remove(instrument) }
    }

    func isStemMuted(_ instrument: InstrumentStem) -> Bool {
        mutedStems.contains(instrument)
    }

    // MARK: - Guitar notes

    /// File of the current song's guitar track, if it has one on disk.
    var guitarStemURL: URL? {
        guard let stem = currentSong?.stems.last(where: { $0.instrument == .guitar }) else { return nil }
        let url = songsDirectory.appendingPathComponent(stem.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// True when the saved notes were detected in a guitar track that has since been replaced.
    var isGuitarTranscriptionOutdated: Bool {
        guard let transcription = guitarTranscription, let url = guitarStemURL else { return false }
        return transcription.sourceFileName != url.lastPathComponent
    }

    /// Detects the notes in the current song's guitar track and saves them with the song.
    func transcribeGuitar(using transcriber: GuitarTranscriber) async throws {
        guard let song = currentSong else {
            throw NSError(domain: "MusicPractice", code: 5, userInfo: [NSLocalizedDescriptionKey: "Choose a song first."])
        }
        guard let guitarURL = guitarStemURL else {
            throw NSError(domain: "MusicPractice", code: 6, userInfo: [NSLocalizedDescriptionKey: "This song has no guitar track yet. Isolate the guitar (or add a guitar track file) first."])
        }
        let songURL = songsDirectory.appendingPathComponent(song.fileName)
        var result = try await transcriber.transcribe(guitarURL: guitarURL, songURL: songURL)
        // Detecting again keeps the reader's key, tempo and time signature choices.
        if let previous = readTranscription(for: song.id) {
            result.settings.keyOverride = previous.settings.keyOverride
            result.settings.tempoMultiplier = previous.settings.tempoMultiplier
            if previous.settings.beatsPerBar != previous.detectedBeatsPerBar {
                result.settings.beatsPerBar = previous.settings.beatsPerBar
            }
        }
        writeTranscription(result, for: song.id)
        if currentSong?.id == song.id { guitarTranscription = result }
    }

    /// Detection started from a button: failures go to `onError`, and stopping isn't one.
    func detectGuitarNotes(using transcriber: GuitarTranscriber, onError: @escaping (String) -> Void) {
        Task {
            do {
                try await transcribeGuitar(using: transcriber)
                Haptics.success()
            } catch is CancellationError {
                // Stopped with the Stop button.
            } catch {
                onError(error.localizedDescription)
            }
            if DemoContent.flag("screenshotDetect") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { DemoContent.markReady() }
            }
        }
    }

    /// Saves changes to how the score is laid out (time signature, bar lines, tempo, key).
    func updateScoreSettings(_ settings: ScoreSettings) {
        guard var transcription = guitarTranscription, let song = currentSong,
              transcription.settings != settings else { return }
        transcription.settings = settings
        guitarTranscription = transcription
        writeTranscription(transcription, for: song.id)
    }

    /// The detected notes are kept next to the song's audio, one file per song.
    nonisolated static func transcriptionFileName(for songID: UUID) -> String {
        "\(songID.uuidString)-guitar-notes.json"
    }

    private func transcriptionURL(for songID: UUID) -> URL {
        songsDirectory.appendingPathComponent(Self.transcriptionFileName(for: songID))
    }

    private func readTranscription(for songID: UUID) -> GuitarTranscription? {
        guard let data = try? Data(contentsOf: transcriptionURL(for: songID)),
              let decoded = try? JSONDecoder().decode(GuitarTranscription.self, from: data),
              decoded.format == GuitarTranscription.currentFormat else { return nil }
        return decoded
    }

    private func writeTranscription(_ transcription: GuitarTranscription, for songID: UUID) {
        guard let data = try? JSONEncoder().encode(transcription) else { return }
        try? data.write(to: transcriptionURL(for: songID), options: .atomic)
    }

    private func loadStemFiles(for project: SongProject) throws {
        let urls = project.stems.reduce(into: [InstrumentStem: URL]()) { result, stem in
            let url = songsDirectory.appendingPathComponent(stem.fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                result[stem.instrument] = url
            }
        }
        if isStemMixPlaying {
            // Loading stops the tracks that are playing; stay where they were.
            currentTime = stemEngine.position
            isStemMixPlaying = false
            progressTimer?.invalidate()
        }
        try stemEngine.load(stems: urls)
        let previousStems = availableStems
        availableStems = stemEngine.availableStems
        if isGuitarOnly, !availableStems.contains(.guitar) { setGuitarOnly(false) }
        if availableStems != previousStems, !isAnythingPlaying || availableStems.isEmpty {
            source = availableStems.isEmpty ? .fullSong : .stems
        }
        mutedStems = []
        for stem in availableStems { stemEngine.setVolume(1, for: stem) }
        stemVolumes = Dictionary(uniqueKeysWithValues: availableStems.map { ($0, Float(1)) })
        stemEngine.setRate(playbackRate)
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
                    self.currentTime = self.stemEngine.position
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
