import AVFoundation

setbuf(stdout, nil)
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func now() -> Double { ProcessInfo.processInfo.systemUptime }

let engine = AVAudioEngine(), mixer = AVAudioMixerNode(), pitch = AVAudioUnitTimePitch()
engine.attach(mixer); engine.attach(pitch)
let hardware = engine.mainMixerNode.outputFormat(forBus: 0)
engine.connect(mixer, to: pitch, format: hardware)
engine.connect(pitch, to: engine.mainMixerNode, format: hardware)
pitch.bypass = true
let count = 8
var players: [AVAudioPlayerNode] = [], files: [AVAudioFile] = [], captured = [[(Double, [Float])]](repeating: [], count: count)
let lock = NSLock()
for index in 0..<count {
    let file = try AVAudioFile(forReading: folder.appendingPathComponent("clicks.flac")), player = AVAudioPlayerNode()
    engine.attach(player)
    engine.connect(player, to: mixer, format: file.processingFormat)
    player.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, time in
        let host = AVAudioTime.seconds(forHostTime: time.hostTime)
        let data = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        lock.lock(); captured[index].append((host, data)); lock.unlock()
    }
    players.append(player); files.append(file)
}

/// Starts all players the way the app does. `wait` seconds pass before each of the last two is started.
func start(_ name: String, delay: Double, wait: Double, prepare: Bool = false, resume: Bool = false) {
    lock.lock(); captured = [[(Double, [Float])]](repeating: [], count: count); lock.unlock()
    let t0 = now()
    if !resume {
        for (index, player) in players.enumerated() {
            player.stop()
            player.scheduleSegment(files[index], startingFrame: 0, frameCount: AVAudioFrameCount(files[index].length), at: nil)
            if prepare { player.prepare(withFrameCount: 8192) }
        }
    }
    let t1 = now(), due = t1 + delay
    let when = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: due))
    for (index, player) in players.enumerated() {
        if index >= count - 2, wait > 0 { Thread.sleep(forTimeInterval: wait) }
        player.play(at: when)
    }
    let t2 = now()
    Thread.sleep(forTimeInterval: 1.4)
    lock.lock()
    let first = captured.map { pieces -> Double in
        for (host, data) in pieces { if let k = data.firstIndex(where: { abs($0) > 0.3 }) { return host + Double(k) / 44_100 - due } }
        return .nan
    }
    lock.unlock()
    print("LAB \(name): getting ready \(String(format: "%.1f", (t1 - t0) * 1000)) ms, starting them \(String(format: "%.1f", (t2 - t1) * 1000)) ms, first click after", first.map { String(format: "%.4f", $0) }.joined(separator: " "))
}
try engine.start()
Thread.sleep(forTimeInterval: 0.3)
for _ in 0..<3 { start("as in the app", delay: 0.08, wait: 0) }
start("prepared", delay: 0.08, wait: 0, prepare: true)
start("two of them 30 ms late", delay: 0.08, wait: 0.055)
start("two of them 100 ms late", delay: 0.08, wait: 0.09)
start("prepared, 100 ms late", delay: 0.08, wait: 0.09, prepare: true)
// Paused and resumed without scheduling again.
start("before the pause", delay: 0.08, wait: 0)
players.forEach { $0.pause() }
print("LAB positions after pausing:", players.map { p -> String in
    guard let t = p.lastRenderTime, let q = p.playerTime(forNodeTime: t) else { return "-" }
    return String(q.sampleTime)
}.joined(separator: " "))
