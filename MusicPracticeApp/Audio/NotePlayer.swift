import AVFoundation
import Combine
import Foundation
import UIKit
import os

/// Seconds on the host clock (`mach_absolute_time`), the clock Core Audio stamps its render
/// callbacks with, so notes can be scheduled for an exact moment from the main thread.
enum HostClock {
    private static let secondsPerTick: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1_000_000_000
    }()

    static var now: TimeInterval { seconds(mach_absolute_time()) }

    static func seconds(_ hostTime: UInt64) -> TimeInterval { Double(hostTime) * secondsPerTick }
}

/// Plays guitar notes with `GuitarSynth`: single plucks, strummed chords and the generated
/// guitar part. One engine for the whole app; it starts with the first note and pauses once the
/// last one has faded, so the audio hardware can rest.
@MainActor
final class NotePlayer {
    static let shared = NotePlayer()

    private let engine = AVAudioEngine()
    private var bridge: SynthBridge?
    private var nextID = 0
    private var backgroundWatch: AnyCancellable?
    private var lastCommand: TimeInterval = 0
    private let restAlarm = Alarm()
    /// The engine stays on for this long after the last note was asked for, so notes tapped one
    /// after another all start instantly.
    private static let restDelay: TimeInterval = 5

    private init() {
        _ = HostClock.now   // sets up the clock conversion here, not on the audio thread
        let output = engine.mainMixerNode.outputFormat(forBus: 0)
        let sampleRate = output.sampleRate > 0 ? output.sampleRate : 48_000
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        let bridge = SynthBridge(sampleRate: sampleRate)
        let source = Self.makeSource(format: format, bridge: bridge)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        self.bridge = bridge
        // iOS silences the app when it leaves the screen; the next note starts the engine again.
        backgroundWatch = NotificationCenter.default
            .publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.engine.pause() }
    }

    /// The render callback runs on the real-time audio thread, so it is built outside the main
    /// actor and touches nothing but the bridge.
    private nonisolated static func makeSource(format: AVAudioFormat, bridge: SynthBridge) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { isSilence, timestamp, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard let channel = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let stamp = timestamp.pointee
            let hostTime: UInt64? = stamp.mFlags.contains(.hostTimeValid) ? stamp.mHostTime : nil
            bridge.render(into: channel, frames: Int(frameCount), hostTime: hostTime)
            if buffers.count > 1 {
                for index in 1..<buffers.count {
                    buffers[index].mData?.copyMemory(from: channel, byteCount: Int(frameCount) * MemoryLayout<Float>.size)
                }
            }
            isSilence.pointee = ObjCBool(bridge.isSilent)
            return noErr
        }
    }

    /// Plucks a note now, or at a host-clock time, and lets it ring until `duration` has passed
    /// (or naturally, when nil). Returns an id for `release(_:)`.
    /// `string`: 0 = low E ... 5 = high E. A new note on a string stops the one ringing there.
    @discardableResult
    func pluck(midi: Int, string: Int? = nil, velocity: Float = 0.8,
               at time: TimeInterval? = nil, duration: TimeInterval? = nil) -> Int {
        nextID &+= 1
        let id = nextID
        send(.pluck(id: id, midi: midi, string: string, velocity: velocity), at: time)
        if let duration {
            send(.release(id: id), at: (time ?? HostClock.now) + max(duration, 0.02))
        }
        return id
    }

    /// Hands a command straight to the synth, for now or for a host-clock time.
    func perform(_ command: GuitarSynth.Command, at time: TimeInterval) { send(command, at: time) }

    /// Damps a note the way lifting the fretting finger does.
    func release(_ id: Int, at time: TimeInterval? = nil) {
        send(.release(id: id), at: time)
    }

    /// Strums the notes in the order given (low to high for a downstroke).
    func strum(_ notes: [(midi: Int, string: Int)], velocity: Float = 0.78, spread: TimeInterval = 0.022) {
        let start = HostClock.now + 0.01
        for (index, note) in notes.enumerated() {
            pluck(midi: note.midi, string: note.string, velocity: max(0.3, velocity - Float(index) * 0.02),
                  at: start + Double(index) * spread)
        }
    }

    /// Quickly damps every note and cancels anything scheduled.
    func stopAll() {
        guard engine.isRunning else { return }
        bridge?.post(.stopAll, at: nil)
    }

    private func send(_ command: GuitarSynth.Command, at time: TimeInterval?) {
        guard let bridge else { return }
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { return }   // sound is a nice-to-have
            // Anything left over from before the engine stopped would play late; drop it.
            bridge.post(.stopAll, at: nil)
            restWhenQuiet()
        }
        bridge.post(command, at: time)
        lastCommand = HostClock.now
    }

    /// Pauses the engine once no note has been asked for in a while and the last one has faded.
    private func restWhenQuiet(checkingIn delay: TimeInterval? = nil) {
        restAlarm.set(in: delay ?? Self.restDelay) { [weak self] in
            guard let self, self.engine.isRunning else { return }
            let idle = HostClock.now - self.lastCommand
            if idle < Self.restDelay {
                self.restWhenQuiet(checkingIn: Self.restDelay - idle)
            } else if self.bridge?.isQuiet == true {
                self.engine.pause()
            } else {
                self.restWhenQuiet(checkingIn: 1)   // the last note is still ringing
            }
        }
    }
}

/// Carries note commands from the main thread to the audio thread. The render callback never
/// waits for the main thread: it only tries the lock and otherwise collects the commands on its
/// next call a few milliseconds later. Each command keeps its host-clock time, so a late pick-up
/// doesn't make it late.
private final class SynthBridge: @unchecked Sendable {
    private struct Message {
        var command: GuitarSynth.Command
        /// Host-clock seconds when it should happen; 0 = as soon as possible.
        var time: TimeInterval
    }

    private let synth: GuitarSynth
    private let sampleRate: Double
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let inbox: UnsafeMutablePointer<Message>
    private let capacity = 1024
    private var count = 0
    /// The synth had nothing sounding or waiting when it last picked up commands.
    private var wasSilent = true
    /// Audio thread only: when the synth's first sample was heard, going by the last buffers.
    private var origin: TimeInterval?

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        synth = GuitarSynth(sampleRate: sampleRate, seed: mach_absolute_time() | 1)
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        inbox = .allocate(capacity: capacity)
        inbox.initialize(repeating: Message(command: .stopAll, time: 0), count: capacity)
    }

    deinit {
        inbox.deinitialize(count: capacity)
        inbox.deallocate()
        lock.deinitialize(count: 1)
        lock.deallocate()
    }

    /// Main thread.
    func post(_ command: GuitarSynth.Command, at time: TimeInterval?) {
        os_unfair_lock_lock(lock)
        if count < capacity {
            inbox[count] = Message(command: command, time: time ?? 0)
            count += 1
            wasSilent = false
        }
        os_unfair_lock_unlock(lock)
    }

    /// Main thread. True once every note has faded and nothing is waiting to be played.
    var isQuiet: Bool {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return count == 0 && wasSilent
    }

    /// Audio thread only, like everything below.
    var isSilent: Bool { synth.isSilent }

    func render(into output: UnsafeMutablePointer<Float>, frames: Int, hostTime: UInt64?) {
        keepTime(hostTime)
        if os_unfair_lock_trylock(lock) {
            if count > 0 {
                let bufferStart: TimeInterval
                if let hostTime {
                    bufferStart = HostClock.seconds(hostTime)
                } else {
                    bufferStart = HostClock.now
                }
                for index in 0..<count {
                    let message = inbox[index]
                    if message.time > 0 {
                        let offset = Int64(((message.time - bufferStart) * sampleRate).rounded())
                        synth.schedule(message.command, at: synth.sampleTime + offset)
                    } else {
                        synth.schedule(message.command)
                    }
                }
                count = 0
            }
            wasSilent = synth.isSilent
            os_unfair_lock_unlock(lock)
        }
        synth.render(into: output, count: frames)
    }

    /// A phone that is too busy for a moment leaves out a stretch of sound. The notes already lined up
    /// would then all come late by it while the ones after them come on time, which sounds like a rush.
    /// So they move up by what was left out.
    private func keepTime(_ hostTime: UInt64?) {
        guard let hostTime else { return }
        let now = HostClock.seconds(hostTime) - Double(synth.sampleTime) / sampleRate
        if let origin {
            let leftOut = now - origin
            // More than a second is a new start of the engine, not a hiccup.
            if leftOut > 0.002, leftOut < 1 { synth.catchUp(Int64((leftOut * sampleRate).rounded())) }
            // Buffers can come in twos and threes with the same time; the latest is the real one.
            if leftOut < 0, leftOut > -1 { return }
        }
        origin = now
    }
}
