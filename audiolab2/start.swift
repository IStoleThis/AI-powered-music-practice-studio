import AVFoundation
import AudioToolbox

setbuf(stdout, nil)
func now() -> Double { ProcessInfo.processInfo.systemUptime }
func seconds(_ host: UInt64) -> Double { AVAudioTime.seconds(forHostTime: host) }
func f(_ x: Double) -> String { x.isNaN ? "-" : String(format: "%.1f", x * 1000) }

/// Bursts of noise at every half second of song, straight from the clock: place = p0 + (t - t0) * speed.
final class Voice {
    let line = UnsafeMutablePointer<Double>.allocate(capacity: 3)
    let log = UnsafeMutablePointer<Double>.allocate(capacity: 3 * 400), logged = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    let channel: Int
    init(_ channel: Int) { self.channel = channel; line[0] = 0; line[1] = 1e18; line[2] = 1; logged.pointee = 0 }
    /// `stretched`: what comes in goes through the time-pitch unit, so time in the block runs at `speed`.
    func node(_ rate: Double, stretched: Bool) -> AVAudioSourceNode {
        let line = self.line, log = self.log, logged = self.logged, channel = self.channel
        return AVAudioSourceNode(format: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!) { _, stamp, count, list -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(list), host = seconds(stamp.pointee.mHostTime), n = Int(count)
            if logged.pointee < 400 { let k = logged.pointee * 3; log[k] = stamp.pointee.mSampleTime; log[k + 1] = host; log[k + 2] = Double(n); logged.pointee += 1 }
            for b in buffers { memset(b.mData, 0, Int(b.mDataByteSize)) }
            let out = buffers[channel].mData!.assumingMemoryBound(to: Float.self)
            for i in 0..<n {
                let t = host + Double(i) / rate / (stretched ? line[2] : 1), p = line[0] + (t - line[1]) * line[2]
                if t >= line[1], p.truncatingRemainder(dividingBy: 0.5) < 0.03 { out[i] = Float.random(in: -0.4...0.4) }
            }
            return noErr
        }
    }
}

final class Rig {
    let engine = AVAudioEngine(), pitch = AVAudioUnitTimePitch(), band = Voice(0), ideal = Voice(1), lock = NSLock()
    var heard: [(Double, [Float], [Float])] = []
    let source: AVAudioSourceNode, rate: Double
    init(rate S: Double = 44_100, through: Bool = true, buffer: UInt32 = 1024) throws {
#if os(macOS)
        var size = buffer
        AudioUnitSetProperty(engine.outputNode.audioUnit!, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &size, 4)
#else
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(Double(buffer) / 44_100)
        try? AVAudioSession.sharedInstance().setActive(true)
#endif
        rate = engine.mainMixerNode.outputFormat(forBus: 0).sampleRate
        source = band.node(S, stretched: through)
        let format = AVAudioFormat(standardFormatWithSampleRate: S, channels: 2)!, reference = ideal.node(rate, stretched: false)
        engine.attach(source); engine.attach(pitch); engine.attach(reference)
        if through { engine.connect(source, to: pitch, format: format); engine.connect(pitch, to: engine.mainMixerNode, format: format) }
        else { engine.connect(source, to: engine.mainMixerNode, format: format) }
        engine.connect(reference, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!)
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, time in
            let n = Int(buffer.frameLength), a = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: n)), b = Array(UnsafeBufferPointer(start: buffer.floatChannelData![1], count: n))
            guard let self else { return }
            self.lock.lock(); self.heard.append((seconds(time.hostTime), a, b)); self.lock.unlock()
        }
    }
    func set(_ speed: Float, bypass: Bool = false, overlap: Float? = nil) {
        pitch.rate = speed; pitch.bypass = bypass; pitch.overlap = overlap ?? (speed < 1 ? 32 : 8)
    }
    /// How much later the band's bursts are heard than the ideal ones.
    func measure(_ speed: Double) -> String {
        let t0 = now() + 0.2
        for v in [band, ideal] { v.line[1] = 1e18; v.line[0] = 0; v.line[2] = speed; v.line[1] = t0 }
        lock.lock(); heard = []; lock.unlock()
        Thread.sleep(forTimeInterval: 0.35 + 1.7 / speed)
        lock.lock(); defer { lock.unlock() }
        return (0..<3).map { k -> String in
            let t = t0 + (0.5 * Double(k) + 0.015) / speed
            var s = (0.0, 0.0), m = (0.0, 0.0)
            for (start, a, b) in heard { for i in a.indices {
                let at = start + Double(i) / rate - t; guard abs(at) < 0.24 / speed else { continue }
                let x = Double(a[i] * a[i]), y = Double(b[i] * b[i]); s.0 += x; m.0 += at * x; s.1 += y; m.1 += at * y
            } }
            return s.0 > 1e-3 && s.1 > 1e-3 ? f(m.0 / s.0 - m.1 / s.1) : "-"
        }.joined(separator: " ")
    }
    func pulls(_ count: Int) -> String {
        let first = band.log[1], ref = ideal.log[1]
        return (0..<min(count, band.logged.pointee)).map { "\(Int(band.log[3 * $0]))@\(f(band.log[3 * $0 + 1] - first)):\(Int(band.log[3 * $0 + 2]))" }.joined(separator: " ") + " | first block of the direct one \(f(ref - first)) ms later"
    }
}
func run(_ name: String, _ body: () throws -> Void) { do { try body() } catch { print("LAB \(name) \(error)") } }
func says(_ r: Rig) -> String {
    "unit latency \(f(r.pitch.latency)) / \(f(r.pitch.auAudioUnit.latency)), source to ear \(f(r.source.outputPresentationLatency)), unit to ear \(f(r.pitch.outputPresentationLatency)), hardware \(f(r.engine.outputNode.presentationLatency)) ms, \(Int(r.rate)) Hz"
}
run("direct") { let r = try Rig(through: false); try r.engine.start(); Thread.sleep(forTimeInterval: 0.3); print("LAB straight into the mixer: later by", r.measure(1), "ms;", r.pulls(3), says(r)) }
run("bypass") { let r = try Rig(); r.set(1, bypass: true); try r.engine.start(); Thread.sleep(forTimeInterval: 0.3); print("LAB through the unit, bypassed: later by", r.measure(1), "ms;", r.pulls(4), says(r)) }
for speed in [Float(0.5), 0.6, 0.75, 0.9, 1, 1.25, 1.5] {
    run("fresh") { let r = try Rig(); r.set(speed); try r.engine.start(); Thread.sleep(forTimeInterval: 0.5); print("LAB fresh at \(speed): later by", r.measure(Double(speed)), "ms;", says(r)) }
}
run("overlap") { let r = try Rig(); r.set(0.75, overlap: 8); try r.engine.start(); Thread.sleep(forTimeInterval: 0.5); print("LAB fresh at 0.75, overlap 8: later by", r.measure(0.75), "ms;", says(r)) }
run("changes") {
    let r = try Rig(); r.set(1, bypass: true); try r.engine.start(); Thread.sleep(forTimeInterval: 0.3)
    for speed in [Float(0.75), 0.5, 0.75, 1.25, 1, 0.75] {
        r.pitch.reset()
        r.set(speed)
        Thread.sleep(forTimeInterval: 0.6)
        print("LAB then \(speed) after a reset: later by", r.measure(Double(speed)), "ms")
    }
}
// No news for a while, then sound again: does the unit fall asleep?
run("silence") {
    let r = try Rig(); r.set(0.75); try r.engine.start(); Thread.sleep(forTimeInterval: 3)
    print("LAB 0.75 after three seconds of silence: later by", r.measure(0.75), "ms")
    r.engine.pause(); Thread.sleep(forTimeInterval: 1); try r.engine.start(); Thread.sleep(forTimeInterval: 0.3)
    print("LAB 0.75 after the engine paused: later by", r.measure(0.75), "ms")
}
