import AVFoundation
import AudioToolbox
import Foundation

/// Plays the separated tracks of a song, exactly in step.
///
/// The tracks come from a single source, `TrackMixer`, which reads all of them from the same place in the
/// song. A player for each track can't do that: iOS takes up to a fortieth of a second to start one, one
/// after the other, so of six tracks the last came in a tenth of a second behind the first. That is an echo.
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
    private(set) var rate: Float = 1

    private let engine = AVAudioEngine()
    private let feeder = TrackFeeder()
    /// The mixed tracks pass through one time-pitch unit, so speed changes keep the original pitch.
    private let timePitch = AVAudioUnitTimePitch()
    private var volumes: [InstrumentStem: Float] = [:]
    private var mutedStems: Set<InstrumentStem> = []
    /// Silenced for a moment by the practice screen, whatever the player has set.
    private var duckedStems: Set<InstrumentStem> = []
    private var playbackAnchor: TimeInterval = 0
    private var uptimeAnchor: TimeInterval = 0
    /// Turns the engine off a moment after the tracks stop, so pausing and playing on is instant.
    private let restAlarm = Alarm()
    private static let restDelay: TimeInterval = 2
    /// Lines the sound up with the clock again once the speed has settled.
    private let speedAlarm = Alarm()
    private static let speedDelay: TimeInterval = 0.15
    /// Seconds of sound the audio hardware takes at a time.
    private var hardwareBuffer: TimeInterval = 0.023

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        let source = Self.makeSource(feeder)
        engine.attach(source)
        engine.attach(timePitch)
        engine.connect(source, to: timePitch, format: TrackFeeder.format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: TrackFeeder.format)
        timePitch.bypass = true
    }

    /// The render callback runs on the real-time audio thread, so it is built outside the main actor and
    /// touches nothing but the mixer.
    private nonisolated static func makeSource(_ feeder: TrackFeeder) -> AVAudioSourceNode {
        _ = HostClock.now   // sets up the clock conversion here, not on the audio thread
        let mixer = feeder.mixer
        return AVAudioSourceNode(format: TrackFeeder.format) { isSilence, timestamp, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count == 2, let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let stamp = timestamp.pointee
            let moment = stamp.mFlags.contains(.hostTimeValid) ? HostClock.seconds(stamp.mHostTime) : .nan
            isSilence.pointee = ObjCBool(!track_mixer_render(mixer, left, right, Int32(frameCount), moment))
            return noErr
        }
    }

    /// Playing starts, and a jump is heard, this long after it is asked for: time to read the start of every
    /// track and to get it to the audio hardware. Until then what was playing goes on.
    var startDelay: TimeInterval { max(0.08, 2 * hardwareBuffer + 0.03) + max(0, lag) }

    /// The time-pitch unit looks this many seconds into the song around each moment. So slowed down, sound
    /// comes out a little later than its place in the song would have it, and faster a little earlier.
    private var lag: TimeInterval {
        timePitch.bypass ? 0 : 1536 / TrackFeeder.format.sampleRate * (1 / Double(rate) - 1)
    }

    /// Playback speed for the stem mix (0.5x-1.5x in the UI); pitch is preserved.
    func setRate(_ newRate: Float) {
        let bounded = min(max(newRate, 0.25), 2)
        guard bounded != rate else { return }
        if isPlaying {
            // Re-anchor the clock so the position stays continuous across the change.
            let now = ProcessInfo.processInfo.systemUptime
            playbackAnchor = livePosition
            uptimeAnchor = max(now, uptimeAnchor)
            speedAlarm.set(in: Self.speedDelay) { [weak self] in self?.lineUp() }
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
        volumes.removeAll()
        mutedStems.removeAll()
        duckedStems.removeAll()
        availableStems = []
        duration = 0
        let found = InstrumentStem.allCases.filter { stems[$0] != nil }
        duration = try feeder.load(found.compactMap { stems[$0] })
        availableStems = found
        // Sets everything up so the first play starts quickly, without turning the engine on yet.
        if !found.isEmpty { engine.prepare() }
    }

    func play() {
        guard !availableStems.isEmpty else { return }
        restAlarm.cancel()
        if !engine.isRunning {
            feeder.reset()
            do { try engine.start() } catch { return }
            hardwareBuffer = AVAudioSession.sharedInstance().ioBufferDuration
        }
        // The clock is anchored to the moment the sound starts (not to now), so the reported position
        // matches what is actually heard.
        let start = ProcessInfo.processInfo.systemUptime + startDelay
        setOff(from: currentTime, at: start)
        playbackAnchor = currentTime
        uptimeAnchor = start
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        currentTime = livePosition
        isPlaying = false
        speedAlarm.cancel()
        feeder.stop()
        restSoon()
    }

    func stop() {
        currentTime = 0
        playbackAnchor = 0
        isPlaying = false
        speedAlarm.cancel()
        feeder.stop()
        restSoon()
    }

    /// Turns the audio hardware off until the next play.
    func rest() {
        restAlarm.cancel()
        guard engine.isRunning, !isPlaying else { return }
        engine.pause()
    }

    private func restSoon() {
        guard engine.isRunning else { return }
        restAlarm.set(in: Self.restDelay) { [weak self] in self?.rest() }
    }

    /// While playing, what is heard goes on until the new place takes over, so a loop has no gap.
    func seek(to time: TimeInterval) {
        currentTime = min(max(0, time), duration)
        if isPlaying { play() }
    }

    /// Has song position `time` heard at `moment` (system uptime).
    private func setOff(from time: TimeInterval, at moment: TimeInterval) {
        speedAlarm.cancel()
        feeder.play(from: time, at: moment - lag, speed: Double(rate))
    }

    /// Puts the sound where the clock says it is, without moving the clock.
    private func lineUp() {
        guard isPlaying, engine.isRunning else { return }
        let moment = max(uptimeAnchor, ProcessInfo.processInfo.systemUptime + startDelay)
        setOff(from: playbackAnchor + (moment - uptimeAnchor) * Double(rate), at: moment)
    }

    /// While the separate guitars play instead of the guitar track, `.guitar` is the level of all of
    /// them together, on top of each one's own.
    func setVolume(_ volume: Float, for instrument: InstrumentStem) {
        volumes[instrument] = min(max(volume, 0), 1)
        updateLevels()
    }

    func setMuted(_ muted: Bool, for instrument: InstrumentStem) {
        if muted { mutedStems.insert(instrument) } else { mutedStems.remove(instrument) }
        updateLevels()
    }

    func setDucked(_ ducked: Bool, for instrument: InstrumentStem) {
        guard duckedStems.contains(instrument) != ducked else { return }
        if ducked { duckedStems.insert(instrument) } else { duckedStems.remove(instrument) }
        updateLevels()
    }

    private func updateLevels() {
        for (index, stem) in availableStems.enumerated() { feeder.setGain(audibleVolume(of: stem), ofTrack: index) }
    }

    private func audibleVolume(of instrument: InstrumentStem) -> Float {
        if mutedStems.contains(instrument) || duckedStems.contains(instrument) { return 0 }
        return volume(for: instrument) * (instrument.isGuitarPart ? volume(for: .guitar) : 1)
    }

    func volume(for instrument: InstrumentStem) -> Float {
        volumes[instrument] ?? 1
    }
}
