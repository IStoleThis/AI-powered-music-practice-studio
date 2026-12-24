import AVFoundation
import AudioToolbox
import Foundation

/// Synchronized multi-track playback for stems produced by an on-device separator.
///
/// The audio engine only runs while tracks play. A running engine keeps the phone's audio hardware
/// and part of the processor awake even when every track is paused.
@MainActor
final class StemPlaybackEngine {
    private(set) var availableStems: [InstrumentStem] = []
    private(set) var isPlaying = false
    private(set) var duration: TimeInterval = 0
    /// Where playback last started, paused or jumped to; `livePosition` moves on while playing.
    private(set) var currentTime: TimeInterval = 0

    private let engine = AVAudioEngine()
    /// All stems are mixed here, then pass through one time-pitch unit so speed
    /// changes keep every track in sync and keep the original pitch.
    private let stemMixer = AVAudioMixerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private(set) var rate: Float = 1
    private var players: [InstrumentStem: AVAudioPlayerNode] = [:]
    private var files: [InstrumentStem: AVAudioFile] = [:]
    private var volumes: [InstrumentStem: Float] = [:]
    private var mutedStems: Set<InstrumentStem> = []
    /// Silenced for a moment by the practice screen, whatever the player has set.
    private var duckedStems: Set<InstrumentStem> = []
    private var playbackAnchor: TimeInterval = 0
    private var uptimeAnchor: TimeInterval = 0
    private var needsScheduling = true
    /// Turns the engine off a moment after the tracks stop, so pausing and playing on is instant.
    private let restAlarm = Alarm()
    private static let restDelay: TimeInterval = 2
    /// Playing starts this long after it is asked for, so that all tracks can start together.
    static let startDelay: TimeInterval = 0.08

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        engine.attach(stemMixer)
        engine.attach(timePitch)
        let format = engine.mainMixerNode.outputFormat(forBus: 0)
        let graphFormat = format.sampleRate > 0 ? format : nil
        engine.connect(stemMixer, to: timePitch, format: graphFormat)
        engine.connect(timePitch, to: engine.mainMixerNode, format: graphFormat)
        timePitch.bypass = true
    }

    /// Playback speed for the stem mix (0.5x-1.5x in the UI); pitch is preserved.
    func setRate(_ newRate: Float) {
        let bounded = min(max(newRate, 0.25), 2)
        if isPlaying {
            // Re-anchor the clock so the position stays continuous across the change.
            let now = ProcessInfo.processInfo.systemUptime
            playbackAnchor = livePosition
            uptimeAnchor = max(now, uptimeAnchor)
        }
        rate = bounded
        timePitch.rate = bounded
        // Slowed down, sound is stretched from short pieces. Few of them smear every note into an echo of
        // itself; many keep it crisp. Faster than the song, few are enough and easier on the battery.
        timePitch.overlap = bounded < 1 ? 32 : 8
        timePitch.bypass = abs(bounded - 1) < 0.001
    }

    /// The song position right now, computed from the system clock.
    var livePosition: TimeInterval {
        guard isPlaying else { return currentTime }
        let elapsed = max(0, ProcessInfo.processInfo.systemUptime - uptimeAnchor)
        return min(duration, playbackAnchor + elapsed * Double(rate))
    }

    /// When (in system-uptime seconds) song position `time` is heard, or nil when not playing.
    func uptime(atPosition time: TimeInterval) -> TimeInterval? {
        guard isPlaying, rate > 0 else { return nil }
        return uptimeAnchor + (time - playbackAnchor) / Double(rate)
    }

    /// Loads the supplied stem files. Missing stems are allowed; only supplied stems appear.
    func load(stems: [InstrumentStem: URL]) throws {
        stop()
        restAlarm.cancel()
        engine.stop()
        detachPlayers()
        files.removeAll()
        volumes.removeAll()
        mutedStems.removeAll()
        duckedStems.removeAll()
        availableStems = []

        for instrument in InstrumentStem.allCases {
            guard let url = stems[instrument] else { continue }
            let file = try AVAudioFile(forReading: url)
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: stemMixer, format: file.processingFormat)
            files[instrument] = file
            players[instrument] = player
            volumes[instrument] = 1
            availableStems.append(instrument)
            duration = max(duration, Double(file.length) / file.processingFormat.sampleRate)
        }

        currentTime = 0
        // Sets everything up so the first play starts quickly, without turning the engine on yet.
        if !players.isEmpty { engine.prepare() }
    }

    func play() {
        guard !players.isEmpty else { return }
        restAlarm.cancel()
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        if needsScheduling {
            scheduleAll(from: currentTime)
            needsScheduling = false
        }
        // Every track starts on the same host time, a moment from now. The clock is anchored to
        // that moment (not to now) so the reported position matches what is actually heard.
        let startUptime = ProcessInfo.processInfo.systemUptime + Self.startDelay
        let startTime = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: startUptime))
        players.values.forEach { $0.play(at: startTime) }
        playbackAnchor = currentTime
        uptimeAnchor = startUptime
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        currentTime = livePosition
        players.values.forEach { $0.pause() }
        isPlaying = false
        restSoon()
    }

    func stop() {
        players.values.forEach { $0.stop() }
        needsScheduling = true
        currentTime = 0
        playbackAnchor = 0
        isPlaying = false
        restSoon()
    }

    /// Turns the audio hardware off until the next play.
    func rest() {
        restAlarm.cancel()
        guard engine.isRunning, !isPlaying else { return }
        // Start from a clean slate next time rather than from what the players still hold.
        players.values.forEach { $0.stop() }
        needsScheduling = true
        engine.pause()
    }

    private func restSoon() {
        guard engine.isRunning else { return }
        restAlarm.set(in: Self.restDelay) { [weak self] in self?.rest() }
    }

    func seek(to time: TimeInterval) {
        let wasPlaying = isPlaying
        players.values.forEach { $0.stop() }
        needsScheduling = true
        currentTime = min(max(0, time), duration)
        isPlaying = false
        if wasPlaying { play() }
    }

    /// While the separate guitars play instead of the guitar track, `.guitar` is the level of all of
    /// them together, on top of each one's own.
    func setVolume(_ volume: Float, for instrument: InstrumentStem) {
        volumes[instrument] = min(max(volume, 0), 1)
        for (stem, player) in players where stem == instrument || (instrument == .guitar && stem.isGuitarPart) {
            player.volume = audibleVolume(of: stem)
        }
    }

    func setMuted(_ muted: Bool, for instrument: InstrumentStem) {
        if muted { mutedStems.insert(instrument) } else { mutedStems.remove(instrument) }
        players[instrument]?.volume = audibleVolume(of: instrument)
    }

    func setDucked(_ ducked: Bool, for instrument: InstrumentStem) {
        guard duckedStems.contains(instrument) != ducked else { return }
        if ducked { duckedStems.insert(instrument) } else { duckedStems.remove(instrument) }
        players[instrument]?.volume = audibleVolume(of: instrument)
    }

    private func audibleVolume(of instrument: InstrumentStem) -> Float {
        if mutedStems.contains(instrument) || duckedStems.contains(instrument) { return 0 }
        return volume(for: instrument) * (instrument.isGuitarPart ? volume(for: .guitar) : 1)
    }

    func volume(for instrument: InstrumentStem) -> Float {
        volumes[instrument] ?? 1
    }

    private func scheduleAll(from time: TimeInterval) {
        for (instrument, player) in players {
            guard let file = files[instrument] else { continue }
            let sampleRate = file.processingFormat.sampleRate
            let requestedFrame = AVAudioFramePosition(time * sampleRate)
            let startFrame = min(max(0, requestedFrame), file.length)
            let remainingFrames = file.length - startFrame
            guard remainingFrames > 0 else { continue }
            let frameCount = AVAudioFrameCount(min(remainingFrames, AVAudioFramePosition(UInt32.max)))
            player.volume = audibleVolume(of: instrument)
            player.scheduleSegment(file, startingFrame: startFrame, frameCount: frameCount, at: nil)
        }
    }

    private func detachPlayers() {
        for player in players.values { engine.detach(player) }
        players.removeAll()
        duration = 0
    }
}
