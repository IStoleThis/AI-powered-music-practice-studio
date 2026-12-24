import AVFoundation
import AudioToolbox

// Temporary: the app's own playback engine on a Mac's sound card.
setbuf(stdout, nil)
enum HostClock {
    static var now: TimeInterval { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }
    static func seconds(_ host: UInt64) -> TimeInterval { AVAudioTime.seconds(forHostTime: host) }
}
func uptime() -> Double { ProcessInfo.processInfo.systemUptime }
func f(_ x: Double) -> String { x.isNaN ? "-" : String(format: "%.1f", x) }
func rest(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

let folder = FileManager.default.temporaryDirectory
/// Short bursts of noise twice a second, or a steady tone, of 12 seconds.
func write(_ name: String, rate: Double, channels: AVAudioChannelCount, aac: Bool = false, tone: Bool = false) throws -> URL {
    let url = folder.appendingPathComponent(name)
    try? FileManager.default.removeItem(at: url)
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
    let settings: [String: Any] = aac
        ? [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels, AVEncoderBitRateKey: 128_000]
        : format.settings
    let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    let count = Int(12 * rate), buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
    buffer.frameLength = AVAudioFrameCount(count)
    var seed: UInt32 = 5
    for i in 0..<count {
        let t = Double(i) / rate, inside = t.truncatingRemainder(dividingBy: 0.5)
        seed = seed &* 1_664_525 &+ 1_013_904_223
        let noise = Float(seed >> 8) / Float(1 << 23) - 1
        let x: Float = tone ? 0.2 * Float(sin(2 * .pi * 440 * t)) : inside < 0.03 ? 0.4 * noise : 0
        for c in 0..<Int(channels) { buffer.floatChannelData![c][i] = c == 0 ? x : 0 }
    }
    try file.write(from: buffer)
    return url
}

/// The song as it should sound, played straight from the clock into the right channel. The tracks only sound
/// in the left one.
final class Ideal: @unchecked Sendable {
    let line = UnsafeMutablePointer<Double>.allocate(capacity: 4)   // place, moment, speed, on
    init() { for i in 0..<4 { line[i] = 0 } }
    func node(_ rate: Double) -> AVAudioSourceNode {
        let line = self.line
        return AVAudioSourceNode(format: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!) { _, stamp, count, list -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(list), host = HostClock.seconds(stamp.pointee.mHostTime)
            let left = buffers[0].mData!.assumingMemoryBound(to: Float.self), right = buffers[1].mData!.assumingMemoryBound(to: Float.self)
            for i in 0..<Int(count) {
                left[i] = 0
                let t = host + Double(i) / rate, p = line[0] + (t - line[1]) * line[2]
                right[i] = line[3] > 0 && t >= line[1] && p.truncatingRemainder(dividingBy: 0.5) < 0.03 ? Float.random(in: -0.4...0.4) : 0
            }
            return noErr
        }
    }
}

@MainActor final class Ears {
    private nonisolated(unsafe) var heard: [(Double, [Float], [Float])] = []
    private let lock = NSLock()
    let rate: Double, ideal = Ideal()
    init(_ engine: AVAudioEngine) {
        rate = engine.mainMixerNode.outputFormat(forBus: 0).sampleRate
        let node = ideal.node(rate)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!)
        let rate = self.rate
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, time in
            let n = Int(buffer.frameLength)
            self?.add(HostClock.seconds(time.hostTime) - 4096 / rate, Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: n)),
                      Array(UnsafeBufferPointer(start: buffer.floatChannelData![1], count: n)))
        }
    }
    nonisolated func add(_ t: Double, _ a: [Float], _ b: [Float]) { lock.lock(); heard.append((t, a, b)); lock.unlock() }
    func clear() { lock.lock(); heard = []; lock.unlock() }
    func follow(_ player: StemPlaybackEngine) {
        ideal.line[0] = player.playbackAnchor; ideal.line[1] = player.uptimeAnchor; ideal.line[2] = Double(player.rate); ideal.line[3] = player.isPlaying ? 1 : 0
    }
    /// How much later the tracks sound than they should around `t`, in ms.
    func offset(around t: Double, reach: Double = 0.13) -> Double {
        lock.lock(); defer { lock.unlock() }
        var sums = (0.0, 0.0), moments = (0.0, 0.0)
        for (start, a, b) in heard where start < t + reach && start + Double(a.count) / rate > t - reach {
            for i in a.indices {
                let at = start + Double(i) / rate - t
                guard abs(at) < reach else { continue }
                let x = Double(a[i] * a[i]), y = Double(b[i] * b[i])
                sums.0 += x; moments.0 += at * x; sums.1 += y; moments.1 += at * y
            }
        }
        return sums.0 > 1e-3 && sums.1 > 1e-3 ? (moments.0 / sums.0 - moments.1 / sums.1) * 1000 : .nan
    }
    func samples(from a: Double, to b: Double) -> [(Double, Float)] {
        lock.lock(); defer { lock.unlock() }
        return heard.flatMap { start, data, _ in data.enumerated().map { (start + Double($0.offset) / rate, $0.element) } }.filter { $0.0 >= a && $0.0 < b }
    }
}

@MainActor func bursts(_ player: StemPlaybackEngine, _ ears: Ears, from a: Double, to b: Double) -> String {
    // Song places whose bursts are heard between the two moments.
    var out: [Double] = []
    for k in 0..<24 {
        guard let t = player.uptime(atPosition: 0.5 * Double(k) + 0.015), t > a, t < b else { continue }
        out.append(ears.offset(around: t))
    }
    return out.map(f).joined(separator: " ")
}

@MainActor func test() throws {
    let stems: [InstrumentStem] = [.vocals, .guitarPart1, .guitarPart2, .bass, .drums, .other]
    let urls = [try write("a.wav", rate: 44_100, channels: 2), try write("b.wav", rate: 44_100, channels: 2), try write("c.wav", rate: 48_000, channels: 2),
                try write("d.wav", rate: 22_050, channels: 2), try write("e.m4a", rate: 44_100, channels: 2, aac: true), try write("f.wav", rate: 96_000, channels: 2)]
    let kinds = ["44.1 stereo", "44.1 stereo", "48 stereo", "22 stereo", "aac", "96 stereo"]
    let player = StemPlaybackEngine()
    var size = UInt32(1024)
    AudioUnitSetProperty(player.engine.outputNode.audioUnit!, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &size, 4)
    try player.load(stems: Dictionary(uniqueKeysWithValues: zip(stems, urls)))
    let ears = Ears(player.engine)
    print("LAB length \(player.duration), tracks \(player.availableStems.count), sound card \(ears.rate) Hz, start delay \(player.startDelay)")
    // A cold start.
    for turn in 0..<3 {
        let asked = uptime()
        player.play()
        let took = uptime() - asked
        ears.follow(player)
        rest(1.8)
        let first = ears.samples(from: asked, to: asked + 1.5).first { abs($0.1) > 1e-4 }?.0 ?? .nan
        print("LAB start \(turn): the call took \(f(took * 1000)) ms, first sound \(f((first - asked) * 1000)) ms after asking, meant to be \(f((player.uptime(atPosition: 0)! - asked) * 1000)); bursts off by \(bursts(player, ears, from: asked, to: uptime() - 0.3)) ms")
        player.stop()
        if turn == 0 { rest(2.6); print("LAB resting: engine runs \(player.engine.isRunning)") } else { rest(0.3) }
        ears.clear()
    }
    // Each track alone.
    player.play(); ears.follow(player)
    for (index, stem) in stems.enumerated() {
        for other in stems { player.setMuted(other != stem, for: other) }
        rest(0.15)
        let a = uptime()
        rest(1.3)
        print("LAB only \(kinds[index]): off by \(bursts(player, ears, from: a, to: uptime() - 0.25)) ms")
    }
    for stem in stems { player.setMuted(false, for: stem) }
    player.pause(); rest(0.3)
    // Every speed, from standing still, and changed on the way.
    for speed in [Float(0.5), 0.75, 0.9, 1, 1.25, 1.5] {
        player.setRate(speed); player.seek(to: 1.2); ears.clear()
        let a = uptime()
        player.play(); ears.follow(player); rest(speed < 0.6 ? 4.6 : 2.9)
        let still = bursts(player, ears, from: a, to: uptime() - 0.3)
        print("LAB speed \(speed): start delay \(f(player.startDelay * 1000)) ms, bursts off by \(still) ms")
        player.pause(); rest(0.3)
    }
    player.setRate(1); player.seek(to: 0); player.play(); ears.follow(player); rest(0.6)
    for speed in [Float(0.7), 1, 0.5, 1.3, 1] {
        player.setRate(speed); ears.follow(player); rest(0.45); ears.clear()
        let a = uptime(); rest(speed < 0.6 ? 2.4 : 1.7)
        print("LAB changed to \(speed) on the way: bursts off by \(bursts(player, ears, from: a, to: uptime() - 0.25)) ms")
        if player.livePosition > 6 { player.seek(to: 1); ears.follow(player); rest(0.3) }
    }
    // Jumps.
    for _ in 0..<4 {
        let asked = uptime()
        player.seek(to: 2)
        let took = uptime() - asked
        ears.follow(player)
        rest(1.2)
        print("LAB jump: the call took \(f(took * 1000)) ms, bursts off by \(bursts(player, ears, from: asked + 0.1, to: uptime() - 0.25)) ms")
    }
    player.stop(); rest(0.3)
    // A steady tone, going round in circles: does it ever stop?
    try player.load(stems: [.guitar: try write("tone.wav", rate: 44_100, channels: 2, tone: true)])
    ears.clear()
    player.play(); rest(0.7)
    let start = uptime()
    ears.ideal.line[3] = 0
    for _ in 0..<8 { rest(0.42); player.seek(to: 1) }
    rest(0.4)
    report(ears.samples(from: start, to: uptime() - 0.2), "eight loops")
    // Dragging around the song.
    let drag = uptime()
    for k in 0..<40 { player.seek(to: Double(k % 9)); rest(0.05) }
    rest(0.4)
    report(ears.samples(from: drag, to: uptime() - 0.2), "forty jumps in two seconds")
    func report(_ tone: [(Double, Float)], _ what: String) {
    var quiet = 0, longest = 0, biggest = Float(0)
    for i in 1..<tone.count {
        quiet = abs(tone[i].1) < 0.004 ? quiet + 1 : 0
        longest = max(longest, quiet)
        biggest = max(biggest, abs(tone[i].1 - tone[i - 1].1))
    }
    print("LAB \(what): \(tone.count) samples, longest silence \(f(Double(longest) / ears.rate * 1000)) ms, biggest step \(biggest) (a clean tone has 0.0125)")
    }
    player.pause(); rest(0.2)
    // A busy main thread.
    try player.load(stems: Dictionary(uniqueKeysWithValues: zip(stems, urls)))
    player.play(); ears.follow(player); rest(0.3); ears.clear()
    let a = uptime()
    Thread.sleep(forTimeInterval: 1.6)
    print("LAB main thread busy: bursts off by \(bursts(player, ears, from: a, to: uptime() - 0.25)) ms")
    // The end of the song.
    player.seek(to: 11.6); rest(0.8)
    print("LAB at the end: position \(player.livePosition) of \(player.duration)")
    player.stop()
}
do { try MainActor.assumeIsolated { try test() } } catch { print("LAB failed: \(error)") }
