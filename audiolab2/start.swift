import AVFoundation
import AudioToolbox

setbuf(stdout, nil)
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func now() -> Double { ProcessInfo.processInfo.systemUptime }
func ms(_ x: Double) -> String { String(format: "%.1f", x * 1000) }

final class Rig {
    let engine = AVAudioEngine(), mixer = AVAudioMixerNode(), pitch = AVAudioUnitTimePitch()
    var players: [AVAudioPlayerNode] = [], files: [AVAudioFile] = [], captured: [[(Double, [Float])]]
    let lock = NSLock(), count: Int
    init(count: Int, frames: UInt32) throws {
        self.count = count
        captured = .init(repeating: [], count: count)
        engine.attach(mixer); engine.attach(pitch)
        let unit = engine.outputNode.audioUnit!
        var size = frames
        let status = AudioUnitSetProperty(unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &size, 4)
        let hardware = engine.mainMixerNode.outputFormat(forBus: 0)
        engine.connect(mixer, to: pitch, format: hardware)
        engine.connect(pitch, to: engine.mainMixerNode, format: hardware)
        pitch.bypass = true
        for index in 0..<count {
            let file = try AVAudioFile(forReading: folder.appendingPathComponent("clicks.flac")), player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: mixer, format: file.processingFormat)
            player.installTap(onBus: 0, bufferSize: 4096, format: nil) { [self] buffer, time in
                let host = AVAudioTime.seconds(forHostTime: time.hostTime)
                let data = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
                lock.lock(); captured[index].append((host, data)); lock.unlock()
            }
            players.append(player); files.append(file)
        }
        try engine.start()
        Thread.sleep(forTimeInterval: 0.3)
        print("LAB --- \(count) tracks, buffer \(frames) (\(status)), \(hardware.sampleRate) Hz")
    }
    func clear() { lock.lock(); captured = .init(repeating: [], count: count); lock.unlock() }
    /// When each track's first click is heard, against when it should be.
    func report(_ name: String, due: Double, ready: Double, starting: Double, file: Double = 0.5) {
        Thread.sleep(forTimeInterval: 1.2)
        lock.lock()
        let first = captured.map { pieces -> Double in
            for (host, data) in pieces {
                if let k = data.indices.first(where: { abs(data[$0]) > 0.3 && host + Double($0) / 44_100 > due + 0.2 }) { return host + Double(k) / 44_100 - due - file }
            }
            return .nan
        }
        lock.unlock()
        print("LAB \(name): stop and schedule \(ms(ready)) ms, start \(ms(starting)) ms; late by", first.map { String(format: "%.1f", $0 * 1000) }.joined(separator: " "), "ms")
    }
    func schedule(_ index: Int, at when: AVAudioTime? = nil) {
        players[index].scheduleSegment(files[index], startingFrame: 0, frameCount: AVAudioFrameCount(files[index].length), at: when)
    }
    func serial(delay: Double) {
        clear()
        let t0 = now()
        for index in 0..<count { players[index].stop(); schedule(index) }
        let t1 = now(), due = t1 + delay, when = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: due))
        for player in players { player.play(at: when) }
        report("one after the other, \(ms(delay)) ms ahead", due: due, ready: t1 - t0, starting: now() - t1)
    }
    func parallel(delay: Double) {
        clear()
        let t0 = now()
        DispatchQueue.concurrentPerform(iterations: count) { index in self.players[index].stop(); self.schedule(index) }
        let t1 = now(), due = t1 + delay, when = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: due))
        DispatchQueue.concurrentPerform(iterations: count) { index in self.players[index].play(at: when) }
        report("all at once, \(ms(delay)) ms ahead", due: due, ready: t1 - t0, starting: now() - t1)
    }
    /// The players run all the time; what they play is scheduled for a moment.
    func running(delay: Double) {
        for player in players { player.stop(); player.play() }
        clear()
        let t1 = now(), due = t1 + delay, when = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: due))
        for index in 0..<count { schedule(index, at: when) }
        report("running players, scheduled for \(ms(delay)) ms ahead", due: due, ready: 0, starting: now() - t1)
        // Jump: something silent interrupts what plays, and the start again right after.
        clear()
        let silence = AVAudioPCMBuffer(pcmFormat: files[0].processingFormat, frameCapacity: 64)!
        silence.frameLength = 64
        let t2 = now(), again = t2 + delay, then = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: again))
        for index in 0..<count { players[index].scheduleBuffer(silence, at: nil, options: .interrupts); schedule(index, at: then) }
        report("jump with an interrupting buffer", due: again, ready: 0, starting: now() - t2)
    }
}
for frames in [UInt32(512), 1024] {
    for count in [2, 6, 8] {
        do {
            let rig = try Rig(count: count, frames: frames)
            rig.serial(delay: 0.08)
            rig.serial(delay: 0.08)
            rig.serial(delay: 0.3)
            rig.parallel(delay: 0.08)
            rig.parallel(delay: 0.08)
            if count == 6 { rig.running(delay: 0.05) }
            rig.engine.stop()
        } catch { print("LAB \(error)") }
    }
}
