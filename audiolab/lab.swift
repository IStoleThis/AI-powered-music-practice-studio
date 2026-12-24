import AVFoundation

setbuf(stdout, nil)
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func file(_ name: String) throws -> AVAudioFile { try AVAudioFile(forReading: folder.appendingPathComponent(name + ".flac")) }

func samples(_ file: AVAudioFile) throws -> [[Float]] {
    file.framePosition = 0
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    return (0..<2).map { Array(UnsafeBufferPointer(start: buffer.floatChannelData![$0], count: Int(buffer.frameLength))) }
}

/// The same chain as the app's, run without a loudspeaker.
func render(_ names: [String], rate: Float, bypass: Bool, overlap: Float? = nil, seconds: Double) throws -> (out: [[Float]], latency: Double) {
    let engine = AVAudioEngine(), mixer = AVAudioMixerNode(), pitch = AVAudioUnitTimePitch()
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
    engine.attach(mixer); engine.attach(pitch)
    engine.connect(mixer, to: pitch, format: format)
    engine.connect(pitch, to: engine.mainMixerNode, format: format)
    pitch.rate = rate
    pitch.bypass = bypass
    if let overlap { pitch.overlap = overlap }
    var players: [AVAudioPlayerNode] = []
    for name in names {
        let source = try file(name), player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: mixer, format: source.processingFormat)
        player.scheduleSegment(source, startingFrame: 0, frameCount: AVAudioFrameCount(source.length), at: nil)
        players.append(player)
    }
    try engine.start()
    players.forEach { $0.play() }
    var out = [[Float]](repeating: [], count: 2)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
    while Double(out[0].count) < seconds * 44_100 {
        guard try engine.renderOffline(512, to: buffer) == .success else { break }
        for c in 0..<2 { out[c] += Array(UnsafeBufferPointer(start: buffer.floatChannelData![c], count: Int(buffer.frameLength))) }
    }
    return (out, pitch.latency)
}

func level(_ x: ArraySlice<Float>) -> Double { x.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(1, x.count)) }

/// How far `b` is behind `a`, in samples, and how much of it is something else (dB).
func compare(_ a: [Float], _ b: [Float], range: ClosedRange<Int>) -> (delay: Int, difference: Double) {
    let from = 44_100 * 3, count = 44_100 * 4
    var best = (0, -Double.infinity)
    for delay in range where from + count + delay < b.count {
        var sum = 0.0
        for i in stride(from: from, to: from + count, by: 7) { sum += Double(a[i]) * Double(b[i + delay]) }
        if sum > best.1 { best = (delay, sum) }
    }
    var error = 0.0, power = 0.0
    for i in from..<(from + count) where i + best.0 < b.count {
        let d = Double(a[i]) - Double(b[i + best.0])
        error += d * d
        power += Double(a[i]) * Double(a[i])
    }
    return (best.0, 10 * log10(error / power + 1e-20))
}

let whole = try samples(file("whole"))
for (rate, bypass) in [(Float(1), true), (1, false)] {
    let result = try render(["whole"], rate: rate, bypass: bypass, seconds: 10)
    let match = compare(whole[0], result.out[0], range: 0...6000)
    print("LAB speed \(rate) bypass \(bypass): \(match.delay) samples later, difference \(String(format: "%.1f", match.difference)) dB, unit says \(result.latency) s")
}
do {
    let result = try render(["wide", "middle"], rate: 1, bypass: true, seconds: 10)
    let match = compare(whole[0], result.out[0], range: 0...6000)
    print("LAB both parts together: \(match.delay) samples later, difference \(String(format: "%.1f", match.difference)) dB")
}
for rate in [Float(0.5), 0.75, 0.9, 1.25] {
    for overlap in [Float(8), 16, 32] {
        let started = Date()
        let result = try render(["clicks"], rate: rate, bypass: false, overlap: overlap, seconds: 9)
        let took = Date().timeIntervalSince(started), out = result.out[0]
        // Where does each click come out, and how much of it is spread around?
        var delays: [Double] = [], spreads: [Double] = []
        for k in 2..<8 {
            let due = Int(Double(k) * 22_050 / Double(rate)), from = max(0, due - 9000), to = min(out.count, due + 9000)
            guard to > from + 100 else { continue }
            let piece = out[from..<to]
            let peak = piece.indices.max { abs(out[$0]) < abs(out[$1]) }!
            delays.append(Double(peak - due) / 44.1)
            let near = level(out[max(0, peak - 90)..<min(out.count, peak + 90)]) * 180, all = level(piece) * Double(piece.count)
            spreads.append(10 * log10(max(1e-12, (all - near) / all)))
        }
        print("LAB speed \(rate) overlap \(overlap): clicks come \(delays.map { String(format: "%.1f", $0) }) ms late, spread \(spreads.map { String(format: "%.1f", $0) }) dB, unit says \(String(format: "%.4f", result.latency)) s, took \(String(format: "%.2f", took)) s")
    }
}

// With a loudspeaker, if this machine has one: do both parts start together?
do {
    let engine = AVAudioEngine(), mixer = AVAudioMixerNode(), pitch = AVAudioUnitTimePitch()
    engine.attach(mixer); engine.attach(pitch)
    let hardware = engine.mainMixerNode.outputFormat(forBus: 0)
    print("LAB output \(hardware)")
    engine.connect(mixer, to: pitch, format: hardware)
    engine.connect(pitch, to: engine.mainMixerNode, format: hardware)
    pitch.bypass = true
    var players: [AVAudioPlayerNode] = [], captured: [[(Double, [Float])]] = [[], []]
    let lock = NSLock()
    for (index, name) in ["clicks", "clicks"].enumerated() {
        let source = try file(name), player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: mixer, format: source.processingFormat)
        player.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, time in
            let host = AVAudioTime.seconds(forHostTime: time.hostTime)
            let data = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
            lock.lock(); captured[index].append((host, data)); lock.unlock()
        }
        players.append(player)
    }
    try engine.start()
    for _ in 0..<5 {
        lock.lock(); captured = [[], []]; lock.unlock()
        for (index, player) in players.enumerated() {
            _ = index
            player.stop()
            let source = try file("clicks")
            player.scheduleSegment(source, startingFrame: 0, frameCount: AVAudioFrameCount(source.length), at: nil)
        }
        let start = ProcessInfo.processInfo.systemUptime + 0.08
        let when = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start))
        players.forEach { $0.play(at: when) }
        Thread.sleep(forTimeInterval: 1.4)
        lock.lock()
        let first = captured.map { pieces -> Double in
            for (host, data) in pieces { if let k = data.firstIndex(where: { abs($0) > 0.3 }) { return host + Double(k) / 44_100 - start } }
            return .nan
        }
        lock.unlock()
        print("LAB first click after \(first.map { String(format: "%.4f", $0) }) s, meant to be at 0.5")
    }
} catch { print("LAB no loudspeaker: \(error)") }
