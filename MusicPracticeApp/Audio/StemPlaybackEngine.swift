import AVFoundation
import AudioToolbox
import Combine
import Foundation

/// Synchronized multi-track playback for stems produced by an on-device separator.
@MainActor
final class StemPlaybackEngine: ObservableObject {
    @Published private(set) var availableStems: [InstrumentStem] = []
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var currentTime: TimeInterval = 0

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
    private var soloStem: InstrumentStem?
    /// The players are at `playbackAnchor` in the song when the system uptime is `uptimeAnchor`.
    private var playbackAnchor: TimeInterval = 0
    private var uptimeAnchor: TimeInterval = 0
    /// Where in the song playing last started.
    private var startPosition: TimeInterval = 0
    /// Time between the players and the listener. The time-pitch unit holds back about 0.1 s
    /// of sound, also while it is bypassed, and wireless headphones add a delay of their own.
    private var latency: TimeInterval = 0
    private var needsScheduling = true
    private var progressTimer: Timer?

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

    /// Position in the song of the sound that is heard at this moment. `currentTime` is the
    /// same clock, refreshed on a timer.
    var position: TimeInterval {
        guard isPlaying else { return currentTime }
        return min(duration, max(startPosition, playerPosition - latency * Double(rate)))
    }

    private var playerPosition: TimeInterval {
        playbackAnchor + max(0, ProcessInfo.processInfo.systemUptime - uptimeAnchor) * Double(rate)
    }

    private func updateLatency() {
        latency = timePitch.auAudioUnit.latency + Self.outputLatency
    }

    /// Delay of the current speaker or headphones. Bluetooth adds the most.
    static var outputLatency: TimeInterval {
        let latency = AVAudioSession.sharedInstance().outputLatency
        return latency.isFinite ? min(max(0, latency), 0.5) : 0
    }

    /// Playback speed for the stem mix (0.5x-1.5x in the UI); pitch is preserved.
    func setRate(_ newRate: Float) {
        let bounded = min(max(newRate, 0.25), 2)
        if isPlaying {
            // Re-anchor the clock so the position stays continuous across the change. Right
            // after play() the sound may still be about to start, at an anchor just ahead.
            playbackAnchor = playerPosition
            uptimeAnchor = max(uptimeAnchor, ProcessInfo.processInfo.systemUptime)
        }
        rate = bounded
        timePitch.rate = bounded
        timePitch.bypass = abs(bounded - 1) < 0.001
        updateLatency()
    }

    /// Loads the supplied stem files. Missing stems are allowed; only supplied stems appear.
    func load(stems: [InstrumentStem: URL]) throws {
        stop()
        if engine.isRunning { engine.stop() }
        detachPlayers()
        files.removeAll()
        volumes.removeAll()
        mutedStems.removeAll()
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
        if !players.isEmpty && !engine.isRunning { try engine.start() }
    }

    func play() {
        guard !players.isEmpty else { return }
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        if needsScheduling {
            scheduleAll(from: currentTime)
            needsScheduling = false
        }
        // A moment ahead, so that every player is ready to start on the same sample.
        let start = ProcessInfo.processInfo.systemUptime + 0.08
        let startTime = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start))
        players.values.forEach { $0.play(at: startTime) }
        playbackAnchor = currentTime
        uptimeAnchor = start
        startPosition = currentTime
        updateLatency()
        isPlaying = true
        startProgressTimer()
    }

    func pause() {
        guard isPlaying else { return }
        currentTime = position
        // Stopped rather than paused: what was still on its way to the listener is played again.
        players.values.forEach { $0.stop() }
        needsScheduling = true
        isPlaying = false
        progressTimer?.invalidate()
    }

    func stop() {
        players.values.forEach { $0.stop() }
        progressTimer?.invalidate()
        needsScheduling = true
        currentTime = 0
        playbackAnchor = 0
        isPlaying = false
    }

    func seek(to time: TimeInterval) {
        let wasPlaying = isPlaying
        players.values.forEach { $0.stop() }
        needsScheduling = true
        currentTime = min(max(0, time), duration)
        isPlaying = false
        if wasPlaying { play() }
    }

    func setVolume(_ volume: Float, for instrument: InstrumentStem) {
        volumes[instrument] = min(max(volume, 0), 1)
        players[instrument]?.volume = outputVolume(of: instrument)
    }

    func setMuted(_ muted: Bool, for instrument: InstrumentStem) {
        if muted { mutedStems.insert(instrument) } else { mutedStems.remove(instrument) }
        players[instrument]?.volume = outputVolume(of: instrument)
    }

    /// Plays one stem on its own at full level. The mixer's levels and mutes are kept and
    /// apply again when this is nil.
    func setSolo(_ instrument: InstrumentStem?) {
        soloStem = instrument
        for (stem, player) in players { player.volume = outputVolume(of: stem) }
    }

    private func outputVolume(of instrument: InstrumentStem) -> Float {
        if let soloStem { return instrument == soloStem ? 1 : 0 }
        return mutedStems.contains(instrument) ? 0 : (volumes[instrument] ?? 1)
    }

    func volume(for instrument: InstrumentStem) -> Float {
        volumes[instrument] ?? 1
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }
                self.currentTime = self.position
                if self.currentTime >= self.duration {
                    self.players.values.forEach { $0.stop() }
                    self.needsScheduling = true
                    self.isPlaying = false
                    self.progressTimer?.invalidate()
                }
            }
        }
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
            player.volume = outputVolume(of: instrument)
            player.scheduleSegment(file, startingFrame: startFrame, frameCount: frameCount, at: nil)
        }
    }

    private func detachPlayers() {
        for player in players.values { engine.detach(player) }
        players.removeAll()
        duration = 0
    }
}
