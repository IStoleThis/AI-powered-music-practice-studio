import AVFoundation
import AudioToolbox

// Temporary: the app's own playback engine on a real sound card, against the ideal straight from the clock.
setbuf(stdout, nil)
enum HostClock {
    static var now: TimeInterval { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }
    static func seconds(_ host: UInt64) -> TimeInterval { AVAudioTime.seconds(forHostTime: host) }
}
func uptime() -> Double { ProcessInfo.processInfo.systemUptime }
func f(_ x: Double) -> String { x.isNaN ? "-" : String(format: "%.1f", x) }
func rest(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }

/// A plucked note twice a second: the place in the song says how far it has faded, the clock its pitch.
@inline(__always) func pluck(_ place: Double, _ time: Double) -> Float {
    let inside = place.truncatingRemainder(dividingBy: 0.5), since = time
    guard inside >= 0, inside < 0.4 else { return 0 }
    var x = 0.0
    for (k, a) in [(1.0, 0.5), (2.0, 0.35), (3.0, 0.25), (5.0, 0.15), (8.0, 0.1)] { x += a * exp(-inside * 9 * k.squareRoot()) * sin(2 * .pi * 196 * k * since) }
    return Float(0.3 * x * min(1, inside / 0.0015))
}
let folder = ProcessInfo.processInfo.environment["LAB_FILES"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
func write(_ name: String, rate: Double, aac: Bool = false, _ sound: (Double) -> Float) throws -> URL {
    let url = folder.appendingPathComponent(name)
    if FileManager.default.fileExists(atPath: url.path) { return url }
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    let settings: [String: Any] = aac
        ? [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000] : format.settings
    let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    let count = Int(24 * rate), buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
    buffer.frameLength = AVAudioFrameCount(count)
    for i in 0..<count { buffer.floatChannelData![0][i] = sound(Double(i) / rate); buffer.floatChannelData![1][i] = 0 }
    try file.write(from: buffer)
    return url
}

/// The ideal: the song straight from the clock, in the right channel. The tracks only sound in the left one.
final class Ideal: @unchecked Sendable {
    let line = UnsafeMutablePointer<Double>.allocate(capacity: 8)   // ..., time expected next, hiccups, seconds lost, hold up
    init() { for i in 0..<8 { line[i] = 0 } }
    func node(_ rate: Double) -> AVAudioSourceNode {
        let line = self.line
        return AVAudioSourceNode(format: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!) { _, stamp, count, list -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(list), host = HostClock.seconds(stamp.pointee.mHostTime)
            let left = buffers[0].mData!.assumingMemoryBound(to: Float.self), right = buffers[1].mData!.assumingMemoryBound(to: Float.self)
            if line[4] > 0, host - line[4] > 0.002 { line[5] += 1; line[6] += host - line[4] }
            line[4] = host + Double(count) / rate
            if line[7] > 0 { usleep(UInt32(line[7] * 1e6)); line[7] = 0 }
            for i in 0..<Int(count) {
                left[i] = 0
                let t = host + Double(i) / rate
                right[i] = line[3] > 0 && t >= line[1] ? pluck(line[0] + (t - line[1]) * line[2], t) : 0
            }
            return noErr
        }
    }
}

@MainActor final class Ears {
    private nonisolated(unsafe) var heard: [(Double, [Float], [Float])] = []
    private nonisolated(unsafe) var rate: Double
    private let lock = NSLock()
    let ideal = Ideal(), engine: AVAudioEngine
    init(_ engine: AVAudioEngine) {
        self.engine = engine
        rate = engine.mainMixerNode.outputFormat(forBus: 0).sampleRate
        let node = ideal.node(rate)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!)
        listen()
    }
    func listen() {
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, time in
            let n = Int(buffer.frameLength)
            self?.rate = buffer.format.sampleRate
            self?.add(HostClock.seconds(time.hostTime), Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: n)),
                      Array(UnsafeBufferPointer(start: buffer.floatChannelData![1], count: n)))
        }
    }
    nonisolated func add(_ t: Double, _ a: [Float], _ b: [Float]) { lock.lock(); heard.append((t, a, b)); lock.unlock() }
    func clear() { lock.lock(); heard = []; lock.unlock() }
    func follow(_ player: StemPlaybackEngine) {
        ideal.line[0] = player.line.place; ideal.line[1] = player.line.moment; ideal.line[2] = player.line.speed; ideal.line[3] = player.isPlaying ? 1 : 0
    }
    /// How much later the note due at `t` comes in the tracks than in the ideal, in ms, by how the loudness of the two goes.
    func offset(around t: Double) -> Double {
        lock.lock(); defer { lock.unlock() }
        let hop = 0.0005, n = 700, first = t - 0.1
        var a = [Double](repeating: 0, count: n), b = a
        for (start, x, y) in heard where start < first + Double(n) * hop && start + Double(x.count) / rate > first {
            for i in x.indices { let k = Int((start + Double(i) / rate - first) / hop); if k >= 0, k < n { a[k] += Double(x[i] * x[i]); b[k] += Double(y[i] * y[i]) } }
        }
        func rise(_ v: [Double]) -> [Double] {   // loudness over 3 ms, and how fast it grows
            var s = v; for i in 0..<n { var q = 0.0; for j in max(0, i - 3)...min(n - 1, i + 3) { q += v[j] }; s[i] = q.squareRoot() }
            return (0..<n).map { $0 < 6 ? 0 : max(0, s[$0] - s[$0 - 6]) }
        }
        let p = rise(a), q = rise(b); var best = (Double.nan, 0.0)
        guard p.max()! > 1e-3, q.max()! > 1e-3 else { return .nan }
        for lag in -180...180 { var s = 0.0; for i in 150..<500 where i + lag >= 0 && i + lag < n { s += p[i + lag] * q[i] }; if s > best.1 { best = (Double(lag) * hop * 1000, s) } }
        // Only what is near the note itself.
        return best.0
    }
    /// How loud both are around `t`, every 5 ms.
    func curve(around t: Double) {
        lock.lock(); defer { lock.unlock() }
        var a = [Double](repeating: 0, count: 50), b = a
        for (start, x, y) in heard { for i in x.indices { let k = Int(floor((start + Double(i) / rate - t) / 0.005)) + 16; if k >= 0, k < 50 { a[k] += Double(x[i] * x[i]); b[k] += Double(y[i] * y[i]) } } }
        func show(_ v: [Double]) -> String { v.map { String(Int(($0 / 220).squareRoot() * 1000)) }.joined(separator: " ") }
        print("LAB    tracks", show(a)); print("LAB    ideal ", show(b))
    }
    func samples(from a: Double, to b: Double) -> [(Double, Float)] {
        lock.lock(); defer { lock.unlock() }
        return heard.flatMap { start, data, _ in data.enumerated().map { (start + Double($0.offset) / rate, $0.element) } }.filter { $0.0 >= a && $0.0 < b }
    }
    private var before = (0.0, 0)
    func smoothness(from a: Double, to b: Double, _ name: String) {
        let hiccups = Int(ideal.line[5] - before.0), missing = Int(track_mixer_missing) - before.1
        before = (ideal.line[5], Int(track_mixer_missing))
        let tone = samples(from: a, to: b); var quiet = 0, longest = 0, biggest = Float(0), loud = Float(0), at = 0.0, silent = 0.0
        guard tone.count > 10 else { print("LAB \(name): nothing"); return }
        for i in 1..<tone.count {
            quiet = abs(tone[i].1) < 0.004 ? quiet + 1 : 0
            if quiet > longest { longest = quiet; silent = tone[i].0 - a }
            if abs(tone[i].1 - tone[i - 1].1) > biggest { biggest = abs(tone[i].1 - tone[i - 1].1); at = tone[i].0 - a }
            loud = max(loud, abs(tone[i].1))
        }
        print("LAB \(name): \(tone.count) samples, longest silence \(f(Double(longest) / rate * 1000)) ms\(longest > 44 ? " until \(f(silent * 1000))" : ""), biggest step \(biggest)\(biggest > 0.03 ? " at \(f(at * 1000))" : ""), loudest \(loud) (a clean tone: 0.0125 and 0.2), hiccups of the sound card \(hiccups), frames read too late \(missing)")
    }
}
@MainActor func notes(_ player: StemPlaybackEngine, _ ears: Ears, from a: Double, to b: Double) -> String {
    (0..<48).compactMap { k -> Double? in player.uptime(atPosition: 0.5 * Double(k)).flatMap { $0 > a && $0 < b ? ears.offset(around: $0) : nil } }.map(f).joined(separator: " ")
}

@MainActor func test() throws {
    let stems: [InstrumentStem] = [.vocals, .guitarPart1, .guitarPart2, .bass, .drums, .other], kinds = ["44.1", "44.1", "48", "22.05", "aac", "96"]
    let rates = [44_100.0, 44_100, 48_000, 22_050, 44_100, 96_000]
    let urls = try rates.indices.map { i in try write("t\(i)." + (i == 4 ? "m4a" : "wav"), rate: rates[i], aac: i == 4) { pluck($0, $0) } }
#if os(macOS)
    // Most phones play at 48 kHz.
    if let wanted = ProcessInfo.processInfo.environment["LAB_RATE"].flatMap(Double.init) {
        var device = AudioDeviceID(0), size = UInt32(4), rate = wanted
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        address.mSelector = kAudioDevicePropertyNominalSampleRate
        print("LAB sound card set to \(wanted): \(AudioObjectSetPropertyData(device, &address, 0, nil, 8, &rate))"); rest(1)
    }
#endif
    let player = StemPlaybackEngine()
#if os(macOS)
    var size = UInt32(1024)
    AudioUnitSetProperty(player.engine.outputNode.audioUnit!, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &size, 4)
#endif
    let six = Dictionary(uniqueKeysWithValues: zip(stems, urls))
    try player.load(stems: six)
    let ears = Ears(player.engine)
    print("LAB length \(player.duration), tracks \(player.availableStems.count), sound card \(player.engine.outputNode.outputFormat(forBus: 0).sampleRate) Hz")
    if ProcessInfo.processInfo.environment["LAB_ONLY"] == "hiccups" {
        for speed in [Float(1), 0.5, 0.75, 0.9, 1.25, 1.5] {
            player.setRate(speed); player.seek(to: 0); ears.clear(); player.play(); ears.follow(player); rest(1.2)
            for length in [0.03, 0.07] {
                let lost = ears.ideal.line[6], count = ears.ideal.line[5], from = Int(track_mixer_calls)
                ears.ideal.line[7] = length
                rest(0.3); let a = uptime(); rest(speed < 0.8 ? 2.4 : 1.8)
                let log = (max(0, from)..<Int(track_mixer_calls)).map { ($0, track_mixer_log(Int32($0), 0), track_mixer_log(Int32($0), 1), track_mixer_log(Int32($0), 2), track_mixer_log(Int32($0), 3), track_mixer_log(Int32($0), 4)) }.filter { Int($0.1) == player.outlet }
                print("LAB hiccup at \(speed): held up for \(f(length * 1000)) ms, the sound card left out \(f((ears.ideal.line[6] - lost) * 1000)) ms in \(Int(ears.ideal.line[5] - count)) goes; notes after that off by \(notes(player, ears, from: a, to: uptime() - 0.4)) ms")
                var line = "", before = log.first?.2 ?? 0
                for (k, entry) in log.enumerated() where k < 45 { line += " \(f((entry.2 - before) * 1000))/\(Int(entry.3))/\(Int(entry.4))"; before = entry.2 }
                print("LAB   time since the call before / frames / late:\(line)")
                print("LAB   frames in store at first \(Int(log.first?.5 ?? 0)), at last \(Int(log.last?.5 ?? 0))")
            }
            player.pause(); ears.follow(player); rest(0.3)
        }
        return
    }
    for turn in 0..<3 {
        let asked = uptime(); player.play(); let took = uptime() - asked; ears.follow(player); rest(1.8)
        let first = ears.samples(from: asked, to: asked + 1.5).first { abs($0.1) > 1e-4 }?.0 ?? .nan
        print("LAB start \(turn): the call took \(f(took * 1000)) ms, first sound \(f((first - asked) * 1000)) ms after asking, meant to be \(f((player.line.moment - asked) * 1000)); notes off by \(notes(player, ears, from: asked, to: uptime() - 0.35)) ms")
        player.stop(); ears.follow(player)
        if turn == 0 { rest(2.6); print("LAB resting: engine runs \(player.engine.isRunning)") } else { rest(0.3) }
        ears.clear()
    }
    player.play(); ears.follow(player)
    for (index, stem) in stems.enumerated() {
        for other in stems { player.setMuted(other != stem, for: other) }
        rest(0.15); let a = uptime(); rest(1.4)
        print("LAB only \(kinds[index]): off by \(notes(player, ears, from: a, to: uptime() - 0.35)) ms")
    }
    for stem in stems { player.setMuted(false, for: stem) }
    player.pause(); ears.follow(player); rest(0.3)
    for speed in [Float(0.5), 0.6, 0.75, 0.9, 1, 1.1, 1.25, 1.5] {
        player.setRate(speed); player.seek(to: 1.2); ears.clear()
        let a = uptime(); player.play(); ears.follow(player); rest(speed < 0.7 ? 4.6 : 2.9)
        print("LAB speed \(speed): start delay \(f(player.startDelay * 1000)) ms, unit says \(player.outlet > 0 ? f(player.stretchers[player.outlet - 1].latency * 1000) : "0"), notes off by \(notes(player, ears, from: a, to: uptime() - 0.4)) ms")
        if [0.5, 1.25].contains(speed) { if let t = player.uptime(atPosition: 2) { ears.curve(around: t) } }
        player.pause(); ears.follow(player); rest(0.3)
    }
    for speed in [Float(0.8), 0.9] {
        player.setRate(speed); player.seek(to: 0); ears.clear()
        let a = uptime(); player.play(); ears.follow(player); rest(26)
        print("LAB for a while at \(speed), which is \(player.rate): notes off by \(notes(player, ears, from: a, to: uptime() - 0.4)) ms")
        player.pause(); ears.follow(player); rest(0.3)
    }
    player.setRate(1); player.seek(to: 0); player.play(); ears.follow(player); rest(0.8)
    for speed in [Float(0.7), 1, 0.5, 1.3, 0.75, 0.5, 1.2, 0.8, 1] {
        let before = player.livePosition, t = uptime()
        player.setRate(speed); ears.follow(player)
        let jump = player.livePosition - before - (uptime() - t) * 1
        rest(0.4); ears.clear(); let a = uptime(); rest(speed < 0.6 ? 2.6 : 1.9)
        print("LAB changed to \(speed) on the way: clock jumped \(f(jump * 1000)) ms, notes off by \(notes(player, ears, from: a, to: uptime() - 0.4)) ms")
        if player.livePosition > 14 { player.seek(to: 1); ears.follow(player); rest(0.4) }
    }
    // A loop that gets a little faster every time.
    player.setRate(0.7); player.seek(to: 1); ears.follow(player); rest(0.6)
    for round in 0..<8 {
        player.setRate(player.rate + 0.05); player.seek(to: 1); ears.follow(player); ears.clear(); let a = uptime(); rest(1.7)
        if round % 2 == 1 { print("LAB round \(round + 1) at \(player.rate): notes off by \(notes(player, ears, from: a + 0.3, to: uptime() - 0.4)) ms") }
    }
    for speed in [Float(1), 0.75, 0.5] {
        player.setRate(speed); ears.follow(player); rest(0.5)
        for _ in 0..<(speed < 0.7 ? 6 : 3) {
            let asked = uptime(); player.seek(to: 2); let took = uptime() - asked; ears.follow(player); ears.clear(); rest(speed < 0.7 ? 2.4 : 1.5)
            print("LAB jump at \(speed): the call took \(f(took * 1000)) ms, notes off by \(notes(player, ears, from: asked + 0.25, to: uptime() - 0.4)) ms")
        }
    }
    player.stop(); ears.follow(player); rest(0.3)
    player.setRate(1)
    // A steady tone: does it ever stop, click or double?
    try player.load(stems: [.guitar: try write("tone.wav", rate: 44_100) { 0.2 * Float(sin(2 * .pi * 440 * $0)) }])
    for speed in [Float(1), 0.75] {
        player.setRate(speed); ears.clear(); player.play(); rest(0.8)
        var t = uptime()
        for _ in 0..<6 { rest(0.42); player.seek(to: 1) }
        rest(0.5); ears.smoothness(from: t, to: uptime() - 0.2, "six loops at \(speed)")
        t = uptime()
        for k in 0..<30 { player.seek(to: Double(k % 9)); rest(0.05) }
        rest(0.5); ears.smoothness(from: t, to: uptime() - 0.2, "thirty jumps in 1.5 s at \(speed)")
        t = uptime()
        for k in 0..<25 { player.setRate(speed - 0.01 * Float(k)); rest(0.03) }
        rest(0.9); ears.smoothness(from: t, to: uptime() - 0.2, "sliding the speed from \(speed) to \(player.rate)")
        player.pause(); rest(0.4)
    }
    player.setRate(1); player.seek(to: 1); ears.clear(); player.play(); rest(0.8)
    var t = uptime()
    for speed in [Float(0.75), 1, 1.25, 0.5, 1.5, 1] { player.setRate(speed); rest(0.7) }
    ears.smoothness(from: t, to: uptime() - 0.2, "six speeds, 0.7 s each")
    t = uptime()
    for speed in [Float(0.75), 1, 1.25, 0.5, 1.5, 1] { player.setRate(speed); rest(0.12) }
    rest(1); ears.smoothness(from: t, to: uptime() - 0.2, "six speeds, 0.12 s each, now \(player.rate) \(player.line.speed)")
    player.setRate(0.8); player.seek(to: 1); rest(0.8)
    t = uptime()
    for _ in 0..<6 { player.setRate(player.rate + 0.05); player.seek(to: 1); rest(0.6) }
    rest(0.3); ears.smoothness(from: t, to: uptime() - 0.2, "six loops, each a little faster, up to \(player.rate)")
    player.pause(); rest(0.3)
    // A busy main thread, and the end of the song.
    player.setRate(1); try player.load(stems: six)
    player.play(); ears.follow(player); rest(0.3); ears.clear()
    let a = uptime(); Thread.sleep(forTimeInterval: 1.6)
    print("LAB main thread busy: notes off by \(notes(player, ears, from: a, to: uptime() - 0.35)) ms")
    player.seek(to: 23.5); rest(1)
    print("LAB at the end: position \(player.livePosition) of \(player.duration)")
#if os(macOS)
    // As when headphones are plugged in: the sound card changes.
    var device = AudioDeviceID(0), deviceSize = UInt32(4)
    AudioUnitGetProperty(player.engine.outputNode.audioUnit!, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, &deviceSize)
    var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    for wanted in [44_100.0, 48_000] {
        player.seek(to: 1); ears.follow(player); rest(1); ears.clear()
        var rate = wanted
        let place = player.livePosition, asked = uptime(), status = AudioObjectSetPropertyData(device, &address, 0, nil, 8, &rate)
        rest(1.2); ears.follow(player); let a = uptime(); rest(2)
        print("LAB sound card to \(wanted) Hz: status \(status), now \(player.engine.outputNode.outputFormat(forBus: 0).sampleRate); engine runs \(player.engine.isRunning); the song stood still for \(f((uptime() - asked - (player.livePosition - place)) * 1000)) ms; notes off by \(notes(player, ears, from: a, to: uptime() - 0.4)) ms")
    }
#endif
    // What it costs.
    player.engine.mainMixerNode.removeTap(onBus: 0); ears.ideal.line[3] = 0
    for speed in [Float(1), 0.75, 1.25] {
        player.setRate(speed); player.seek(to: 0); rest(1.5)
        let c = cpu(), w = uptime(); rest(4)
        print("LAB playing six tracks at \(speed) takes \(String(format: "%.2f", (cpu() - c) / (uptime() - w) * 100))% of a processor core")
    }
    player.pause(); rest(0.5)
    let c = cpu(), w = uptime(); rest(1.2)
    print("LAB paused, engine still on: \(String(format: "%.2f", (cpu() - c) / (uptime() - w) * 100))%")
    player.stop()
}
do { try MainActor.assumeIsolated { try test() } } catch { print("LAB failed: \(error)") }
