import AVFoundation
import Combine
import Foundation
import SwiftUI
import UIKit

/// What the play button plays.
enum SheetMusicSource: String, CaseIterable, Identifiable {
    case guitarPart
    case wholeSong
    var id: String { rawValue }
    var title: String { self == .guitarPart ? "Guitar part" : "Whole song → guitar" }
}

enum PlaybackSource: String, CaseIterable, Identifiable {
    /// The song as imported.
    case original
    /// The separated tracks, with the levels, mutes and solos set in the mixer.
    case mix

    var id: String { rawValue }
    var title: String { self == .original ? "Original song" : "Your mix" }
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
    /// Notes, beat and key detected in the guitar the sheet music follows (`tabPart`), if any.
    @Published private(set) var guitarTranscription: GuitarTranscription?
    @Published private(set) var wholeSongTranscription: GuitarTranscription?
    @Published var sheetMusicSource: SheetMusicSource = .guitarPart
    var sheetMusicTranscription: GuitarTranscription? {
        sheetMusicSource == .wholeSong ? wholeSongTranscription : guitarTranscription
    }
    /// The guitar the sheet music follows: `.guitar` (the whole guitar track) or, when the guitar
    /// track was split into separate guitars, one of them.
    @Published private(set) var tabPart: InstrumentStem = .guitar
    /// The course lesson or generated riff being practised, when that's what is loaded.
    @Published private(set) var currentLesson: Lesson?
    @Published var playbackRate: Float = 1.0 {
        didSet {
            player?.rate = playbackRate
            stemEngine.setRate(playbackRate)
        }
    }
    /// The speed at which the song goes on. When `playbackRate` changes, the separated tracks take a moment to
    /// follow.
    var heardRate: Float { isStemMixPlaying ? stemEngine.heardRate : playbackRate }
    /// What `togglePlayback()` plays. Every screen shares it, so the play buttons always agree.
    @Published private(set) var playbackSource: PlaybackSource = .original

    var isAnythingPlaying: Bool { isPlaying || isStemMixPlaying }

    /// The song position for views to follow. The library itself doesn't announce position
    /// changes: a view that shows the position observes the clock.
    let clock = PlaybackClock()

    /// Fires when playback has reached the end of the song by itself (not when it is paused).
    let ended = PassthroughSubject<Void, Never>()

    /// Where that is. The separated tracks can be a little shorter or longer than the song.
    var playbackEnd: TimeInterval {
        if isStemMixPlaying || (playbackSource == .mix && !availableStems.isEmpty) { return stemEngine.duration }
        return player?.duration ?? duration
    }

    /// Seconds from asking for a jump while playing to hearing the new place. Jumping back this much
    /// before the end of a bar brings in the next beat exactly on time.
    var jumpDelay: TimeInterval { isStemMixPlaying ? stemEngine.startDelay : 0.02 }

    /// The song position at the last tick or jump.
    private(set) var currentTime: TimeInterval {
        get { clock.time }
        set { clock.move(to: newValue) }
    }

    /// The song position right now, more precise than `currentTime` between ticks.
    var livePlaybackTime: TimeInterval {
        if isStemMixPlaying { return stemEngine.livePosition }
        if isPlaying, let player { return player.currentTime }
        return currentTime
    }

    /// The host-clock moment (see `HostClock`) when song position `time` is heard, or nil when
    /// paused. Accounts for the short lead-in before the tracks start after play or a seek.
    func hostTime(atSongTime time: TimeInterval) -> TimeInterval? {
        let uptimeNow = ProcessInfo.processInfo.systemUptime
        let hostNow = HostClock.now
        let uptime: TimeInterval
        if isStemMixPlaying, let heard = stemEngine.uptime(atPosition: time) {
            uptime = heard
        } else if isPlaying, let player {
            uptime = uptimeNow + (time - player.currentTime) / Double(max(playbackRate, 0.01))
        } else {
            return nil
        }
        return hostNow + (uptime - uptimeNow)
    }

    /// Plays or pauses whatever `playbackSource` selects.
    func togglePlayback() {
        if isAnythingPlaying { pause() } else { play() }
    }

    func play() {
        guard !isAnythingPlaying else { return }
        // At the very end, play from the start again.
        if duration > 0, currentTime >= duration - 0.05 { seek(to: 0) }
        if playbackSource == .mix && !availableStems.isEmpty {
            toggleStemMixPlayback()
        } else {
            playPause()
        }
    }

    func pause() {
        if isStemMixPlaying {
            toggleStemMixPlayback()
        } else if isPlaying {
            playPause()
        }
    }

    /// Switches between the original song and the mix, carrying on from the same spot.
    func setPlaybackSource(_ source: PlaybackSource) {
        let resolved: PlaybackSource = availableStems.isEmpty ? .original : source
        guard resolved != playbackSource else { return }
        let wasPlaying = isAnythingPlaying
        if wasPlaying { pause() }
        playbackSource = resolved
        if wasPlaying { play() }
    }

    /// Mutes the imported recording without stopping its transport clock, so score-driven
    /// generated notes can stay synchronized while the original mix remains inaudible.
    func setOriginalAudioMuted(_ muted: Bool) {
        isOriginalAudioMuted = muted
        player?.volume = muted ? 0 : 1
    }

    /// File of the song currently loaded for practice.
    var currentSongURL: URL? {
        currentSong.map { songsDirectory.appendingPathComponent($0.fileName) }
    }

    private var player: AVAudioPlayer?
    private var isOriginalAudioMuted = false
    private var progressTimer: Timer?
    private let stemEngine = StemPlaybackEngine()
    private var backgroundWatch: AnyCancellable?

    var songsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Songs", isDirectory: true)
    }

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        try? FileManager.default.createDirectory(at: songsDirectory, withIntermediateDirectories: true)
        loadLibrary()
        // iOS silences the app when it leaves the screen. Pausing keeps the player's place and lets
        // the audio hardware rest.
        backgroundWatch = NotificationCenter.default
            .publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                self?.pause()
                self?.stemEngine.rest()
            }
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
            try adoptStems(of: project, generated: generated)
        } catch {
            if currentSong?.id == originalProject.id { try? loadStemFiles(for: originalProject) }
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
        // The separate guitars belong to the old guitar track.
        let previousParts = Self.removeGuitarParts(from: &project)
        project.stems.append(contentsOf: generated)

        do {
            try adoptStems(of: project, generated: generated)
        } catch {
            if currentSong?.id == originalProject.id { try? loadStemFiles(for: originalProject) }
            for asset in generated {
                try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(asset.fileName))
            }
            throw error
        }

        update(project)
        for previous in previousGuitar {
            try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(previous.fileName))
        }
        deleteGuitarParts(previousParts, of: project.id)
    }

    /// Plays newly separated tracks if their song is still the one loaded. If the user opened a
    /// lesson or another song while it was being separated, only checks that the files open, so
    /// what's playing now isn't replaced.
    private func adoptStems(of project: SongProject, generated: [StemAsset]) throws {
        if currentSong?.id == project.id {
            try loadStemFiles(for: project)
        } else {
            for asset in generated {
                _ = try AVAudioFile(forReading: songsDirectory.appendingPathComponent(asset.fileName))
            }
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
            // A new guitar track replaces the separate guitars found in the old one.
            let previousParts = instrument == .guitar ? Self.removeGuitarParts(from: &project) : []
            project.stems.append(StemAsset(instrument: instrument, fileName: destination.lastPathComponent))
            try loadStemFiles(for: project)
            update(project)
            for previous in previousStems {
                try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(previous.fileName))
            }
            deleteGuitarParts(previousParts, of: project.id)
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
        newPlayer.volume = isOriginalAudioMuted ? 0 : 1
        guard newPlayer.prepareToPlay() else {
            throw ImportError.invalidAudio
        }
        // That proved the file plays. Let go of the audio hardware until it does.
        newPlayer.stop()

        stop()
        player = newPlayer
        currentLesson = nil
        currentSong = refreshed
        duration = newPlayer.duration
        currentTime = 0
        tabPart = Self.resolvedTabPart(refreshed.tabPart, in: refreshed)
        guitarTranscription = readTranscription(for: refreshed.id, part: tabPart)
        wholeSongTranscription = readWholeSongTranscription(for: refreshed.id)
        sheetMusicSource = .guitarPart
        do {
            try loadStemFiles(for: refreshed)
        } catch {
            // A damaged optional stem must not leave a partially configured engine.
            try? stemEngine.load(stems: [:])
            availableStems = []
            mutedStems = []
            stemVolumes = [:]
        }
        playbackSource = availableStems.isEmpty ? .original : .mix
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

    /// Puts away whatever is loaded, leaving the player empty.
    func unload() {
        stop()
        player = nil
        currentSong = nil
        currentLesson = nil
        duration = 0
        guitarTranscription = nil
        wholeSongTranscription = nil
        sheetMusicSource = .guitarPart
        tabPart = .guitar
        try? stemEngine.load(stems: [:])
        availableStems = []
        mutedStems = []
        stemVolumes = [:]
        playbackSource = .original
    }

    // MARK: - Lessons

    /// Loads a lesson (or a generated riff) to practise like a song: a guitar track in the app's
    /// guitar sound, a click track with a count-in, and the notes with their fingering. The audio
    /// is made the first time and kept for the most recent lessons.
    func loadLesson(_ lesson: Lesson) async throws {
        let folder = songsDirectory.appendingPathComponent(Self.lessonFolder, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = "\(lesson.id)-\(lesson.contentKey)"
        let names = (mix: "\(Self.lessonFolder)/\(base).wav", guitar: "\(Self.lessonFolder)/\(base)-guitar.wav",
                     click: "\(Self.lessonFolder)/\(base)-click.wav")
        let urls = [names.mix, names.guitar, names.click].map { songsDirectory.appendingPathComponent($0) }
        if !urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) {
            let (mixURL, guitarURL, clickURL) = (urls[0], urls[1], urls[2])
            do {
                try await Task.detached(priority: .userInitiated) {
                    try LessonAudio.render(lesson, guitarURL: guitarURL, clickURL: clickURL, mixURL: mixURL)
                }.value
            } catch {
                for url in urls { try? FileManager.default.removeItem(at: url) }
                throw error
            }
        }
        // The lesson may have been closed while its audio was being made.
        try Task.checkCancellation()
        let now = Date()
        for url in urls { try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path) }

        let songID = Self.stableID(base)
        let transcription = try LessonAudio.transcription(for: lesson, sourceFileName: (names.guitar as NSString).lastPathComponent)
        writeTranscription(transcription, for: songID, part: .guitar)
        let project = SongProject(id: songID, title: lesson.title, fileName: names.mix, stems: [
            StemAsset(instrument: .guitar, fileName: names.guitar),
            StemAsset(instrument: .drums, fileName: names.click, label: "Click"),
        ])
        try load(project)
        currentLesson = lesson
        removeOldLessonFiles(keeping: base)
    }

    private static let lessonFolder = "Lessons"
    /// Lessons whose audio stays on disk; older ones are made again when opened (in a moment).
    private static let keptLessons = 12

    private func removeOldLessonFiles(keeping current: String) {
        let folder = songsDirectory.appendingPathComponent(Self.lessonFolder, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        // Group each lesson's files by its base name (the mix file's name).
        var groups: [String: (date: Date, urls: [URL])] = [:]
        for url in files {
            var name = url.deletingPathExtension().lastPathComponent
            for suffix in ["-guitar", "-click"] where name.hasSuffix(suffix) { name.removeLast(suffix.count) }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            var group = groups[name] ?? (.distantPast, [])
            group.date = max(group.date, date)
            group.urls.append(url)
            groups[name] = group
        }
        let lessonID = current.split(separator: "-").dropLast().joined(separator: "-")
        let ordered = groups.sorted { $0.value.date > $1.value.date }
        for (index, entry) in ordered.enumerated() where entry.key != current {
            // Outdated versions of this lesson, and lessons beyond the most recent few.
            let outdated = entry.key.split(separator: "-").dropLast().joined(separator: "-") == lessonID
            if outdated || index >= Self.keptLessons {
                for url in entry.value.urls { try? FileManager.default.removeItem(at: url) }
                if let id = Self.optionalStableID(entry.key) {
                    try? FileManager.default.removeItem(at: transcriptionURL(for: id, part: .guitar))
                }
            }
        }
    }

    /// The same UUID for the same name on every launch (FNV-1a, twice).
    private static func stableID(_ name: String) -> UUID {
        func hash(_ seed: UInt64) -> UInt64 {
            var value = seed
            for byte in name.utf8 { value = (value ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
            return value
        }
        let a = hash(0xcbf2_9ce4_8422_2325), b = hash(0x8422_2325_cbf2_9ce4)
        let bytes = (0..<8).map { UInt8(truncatingIfNeeded: a >> (8 * $0)) } + (0..<8).map { UInt8(truncatingIfNeeded: b >> (8 * $0)) }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    private static func optionalStableID(_ name: String) -> UUID? { name.isEmpty ? nil : stableID(name) }

    func stop() {
        player?.stop()
        player?.currentTime = 0
        stemEngine.stop()
        isPlaying = false
        isStemMixPlaying = false
        currentTime = 0
        progressTimer?.invalidate()
    }

    /// Jumps to `time`. Going round in circles, `end` is where the song turns back: if this is called
    /// `jumpDelay` before that, the new place is heard at exactly the moment `end` would have been.
    func seek(to time: TimeInterval, after end: TimeInterval? = nil) {
        let activeDuration = isStemMixPlaying ? stemEngine.duration : (player?.duration ?? duration)
        let bounded = min(max(0, time), activeDuration)
        if isStemMixPlaying {
            stemEngine.seek(to: bounded, after: end)
        } else if let player {
            player.currentTime = bounded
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
            try? stemEngine.load(stems: [:])
            availableStems = []
            mutedStems = []
            stemVolumes = [:]
            guitarTranscription = nil
            wholeSongTranscription = nil
            sheetMusicSource = .guitarPart
            tabPart = .guitar
            playbackSource = .original
        }
        for name in [song.fileName] + song.stems.map(\.fileName) {
            try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(name))
        }
        for part in [InstrumentStem.guitar] + InstrumentStem.guitarParts {
            try? FileManager.default.removeItem(at: transcriptionURL(for: song.id, part: part))
        }
        try? FileManager.default.removeItem(at: wholeSongTranscriptionURL(for: song.id))
        songs.removeAll { $0.id == song.id }
        saveLibrary()
    }

    /// What the mixer shows: the tracks, and before the separate guitars one tile for all of them.
    /// Together they are the guitar track as it was isolated, which sounds more natural than any one
    /// of them on its own.
    var mixerStems: [InstrumentStem] {
        guard let first = availableStems.firstIndex(where: \.isGuitarPart) else { return availableStems }
        var stems = availableStems
        stems.insert(.guitar, at: first)
        return stems
    }

    /// The tracks a tile of the mixer stands for.
    func tracks(of tile: InstrumentStem) -> [InstrumentStem] {
        tile == .guitar && !availableStems.contains(.guitar) ? availableStems.filter(\.isGuitarPart) : [tile]
    }

    func setStemMuted(_ muted: Bool, for instrument: InstrumentStem) {
        for track in tracks(of: instrument) {
            stemEngine.setMuted(muted, for: track)
            if muted { mutedStems.insert(track) } else { mutedStems.remove(track) }
        }
    }

    func isStemMuted(_ instrument: InstrumentStem) -> Bool {
        tracks(of: instrument).allSatisfy(mutedStems.contains)
    }

    /// Mutes every track but those of one tile; nil plays them all.
    func soloStem(_ instrument: InstrumentStem?) {
        let kept = instrument.map { tracks(of: $0) } ?? availableStems
        for track in availableStems { setStemMuted(!kept.contains(track), for: track) }
    }

    /// Silences a track for a moment. What the player has set for it stays as it is.
    func duckStem(_ instrument: InstrumentStem, _ isDucked: Bool) {
        stemEngine.setDucked(isDucked, for: instrument)
    }

    // MARK: - Guitar notes

    /// File of the guitar the sheet music follows (`tabPart`), if it is on disk.
    var guitarStemURL: URL? { stemURL(for: tabPart) }

    /// File of one of the current song's tracks, if it is on disk.
    func stemURL(for instrument: InstrumentStem) -> URL? {
        guard let stem = currentSong?.stems.last(where: { $0.instrument == instrument }) else { return nil }
        let url = songsDirectory.appendingPathComponent(stem.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: - Separate guitars

    /// The separate guitars found in the current song's guitar track, left to right.
    var guitarParts: [InstrumentStem] {
        let present = Set(currentSong?.stems.map(\.instrument) ?? [])
        return InstrumentStem.guitarParts.filter { present.contains($0) }
    }

    /// The name to show for a track: a separate guitar's own name ("Left guitar"), "All guitars"
    /// for the whole guitar track once it has been split, or the instrument's name.
    func title(for stem: InstrumentStem) -> String {
        if let label = currentSong?.stems.last(where: { $0.instrument == stem })?.label, !label.isEmpty {
            return label
        }
        if stem == .guitar && !guitarParts.isEmpty { return "All guitars" }
        return stem.title
    }

    /// The name of the guitar the sheet music follows.
    var tabTitle: String { title(for: tabPart) }

    /// The mixer tracks that sound the guitar the sheet music follows.
    var tabStems: [InstrumentStem] {
        tabPart == .guitar ? availableStems.filter(\.isGuitar) : availableStems.filter { $0 == tabPart }
    }

    /// True when the guitar track has not been searched for separate guitars yet.
    var canLookForGuitarParts: Bool {
        guard let song = currentSong, guitarParts.isEmpty,
              let guitar = song.stems.last(where: { $0.instrument == .guitar }), stemURL(for: .guitar) != nil else {
            return false
        }
        return song.checkedGuitarFile != guitar.fileName
    }

    /// True when the separate guitars were split by an earlier version of the app, which left more of
    /// each in the others.
    var canSplitGuitarsCleaner: Bool {
        !guitarParts.isEmpty && stemURL(for: .guitar) != nil
            && (currentSong?.guitarSplit ?? 1) < GuitarPartSplitter.version
    }

    /// Looks for separate guitars in the current song's guitar track and, when there are
    /// several, gives each its own track (replacing the guitar track in the mix) and points the
    /// sheet music at the loudest. Splitting again keeps the sheet music where it is. Returns what
    /// was found.
    @discardableResult
    func splitGuitarParts(using splitter: GuitarPartSplitService) async throws -> GuitarSplitResult {
        guard var project = currentSong else {
            throw NSError(domain: "MusicPractice", code: 7, userInfo: [NSLocalizedDescriptionKey: "Choose a song first."])
        }
        guard let guitar = project.stems.last(where: { $0.instrument == .guitar }), let guitarURL = stemURL(for: .guitar) else {
            throw NSError(domain: "MusicPractice", code: 8, userInfo: [NSLocalizedDescriptionKey: "This song has no guitar track yet. Isolate the guitar first."])
        }
        let result = try await splitter.split(guitarURL: guitarURL, projectID: project.id, outputDirectory: songsDirectory)
        // The user may have opened another song meanwhile; work on the song that was split, as
        // it is now. If it was deleted or got a new guitar track, these guitars are of no use.
        guard let latest = songs.first(where: { $0.id == project.id }),
              latest.stems.contains(where: { $0.fileName == guitar.fileName }) else {
            deleteFiles(of: result.parts)
            return result
        }
        project = latest
        project.checkedGuitarFile = guitar.fileName
        project.guitarSplit = GuitarPartSplitter.version
        guard result.foundSeveral else {
            update(project)
            return result
        }
        let originalProject = project
        let followed = project.tabPart
        let previousParts = Self.removeGuitarParts(from: &project)
        project.stems.append(contentsOf: result.parts)
        if !previousParts.isEmpty, followed == nil || result.parts.contains(where: { $0.instrument == followed }) {
            project.tabPart = followed
        } else if let loudest = result.shares.indices.max(by: { result.shares[$0] < result.shares[$1] }) {
            project.tabPart = result.parts[loudest].instrument
        }
        if currentSong?.id == project.id {
            do {
                try loadStemFiles(for: project)
            } catch {
                try? loadStemFiles(for: originalProject)
                deleteFiles(of: result.parts)
                throw error
            }
        }
        update(project)
        // Old notes for these track names belong to the old guitars: remove them before reading. A
        // guitar that was found again keeps its notes until new ones are found.
        let foundAgain = previousParts.filter { old in
            result.parts.contains { $0.instrument == old.instrument && $0.label == old.label }
        }
        deleteFiles(of: foundAgain)
        deleteGuitarParts(previousParts.filter { !foundAgain.contains($0) }, of: project.id)
        if currentSong?.id == project.id {
            tabPart = Self.resolvedTabPart(project.tabPart, in: project)
            guitarTranscription = readTranscription(for: project.id, part: tabPart)
        }
        return result
    }

    /// Puts the separate guitars back together: the guitar track plays again as one track.
    func mergeGuitarParts() {
        guard var project = currentSong else { return }
        let parts = Self.removeGuitarParts(from: &project)
        guard !parts.isEmpty else { return }
        if let guitar = project.stems.last(where: { $0.instrument == .guitar }) {
            project.checkedGuitarFile = guitar.fileName   // don't offer to split it again
        }
        try? loadStemFiles(for: project)
        update(project)
        tabPart = .guitar
        guitarTranscription = readTranscription(for: project.id, part: .guitar)
        deleteGuitarParts(parts, of: project.id)
    }

    /// Points the sheet music at one of the separate guitars, or at all of them (`.guitar`).
    func setTabPart(_ part: InstrumentStem) {
        guard var project = currentSong else { return }
        let resolved = Self.resolvedTabPart(part, in: project)
        guard resolved != tabPart else { return }
        tabPart = resolved
        project.tabPart = resolved == .guitar ? nil : resolved
        update(project)
        guitarTranscription = readTranscription(for: project.id, part: resolved)
    }

    private static func resolvedTabPart(_ part: InstrumentStem?, in project: SongProject) -> InstrumentStem {
        guard let part, part.isGuitarPart, project.stems.contains(where: { $0.instrument == part }) else { return .guitar }
        return part
    }

    /// Takes the separate guitars out of `project` (and the sheet music off them); returns them so
    /// their files can be deleted once the change is safely in place.
    private static func removeGuitarParts(from project: inout SongProject) -> [StemAsset] {
        let parts = project.stems.filter { $0.instrument.isGuitarPart }
        project.stems.removeAll { $0.instrument.isGuitarPart }
        project.tabPart = nil
        return parts
    }

    /// Deletes separate guitars' files and notes. If the sheet music followed one that is gone,
    /// it follows the whole guitar track again.
    private func deleteGuitarParts(_ parts: [StemAsset], of songID: UUID) {
        guard !parts.isEmpty else { return }
        deleteFiles(of: parts)
        for part in parts {
            try? FileManager.default.removeItem(at: transcriptionURL(for: songID, part: part.instrument))
        }
        guard let song = currentSong, song.id == songID, tabPart.isGuitarPart else { return }
        let current = tabPart
        if !song.stems.contains(where: { $0.instrument == current }) {
            tabPart = .guitar
            guitarTranscription = readTranscription(for: songID, part: .guitar)
        }
    }

    private func deleteFiles(of stems: [StemAsset]) {
        for stem in stems {
            try? FileManager.default.removeItem(at: songsDirectory.appendingPathComponent(stem.fileName))
        }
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
        let part = tabPart
        let songURL = songsDirectory.appendingPathComponent(song.fileName)
        var result = try await transcriber.transcribe(guitarURL: guitarURL, songURL: songURL)
        // Detecting again keeps the reader's choices (key, tempo, time signature, tuning...); a guitar
        // without notes yet starts from the choices made for the song's other guitars.
        var previous = readTranscription(for: song.id, part: part)
        let isSameGuitar = previous != nil
        for other in [InstrumentStem.guitar] + InstrumentStem.guitarParts where previous == nil && other != part {
            previous = readTranscription(for: song.id, part: other)
        }
        if let previous { result.adoptSettings(of: previous, isSameGuitar: isSameGuitar) }
        writeTranscription(result, for: song.id, part: part)
        if currentSong?.id == song.id && tabPart == part { guitarTranscription = result }
    }

    /// Transcribes the original full mix, then writes the detected pitched material as a playable guitar arrangement.
    func transcribeWholeSong(using transcriber: GuitarTranscriber) async throws {
        guard let song = currentSong else {
            throw NSError(domain: "MusicPractice", code: 5, userInfo: [NSLocalizedDescriptionKey: "Choose a song first."])
        }
        let sourceURL = songsDirectory.appendingPathComponent(song.fileName)
        let result = try await transcriber.transcribeWholeSong(songURL: sourceURL)
        guard currentSong?.id == song.id else { return }
        var arranged = result
        if let previous = readWholeSongTranscription(for: song.id) {
            arranged.adoptSettings(of: previous, isSameGuitar: true)
        } else if let previousGuitar = guitarTranscription {
            arranged.adoptSettings(of: previousGuitar, isSameGuitar: false)
        }
        writeWholeSongTranscription(arranged, for: song.id)
        wholeSongTranscription = arranged
        sheetMusicSource = .wholeSong
    }

    /// Saves score settings to the currently selected arrangement without touching the other mode.
    func updateScoreSettings(_ settings: ScoreSettings) {
        guard let song = currentSong else { return }
        if sheetMusicSource == .wholeSong {
            guard var transcription = wholeSongTranscription, transcription.settings != settings else { return }
            transcription.settings = settings
            wholeSongTranscription = transcription
            writeWholeSongTranscription(transcription, for: song.id)
        } else {
            guard var transcription = guitarTranscription, transcription.settings != settings else { return }
            transcription.settings = settings
            guitarTranscription = transcription
            writeTranscription(transcription, for: song.id, part: tabPart)
        }
    }

    /// The detected notes are kept next to the song's audio: one file for the guitar track and
    /// one for each separate guitar found in it.
    nonisolated static func transcriptionFileName(for songID: UUID, part: InstrumentStem = .guitar) -> String {
        part == .guitar ? "\(songID.uuidString)-guitar-notes.json" : "\(songID.uuidString)-\(part.rawValue)-notes.json"
    }

    private func transcriptionURL(for songID: UUID, part: InstrumentStem) -> URL {
        songsDirectory.appendingPathComponent(Self.transcriptionFileName(for: songID, part: part))
    }

    private func wholeSongTranscriptionURL(for songID: UUID) -> URL {
        songsDirectory.appendingPathComponent("\(songID.uuidString)-whole-song-guitar-notes.json")
    }

    private func readWholeSongTranscription(for songID: UUID) -> GuitarTranscription? {
        guard let data = try? Data(contentsOf: wholeSongTranscriptionURL(for: songID)),
              let decoded = try? JSONDecoder().decode(GuitarTranscription.self, from: data),
              decoded.format <= GuitarTranscription.currentFormat else { return nil }
        return decoded
    }

    private func writeWholeSongTranscription(_ transcription: GuitarTranscription, for songID: UUID) {
        guard let data = try? JSONEncoder().encode(transcription) else { return }
        try? data.write(to: wholeSongTranscriptionURL(for: songID), options: .atomic)
    }

    private func readTranscription(for songID: UUID, part: InstrumentStem) -> GuitarTranscription? {
        guard let data = try? Data(contentsOf: transcriptionURL(for: songID, part: part)),
              let decoded = try? JSONDecoder().decode(GuitarTranscription.self, from: data),
              decoded.format <= GuitarTranscription.currentFormat else { return nil }
        return decoded
    }

    private func writeTranscription(_ transcription: GuitarTranscription, for songID: UUID, part: InstrumentStem) {
        guard let data = try? JSONEncoder().encode(transcription) else { return }
        try? data.write(to: transcriptionURL(for: songID, part: part), options: .atomic)
    }

    private func loadStemFiles(for project: SongProject) throws {
        var urls = project.stems.reduce(into: [InstrumentStem: URL]()) { result, stem in
            let url = songsDirectory.appendingPathComponent(stem.fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                result[stem.instrument] = url
            }
        }
        // The separate guitars add up to the guitar track, so they play instead of it.
        if urls.keys.contains(where: \.isGuitarPart) { urls[.guitar] = nil }
        // Reloading stops the stem engine; pause the mix cleanly instead of leaving it marked
        // as playing (this happens when a split finishes while the mix is playing).
        if isStemMixPlaying {
            currentTime = stemEngine.livePosition
            isStemMixPlaying = false
            progressTimer?.invalidate()
        }
        try stemEngine.load(stems: urls)
        availableStems = stemEngine.availableStems
        mutedStems = []
        for stem in availableStems { stemEngine.setVolume(1, for: stem) }
        stemVolumes = Dictionary(uniqueKeysWithValues: availableStems.map { ($0, Float(1)) })
        stemEngine.setRate(playbackRate)
        if !availableStems.isEmpty { duration = max(duration, stemEngine.duration) }
        // New tracks are what the user wants to hear; the original stays one tap away.
        if availableStems.isEmpty {
            playbackSource = .original
        } else if !isAnythingPlaying {
            playbackSource = .mix
        }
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
        let timer = Timer(timeInterval: PlaybackClock.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.followPlayback() }
        }
        // Lets iOS line the ticks up with other work instead of waking the processor for each.
        timer.tolerance = PlaybackClock.interval / 5
        // Common modes: the clock keeps going while the user scrolls.
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    /// Moves the clock along while something plays, and notices when it reaches the end.
    private func followPlayback() {
        if isStemMixPlaying {
            currentTime = stemEngine.livePosition
            if currentTime >= stemEngine.duration {
                stemEngine.stop()
                isStemMixPlaying = false
                progressTimer?.invalidate()
                ended.send()
            }
        } else if let player {
            let before = currentTime
            currentTime = player.currentTime
            if !player.isPlaying {
                isPlaying = false
                progressTimer?.invalidate()
                // A phone call stops the player too; the end is only reached from close by.
                if before >= player.duration - 0.5 { ended.send() }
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
