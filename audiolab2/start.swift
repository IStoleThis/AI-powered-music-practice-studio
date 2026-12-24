import AVFoundation
import AudioToolbox
setbuf(stdout, nil)
func seconds(_ host: UInt64) -> Double { AVAudioTime.seconds(forHostTime: host) }
let S = 44_100.0, room = 4000
final class Pulls {
    let log = UnsafeMutablePointer<Double>.allocate(capacity: 3 * room), n = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    init() { n.pointee = 0 }
    func node() -> AVAudioSourceNode {
        let log = self.log, n = self.n
        return AVAudioSourceNode(format: AVAudioFormat(standardFormatWithSampleRate: S, channels: 2)!) { _, stamp, count, list -> OSStatus in
            for b in UnsafeMutableAudioBufferListPointer(list) { memset(b.mData, 0, Int(b.mDataByteSize)); let p = b.mData!.assumingMemoryBound(to: Float.self); for i in 0..<Int(count) { p[i] = 0.01 * Float((i * 7919) % 200 - 100) / 100 } }
            if n.pointee < room { let k = 3 * n.pointee; log[k] = stamp.pointee.mSampleTime; log[k + 1] = seconds(stamp.pointee.mHostTime); log[k + 2] = Double(count); n.pointee += 1 }
            return noErr
        }
    }
}
func run(_ name: String, rate: Float, overlap: Float, bypassFirst: Bool, reset: Bool, direct: Bool = false) {
    let engine = AVAudioEngine(), pitch = AVAudioUnitTimePitch(), pulls = Pulls(), ref = Pulls(), node = pulls.node(), reference = ref.node(), format = AVAudioFormat(standardFormatWithSampleRate: S, channels: 2)!
#if os(macOS)
    var size = UInt32(1024)
    AudioUnitSetProperty(engine.outputNode.audioUnit!, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &size, 4)
#else
    try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(1024 / S); try? AVAudioSession.sharedInstance().setActive(true)
#endif
    engine.attach(node); engine.attach(pitch); engine.attach(reference)
    engine.connect(node, to: pitch, format: format); engine.connect(pitch, to: engine.mainMixerNode, format: format)
    engine.connect(reference, to: engine.mainMixerNode, format: format)
    pitch.overlap = overlap
    if bypassFirst { pitch.bypass = true } else { pitch.rate = rate }
    do { try engine.start() } catch { print("LAB \(error)"); return }
    var mark = 0
    if bypassFirst { Thread.sleep(forTimeInterval: 0.6); pitch.bypass = false; pitch.rate = rate; if reset { pitch.reset() }; mark = pulls.n.pointee }
    Thread.sleep(forTimeInterval: 3.2)
    let count = pulls.n.pointee, t0 = pulls.log[3 * mark + 1]
    var line = "LAB \(name) \(rate) overlap \(overlap): frames taken beyond the clock's:", sum = 0.0, next = 0.0, gaps = 0
    for i in mark..<count {
        let t = pulls.log[3 * i + 1] - t0
        if t >= next { line += " \(String(format: "%.2f", t))s \(Int(sum - t * S * Double(rate)))"; next += next < 0.3 ? 0.05 : next < 1 ? 0.2 : 0.7 }
        sum += pulls.log[3 * i + 2]
    }
    for i in 1..<ref.n.pointee where abs(ref.log[3 * i + 1] - ref.log[3 * i - 2] - ref.log[3 * i - 1] / S) > 0.002 { gaps += 1 }
    line += " | first pulls " + (mark..<min(mark + 12, count)).map { "\(Int(pulls.log[3 * $0 + 2]))@\(String(format: "%.1f", (pulls.log[3 * $0 + 1] - t0) * 1000))" }.joined(separator: " ") + " | hiccups \(gaps)"
    print(line)
    engine.stop()
}
for rate in [Float(0.75), 0.9, 1.1, 1.25, 1.5] {
    run("fresh", rate: rate, overlap: rate < 1 ? 32 : 8, bypassFirst: false, reset: false)
    run("switched on", rate: rate, overlap: rate < 1 ? 32 : 8, bypassFirst: true, reset: false)
    run("switched on, emptied", rate: rate, overlap: rate < 1 ? 32 : 8, bypassFirst: true, reset: true)
}
run("fresh", rate: 1.25, overlap: 32, bypassFirst: false, reset: false)
