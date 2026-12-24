import AVFoundation
import Combine
import Foundation

/// Plays the separated tracks of a song, exactly in step with each other and with the clock.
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

    /// The song's way through time: it is at `place` at `moment` (system uptime) and moves on from there.
    private struct Line {
        var place: TimeInterval
        var moment: TimeInterval
        var speed: Double

        func place(at time: TimeInterval) -> TimeInterval { place + (time - moment) * speed }
    }

    private let engine = AVAudioEngine()
    private let feeder = TrackFeeder()
    /// The speeds at the outlets of the mixer: 0 goes straight to the loudspeaker, 1 and 2 through a stretcher,
    /// which changes the speed and keeps the pitch. There are two so that a new speed can begin at one while the
    /// old one still sounds from the other.
    private var speeds: [Float] = [1, 0, 0]
    /// The outlet for `line`, and the one that was heard before it.
    private var outlet = 0, outletBefore = 0
    /// What is heard from its moment on.
    private var line = Line(place: 0, moment: 0, speed: 1)
    /// What is heard until then, when the song goes on from there (at another speed).
    private var lineBefore: Line?

    private var volumes: [InstrumentStem: Float] = [:]
    private var mutedStems: Set<InstrumentStem> = []
    /// Silenced for a moment by the practice screen, whatever the player has set.
    private var duckedStems: Set<InstrumentStem> = []
    /// Turns the engine off a moment after the tracks stop, so pausing and playing on is instant.
    private let restAlarm = Alarm()
    private static let restDelay: TimeInterval = 2
    /// Lets the next change of speed wait for the last one.
    private let speedAlarm = Alarm()
    /// Seconds of sound the audio hardware takes at a time.
    private var hardwareBuffer: TimeInterval = 0.023
    private var changeWatch: AnyCancellable?

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        _ = HostClock.now   // sets up the clock conversion here, not on the audio thread
        for source in Self.makeSources(feeder) {
            engine.attach(source)
            engine.connect(source, to: engine.mainMixerNode, format: TrackFeeder.format)
        }
        // iOS stops the engine when headphones come or go. The song goes on from where it is.
        changeWatch = NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange, object: engine)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isPlaying, !self.engine.isRunning else { return }
                self.currentTime = self.livePosition
                self.play()
            }
    }

    /// What leaves the mixer directly, and by way of each stretcher. They keep the feeder, so that the mixer is
    /// there for as long as the audio thread may ask for sound.
    private nonisolated static func makeSources(_ feeder: TrackFeeder) -> [AVAudioSourceNode] {
        let mixer = feeder.mixer
        let direct = makeSource { left, right, frames, moment in
            withExtendedLifetime(feeder) { track_mixer_render(mixer, 0, left, right, frames, moment, 1) }
        }
        return [direct] + feeder.stretchers.map { stretcher in
            makeSource { left, right, frames, moment in
                withExtendedLifetime(feeder) { track_stretcher_render(stretcher, left, right, frames, moment) }
            }
        }
    }

    /// `render` runs on the real-time audio thread, so all of this is built outside the main actor and touches
    /// nothing but the mixer and the stretchers.
    private nonisolated static func makeSource(
        _ render: @escaping (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, Int32, TimeInterval) -> Bool
    ) -> AVAudioSourceNode {
        AVAudioSourceNode(format: TrackFeeder.format) { isSilence, timestamp, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count == 2, let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let stamp = timestamp.pointee
            let moment = stamp.mFlags.contains(.hostTimeValid) ? HostClock.seconds(stamp.mHostTime) : HostClock.now
            isSilence.pointee = ObjCBool(!render(left, right, Int32(frameCount), moment))
            return noErr
        }
    }

    // MARK: - The clock

    /// The speed at which the song goes on. After `setRate` it takes a moment to change.
    var heardRate: Float { isPlaying ? Float(line.speed) : rate }

    /// The song position right now, computed from the system clock.
    var livePosition: TimeInterval {
        guard isPlaying else { return currentTime }
        return min(duration, place(at: ProcessInfo.processInfo.systemUptime))
    }

    private func place(at time: TimeInterval) -> TimeInterval {
        if time >= line.moment { return line.place(at: time) }
        return lineBefore.map { min(line.place, $0.place(at: time)) } ?? line.place
    }

    /// When (in system-uptime seconds) song position `time` is heard, or nil when not playing.
    func uptime(atPosition time: TimeInterval) -> TimeInterval? {
        guard isPlaying, line.speed > 0 else { return nil }
        return line.moment + (time - line.place) / line.speed
    }

    /// Playing starts, and a jump is heard, this long after it is asked for: time to read the start of every
    /// track and to get it to the loudspeaker. Until then what was playing goes on.
    var startDelay: TimeInterval {
        let way = max(Self.longestWay(rate), isPlaying ? Self.longestWay(speeds[soundingOutlet]) : 0)
        return max(0.08, 2 * hardwareBuffer + 0.03) + way
    }

    /// The outlet that is heard now.
    private var soundingOutlet: Int { ProcessInfo.processInfo.systemUptime >= line.moment ? outlet : outletBefore }

    // MARK: - Loading and playing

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

    func play() { play(at: nil) }

    private func play(at wanted: TimeInterval?) {
        guard !availableStems.isEmpty else { return }
        restAlarm.cancel()
        if !engine.isRunning {
            feeder.reset()
            do { try engine.start() } catch { return }
            hardwareBuffer = AVAudioSession.sharedInstance().ioBufferDuration
        }
        guard let run = feeder.prepare(from: currentTime) else { return }
        // The delay is a little longer than it has to be, so whoever comes a bit late is still in time.
        let soon = ProcessInfo.processInfo.systemUptime + startDelay
        let moment = wanted.map { min(max($0, soon - 0.02), soon + 0.5) } ?? soon
        begin(run, Line(place: currentTime, moment: moment, speed: Double(rate)), after: nil)
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        currentTime = livePosition
        isPlaying = false
        feeder.stop()
        restSoon()
    }

    func stop() {
        currentTime = 0
        isPlaying = false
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

    /// While playing, what is heard goes on until the new place takes over, so a loop has no gap. With `end`,
    /// that is the moment when `end` would have been heard, if there is time for it.
    func seek(to time: TimeInterval, after end: TimeInterval? = nil) {
        let turn = end.flatMap(uptime(atPosition:))
        currentTime = min(max(0, time), duration)
        if isPlaying { play(at: turn) }
    }

    /// Playback speed for the stem mix (0.5x-1.5x in the UI); pitch is preserved. While playing, the song goes
    /// on at the old speed until the new one takes over.
    func setRate(_ newRate: Float) {
        let exact = Self.exact(min(max(newRate, 0.25), 2))
        guard exact != rate, feeder.canChangeSpeed else { return }
        rate = exact
        changeSpeed()
    }

    /// One change at a time: when speeds follow each other quickly, the next one waits until the last is heard
    /// and the way out before it is silent.
    private func changeSpeed() {
        speedAlarm.cancel()
        guard isPlaying, line.speed != Double(rate) else { return }
        let now = ProcessInfo.processInfo.systemUptime, settled = line.moment + 2 * hardwareBuffer
        guard now >= settled else {
            speedAlarm.set(in: settled - now) { [weak self] in self?.changeSpeed() }
            return
        }
        let moment = now + startDelay, place = line.place(at: moment)
        guard let run = feeder.prepare(from: place) else { return }
        begin(run, Line(place: place, moment: moment, speed: Double(rate)), after: line)
    }

    /// Lets the song go on along `new` from its moment on. Whatever is heard now ends there.
    private func begin(_ run: Int32, _ new: Line, after before: Line?) {
        let inUse = Set([outlet, outletBefore])
        outletBefore = soundingOutlet
        outlet = outletForRate()
        line = new
        lineBefore = before
        feeder.play(run, at: new.moment - delay(of: outlet), outlet: outlet)
        for other in inUse where other != outlet { feeder.end(outlet: other, at: new.moment - delay(of: other)) }
    }

    // MARK: - Changing the speed

    /// The outlet for the speed that is set now. A new speed begins at the stretcher that isn't heard.
    private func outletForRate() -> Int {
        if rate == 1 { return 0 }
        // The same speed goes on through the same one.
        if isPlaying, let same = [outlet, outletBefore].first(where: { speeds[$0] == rate }) { return same }
        let free = outletBefore == 1 && isPlaying ? 2 : 1
        speeds[free] = rate
        feeder.setSpeed(Double(rate), ofOutlet: free)
        return free
    }

    /// The nearest speed that a stretcher keeps exactly: 0.9 becomes 0.898, which nobody hears. Between those it
    /// would slip by up to two milliseconds a second.
    private static func exact(_ rate: Float) -> Float {
        let step: Float = rate < 1 ? 128 : 512
        return (rate * step).rounded() / step
    }

    /// How long sound takes from an outlet until it is heard.
    private func delay(of outlet: Int) -> TimeInterval { Self.stretchDelay(speeds[outlet]) }

    private static func stretchDelay(_ rate: Float) -> TimeInterval {
        rate == 1 || rate == 0 ? 0 : track_stretcher_delay(Double(rate), TrackFeeder.format.sampleRate)
    }

    /// The same with all that a stretcher may be ahead.
    private static func longestWay(_ rate: Float) -> TimeInterval {
        rate == 1 || rate == 0 ? 0 : stretchDelay(rate) + track_stretcher_most_ahead(Double(rate), TrackFeeder.format.sampleRate)
    }

    // MARK: - Levels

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

    func volume(for instrument: InstrumentStem) -> Float {
        volumes[instrument] ?? 1
    }

    private func updateLevels() {
        for (index, stem) in availableStems.enumerated() { feeder.setGain(audibleVolume(of: stem), ofTrack: index) }
    }

    private func audibleVolume(of instrument: InstrumentStem) -> Float {
        if mutedStems.contains(instrument) || duckedStems.contains(instrument) { return 0 }
        return volume(for: instrument) * (instrument.isGuitarPart ? volume(for: .guitar) : 1)
    }
}
