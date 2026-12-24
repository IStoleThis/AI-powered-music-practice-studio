import AVFoundation
import AudioToolbox

setbuf(stdout, nil)
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func now() -> Double { ProcessInfo.processInfo.systemUptime }
func seconds(_ host: UInt64) -> Double { AVAudioTime.seconds(forHostTime: host) }

/// What the audio thread needs, in plain memory.
final class Box {
    let start = UnsafeMutablePointer<Double>.allocate(capacity: 1)      // host time of the first click
    let log = UnsafeMutablePointer<Double>.allocate(capacity: 4 * 64), logged = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    let clickAt = UnsafeMutablePointer<Int>.allocate(capacity: 1), frame = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    let speed = UnsafeMutablePointer<Double>.allocate(capacity: 1)
    init() { start.pointee = 0; logged.pointee = 0; clickAt.pointee = -1; frame.pointee = 0; speed.pointee = 1 }
}

func run(rate S: Double, buffer: UInt32, speed: Float, player usesPlayer: Bool) {
    let engine = AVAudioEngine(), mixer = AVAudioMixerNode(), pitch = AVAudioUnitTimePitch(), box = Box()
    engine.attach(mixer); engine.attach(pitch)
    var size = buffer
    AudioUnitSetProperty(engine.outputNode.audioUnit!, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &size, 4)
    let hardware = engine.mainMixerNode.outputFormat(forBus: 0), format = AVAudioFormat(standardFormatWithSampleRate: S, channels: 2)!
    engine.connect(mixer, to: pitch, format: hardware)
    engine.connect(pitch, to: engine.mainMixerNode, format: hardware)
    pitch.rate = speed
    pitch.overlap = speed < 1 ? 32 : 8
    pitch.bypass = speed == 1
    box.speed.pointee = Double(speed)
    var player: AVAudioPlayerNode?
    if usesPlayer {
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: mixer, format: format)
        player = node
    } else {
        let source = AVAudioSourceNode(format: format) { _, stamp, count, list -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(list), t = stamp.pointee, n = Int(count)
            for b in buffers { memset(b.mData, 0, Int(b.mDataByteSize)) }
            let host = seconds(t.mHostTime)
            if box.logged.pointee < 64 {
                let k = box.logged.pointee * 4
                box.log[k] = Double(t.mFlags.rawValue); box.log[k + 1] = t.mSampleTime; box.log[k + 2] = host; box.log[k + 3] = Double(n)
                box.logged.pointee += 1
            }
            if box.start.pointee > 0, box.clickAt.pointee < 0, t.mFlags.contains(.hostTimeValid) {
                let wait = ((box.start.pointee - host) * S * box.speed.pointee).rounded()
                if wait < Double(n) { box.clickAt.pointee = box.frame.pointee + max(0, Int(wait)) }
            }
            if box.clickAt.pointee >= 0 {
                for i in 0..<n where (box.frame.pointee + i - box.clickAt.pointee) % Int(S / 2) == 0 && box.frame.pointee + i >= box.clickAt.pointee {
                    for b in buffers { b.mData!.assumingMemoryBound(to: Float.self)[i] = 0.9 }
                }
            }
            box.frame.pointee += n
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: mixer, format: format)
    }
    var heard: [(Double, [Float])] = []
    let lock = NSLock()
    engine.mainMixerNode.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, time in
        let data = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        lock.lock(); heard.append((seconds(time.hostTime), data)); lock.unlock()
    }
    do { try engine.start() } catch { print("LAB \(error)"); return }
    Thread.sleep(forTimeInterval: 0.3)
    let due = now() + 0.15
    if let player {
        let click = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(S * 4))!
        click.frameLength = click.frameCapacity
        for i in 0..<Int(S * 4) { for c in 0..<2 { click.floatChannelData![c][i] = i % Int(S / 2) == 0 ? 0.9 : 0 } }
        player.scheduleBuffer(click, at: nil)
        player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: due)))
    } else {
        box.start.pointee = due
    }
    Thread.sleep(forTimeInterval: 2.6)
    engine.stop()
    // Where the clicks are heard: the loudest sample near each place where one is due.
    var found: [String] = []
    for k in 0..<4 {
        let want = due + 0.5 * Double(k) / Double(speed)
        var best = (0.0, Float(0))
        for (host, data) in heard {
            for (i, x) in data.enumerated() {
                let t = host + Double(i) / hardware.sampleRate
                if abs(t - want) < 0.12, abs(x) > best.1 { best = (t, abs(x)) }
            }
        }
        found.append(best.1 > 0.02 ? String(format: "%.1f", (best.0 - want) * 1000) : "-")
    }
    var line = "LAB \(usesPlayer ? "player" : "source") at \(Int(S)) Hz into \(Int(hardware.sampleRate)) Hz, buffer \(buffer), speed \(speed): clicks off by \(found.joined(separator: " ")) ms"
    if !usesPlayer {
        let rows = (0..<min(5, box.logged.pointee)).map { i -> String in
            let k = i * 4, before = i > 0 ? box.log[k + 2] - box.log[k - 2] : 0
            return "\(Int(box.log[k])):\(Int(box.log[k + 1])):\(String(format: "%.1f", before * 1000)):\(Int(box.log[k + 3]))"
        }
        line += " | flags:sample:ms since the last:frames \(rows.joined(separator: " "))"
    }
    print(line)
}
for buffer in [UInt32(512), 1024] {
    for S in [44_100.0, 48_000] {
        for speed in [Float(1), 0.5, 0.75, 0.9, 1.25, 1.5] {
            run(rate: S, buffer: buffer, speed: speed, player: true)
            run(rate: S, buffer: buffer, speed: speed, player: false)
        }
    }
}
